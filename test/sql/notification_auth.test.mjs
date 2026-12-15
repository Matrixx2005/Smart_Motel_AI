import {readFile} from 'node:fs/promises';
import vm from 'node:vm';
import ts from 'typescript';
import {test} from 'node:test';
import assert from 'node:assert/strict';
async function load({user={id:'owner-a'},error=null,role='owner'}={}) {
 const filters=[];
 const builder={select:()=>builder,eq:(key,value)=>{filters.push([key,value]);return builder;},maybeSingle:async()=>({data:role?{role}:null})};
 const client={auth:{getUser:async()=>({data:{user},error})},from:()=>builder};
 let source=await readFile(new URL('../../supabase/functions/_shared/auth.ts',import.meta.url),'utf8');
 source=source.replace(/^import .*?;\s*/ms,'').replaceAll('export ','');
 const compiled=ts.transpileModule(source,{compilerOptions:{target:ts.ScriptTarget.ES2022}}).outputText;
 const context={Request,Response,console,createClient:()=>client,Deno:{env:{get:()=> 'synthetic'}}};
 vm.createContext(context);vm.runInContext(compiled+'\nthis.check=requireManagerOrOwner;',context);
 return {filters,check:context.check};
}
const req=new Request('https://example.invalid',{headers:{Authorization:'Bearer synthetic'}});
await test('notification authorization scopes membership to the verified user in multi-member houses',async()=>{
 const fake=await load();assert.equal((await fake.check(req,'house-a')).ok,true);
 assert.deepEqual(fake.filters,[['property_id','house-a'],['user_id','owner-a']]);
});
await test('notification authorization rejects invalid sessions and staff',async()=>{
 assert.equal((await (await load({user:null,error:{message:'invalid'}})).check(req,'house-a')).status,401);
 assert.equal((await (await load({role:'staff'})).check(req,'house-a')).status,403);
});
