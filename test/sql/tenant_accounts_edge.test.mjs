import { readFile } from 'node:fs/promises';
import vm from 'node:vm';
import ts from 'typescript';
import {test} from 'node:test';
import assert from 'node:assert/strict';
const contract='00000000-0000-4000-8000-000000000001',tenant='00000000-0000-4000-8000-000000000002';
const body={contract_id:contract,tenant_id:tenant,password:'owner-secret-123',action:'grant'};
const req=(data=body,token='valid')=>new Request('https://example.invalid/',{method:'POST',
 headers:{'Content-Type':'application/json',...(token?{Authorization:`Bearer ${token}`}:{})},body:JSON.stringify(data)});
async function setup({existing=false,denied=false,bindError=false,badSession=false,createError=false,createCode=undefined,deniedCode=undefined,bindCode=undefined}={}){
 const calls=[];
 const caller={auth:{getUser:async()=>badSession?{error:{message:'invalid'},data:{}}:{data:{user:{id:'owner'}}}},
  rpc:async(name,params)=>{calls.push({name,params});return denied?{error:{message:'Người thuê cần có SĐT di động Việt Nam hợp lệ và đang ở trong hợp đồng.',code:deniedCode}}:
    {data:{phone:'84900000001',full_name:'Tenant',user_id:existing?'existing-user':null}};}};
 const admin={auth:{admin:{
  createUser:async(params)=>{calls.push({name:'createUser',params});return createError?{error:{message:'exists',code:createCode}}:{data:{user:{id:'new-user'}}};},
  updateUserById:async(id,params)=>{calls.push({name:'updateUser',id,params});return {};},
  deleteUser:async(id)=>{calls.push({name:'deleteUser',id});return {};},
 }},rpc:async(name,params)=>{calls.push({name,params});return bindError?{error:{message:'Hợp đồng hoặc SĐT đã thay đổi. Hãy tải lại.',code:bindCode}}:{};}};
 let handler;
 const source=(await readFile(new URL('../../supabase/functions/tenant-accounts/index.ts',import.meta.url),'utf8')).replace(/^import .*;\r?\n/m,'');
 const compiled=ts.transpileModule(source,{compilerOptions:{target:ts.ScriptTarget.ES2022,module:ts.ModuleKind.ESNext},reportDiagnostics:true});
 assert.equal(compiled.diagnostics.filter(d=>d.category===ts.DiagnosticCategory.Error).length,0);
 vm.runInNewContext(compiled.outputText,{Request,Response,JSON,console,createClient:(_url,key)=>key==='service-secret'?admin:caller,
  Deno:{env:{get:(key)=>key==='SUPABASE_SERVICE_ROLE_KEY'?'service-secret':'anon'},serve:(fn)=>handler=fn}});
 return {handler,calls};
}
await test('provisioning requires verified login and valid bounded password',async()=>{
 const f=await setup();assert.equal((await f.handler(req(body,null))).status,401);
 for(const password of ['short','x'.repeat(73)]) assert.equal((await f.handler(req({...body,password}))).status,400);
 assert.equal(f.calls.length,0);
 const bad=await setup({badSession:true});assert.equal((await bad.handler(req())).status,401);
});
await test('authorization failure never creates or changes an Auth identity',async()=>{
 const f=await setup({denied:true});assert.equal((await f.handler(req())).status,403);
 assert.deepEqual(f.calls.map(c=>c.name),['tenant_account_target']);
});
await test('new account gets phone/password, confirmed by owner, trusted role and exact grant',async()=>{
 const f=await setup();const response=await f.handler(req());assert.equal(response.status,200);
 const create=f.calls.find(c=>c.name==='createUser');assert.equal(create.params.phone_confirm,true);
 assert.equal(create.params.password,body.password);assert.equal(create.params.app_metadata.tenant_account,true);
 const bind=f.calls.find(c=>c.name==='tenant_account_bind');assert.equal(bind.params.p_actor,'owner');
 assert.equal(bind.params.p_contract_id,contract);assert.equal(bind.params.p_tenant_id,tenant);
 const text=await response.text();assert.ok(!text.includes(body.password));assert.ok(!text.includes('service-secret'));
});
await test('existing phone gets only another grant, never an implicit password reset',async()=>{
 const f=await setup({existing:true});assert.equal((await f.handler(req())).status,200);
 assert.deepEqual(f.calls.map(c=>c.name),['tenant_account_target','tenant_account_bind']);
});
await test('failed binding cleans up only a newly created account',async()=>{
 const f=await setup({bindError:true});assert.equal((await f.handler(req())).status,409);
 assert.equal(f.calls.at(-1).name,'deleteUser');
 const existing=await setup({existing:true,bindError:true});await existing.handler(req());
 assert.equal(existing.calls.some(c=>c.name==='deleteUser'),false);
});
await test('reset rechecks ownership and explicitly updates password',async()=>{
 const f=await setup({existing:true});assert.equal((await f.handler(req({...body,action:'reset'}))).status,200);
 assert.equal(f.calls.filter(c=>c.name==='tenant_account_target').length,2);
 assert.equal(f.calls.at(-1).name,'updateUser');assert.equal(f.calls.at(-1).id,'existing-user');
});
await test('duplicate Auth phone does not bind or overwrite an unrelated user',async()=>{
 const f=await setup({createError:true});assert.equal((await f.handler(req())).status,409);
 assert.equal(f.calls.some(c=>c.name==='tenant_account_bind'),false);
});

await test('business reasons reach the landlord; technical failures stay generic',async()=>{
 const f=await setup({denied:true,deniedCode:'P0001'});const r=await f.handler(req());
 assert.equal(r.status,403);assert.match((await r.json()).error,/SĐT di động/);
 const g=await setup({denied:true,deniedCode:'42883'});
 const body2=await (await g.handler(req())).json();assert.ok(!body2.error.includes('SĐT di động'));
 const b=await setup({bindError:true,bindCode:'P0001'});
 assert.match((await (await b.handler(req())).json()).error,/đã thay đổi/);
 assert.equal(b.calls.filter(c=>c.name==='deleteUser').length>=1,true);
});
await test('auth creation failures give actionable, specific messages',async()=>{
 const weak=await setup({createError:true,createCode:'weak_password'});
 const w=await weak.handler(req());assert.equal(w.status,400);assert.match((await w.json()).error,/mật khẩu/i);
 const dup=await setup({createError:true,createCode:'phone_exists'});
 const d=await dup.handler(req());assert.equal(d.status,409);assert.match((await d.json()).error,/SĐT/);
 const off=await setup({createError:true,createCode:'phone_provider_disabled'});
 assert.equal((await off.handler(req())).status,503);
});
