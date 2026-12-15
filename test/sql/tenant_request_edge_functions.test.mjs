import { readFile } from 'node:fs/promises';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import ts from 'typescript';

const root=process.argv[2]?new URL(`file:///${process.argv[2].replaceAll('\\','/').replace(/\/$/,'')}/`):new URL('../../',import.meta.url);
const secret='synthetic-service-key';
async function load(name,client){
  const source=(await readFile(new URL(`supabase/functions/${name}/index.ts`,root),'utf8'))
    .replace(/^import .*?;\s*/s,'');
  const compiled=ts.transpileModule(source,{compilerOptions:{target:ts.ScriptTarget.ES2022,module:ts.ModuleKind.ESNext},reportDiagnostics:true});
  assert.equal((compiled.diagnostics??[]).filter(d=>d.category===ts.DiagnosticCategory.Error).length,0);
  let handler;
  const context={Request,Response,Date,JSON,Array,console,createClient:()=>client,
    Deno:{env:{get:(name)=>name==='SUPABASE_SERVICE_ROLE_KEY'?secret:'https://example.invalid'},serve:(fn)=>handler=fn}};
  vm.runInNewContext(compiled.outputText,context,{timeout:2000});
  return handler;
}
function evidenceClient({deny=false}={}){
  const signed=[];const rpcCalls=[];
  return {signed,rpcCalls,client:{
    auth:{getUser:async()=>({data:{user:{id:'tenant-user'}}})},
    rpc:async(name,params)=>{rpcCalls.push({name,params});return deny?{error:{message:'denied'}}:{data:['owned.jpg']};},
    storage:{from:(bucket)=>({createSignedUrl:async(path,seconds)=>{signed.push({bucket,path,seconds});return {data:{signedUrl:`https://example.invalid/signed/${path}`}};}})},
  }};
}
const request=(body)=>new Request('https://example.invalid/tenant-request-evidence',{method:'POST',headers:{'Content-Type':'application/json','Authorization':'Bearer tenant-token'},body:JSON.stringify(body)});
const body={contract_id:'c1',room_code:'P1',phone:'0900000001',paths:['owned.jpg','other-property.jpg']};

await test('tenant evidence Edge Function signs verified paths, never raw caller paths',async()=>{
  const fake=evidenceClient();const handler=await load('tenant-request-evidence',fake.client);
  const response=await handler(request(body));assert.equal(response.status,200);
  const json=await response.json();assert.deepEqual(Object.keys(json.urls),['owned.jpg']);
  assert.equal(fake.signed.length,1);assert.equal(fake.signed[0].path,'owned.jpg');assert.equal(fake.signed[0].seconds,600);
  assert.equal(fake.rpcCalls[0].name,'tenant_request_verified_photo_paths');assert.equal(fake.rpcCalls[0].params.p_contract_id,'c1');
});
await test('invalid tenant identity never reaches signing',async()=>{
  const fake=evidenceClient({deny:true});const handler=await load('tenant-request-evidence',fake.client);
  const response=await handler(request(body));assert.equal(response.status,403);assert.equal(fake.signed.length,0);
  assert.ok(!(await response.text()).includes(secret));
});
await test('evidence endpoint rejects missing login before signing',async()=>{
  const fake=evidenceClient();const handler=await load('tenant-request-evidence',fake.client);
  const response=await handler(new Request('https://example.invalid/',{method:'POST',body:JSON.stringify(body)}));
  assert.equal(response.status,401);assert.equal(fake.signed.length,0);assert.equal(fake.rpcCalls.length,0);
});
await test('evidence endpoint validates shape, count and HTTP method',async()=>{
  const fake=evidenceClient();const handler=await load('tenant-request-evidence',fake.client);
  assert.equal((await handler(request({...body,paths:Array(6).fill('a')}))).status,400);
  assert.equal((await handler(request({...body,phone:null}))).status,400);
  assert.equal((await handler(new Request('https://example.invalid/'))).status,405);
  assert.equal(fake.rpcCalls.length,0);
});

function cleanupClient({storageFailure=false}={}){
  const removed=[];const deleted=[];const filters=[];
  return {removed,deleted,filters,client:{
    from:()=>({
      select:()=>({is:(column,value)=>({lt:(column2,value2)=>({limit:async(limit)=>{
        filters.push({column,value,column2,value2,limit});return {data:[{id:'expired',photo_paths:['orphan.jpg']},{id:'empty',photo_paths:[]}]};
      }})})}),
      delete:()=>({eq:(column,id)=>({is:async()=>{deleted.push(id);return {};}})}),
    }),
    storage:{from:()=>({remove:async(paths)=>{removed.push(...paths);return storageFailure?{error:{message:'storage offline'}}:{};}})},
  }};
}
const cleanupRequest=(token)=>new Request('https://example.invalid/cleanup',{method:'POST',headers:{Authorization:`Bearer ${token}`}});
await test('cleanup rejects callers without the service credential',async()=>{
  const fake=cleanupClient();const handler=await load('cleanup-tenant-request-uploads',fake.client);
  assert.equal((await handler(cleanupRequest('anon-key'))).status,401);assert.equal(fake.filters.length,0);
});
await test('cleanup removes orphan bytes before retiring reservation and uses expiry grace',async()=>{
  const fake=cleanupClient();const handler=await load('cleanup-tenant-request-uploads',fake.client);
  const response=await handler(cleanupRequest(secret));assert.equal(response.status,200);
  assert.deepEqual(fake.removed,['orphan.jpg']);assert.deepEqual(fake.deleted,['expired','empty']);
  assert.equal(fake.filters[0].column,'submitted_request_id');assert.equal(fake.filters[0].value,null);
  assert.equal(fake.filters[0].column2,'expires_at');assert.equal(fake.filters[0].limit,100);
  assert.ok(Date.parse(fake.filters[0].value2)<=Date.now()-3599000);
});
await test('cleanup keeps failed Storage deletions for a later retry',async()=>{
  const fake=cleanupClient({storageFailure:true});const handler=await load('cleanup-tenant-request-uploads',fake.client);
  await handler(cleanupRequest(secret));assert.deepEqual(fake.deleted,['empty']);
});
