import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp,writeFile,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {backupStorage,verifyStorage,restoreStorage} from '../../scripts/storage-backup.mjs';

await test('Storage backup preserves nested names safely, verifies hashes and restores private buckets without overwriting',async()=>{
 const directory=await mkdtemp(join(tmpdir(),'motel-storage-test-'));const writes=[];
 const json=data=>new Response(JSON.stringify(data),{headers:{'Content-Type':'application/json'}});
 const backupFetch=async(url,options)=>{
  assert.equal(options.headers.Authorization,'Bearer synthetic-service-key');
  if(url.endsWith('/bucket'))return json([{id:'photos',public:false}]);
  if(url.includes('/object/list/'))return JSON.parse(options.body).prefix===''
    ?json([{name:'folder',id:null,metadata:null}])
    :json([{name:'evidence.jpg',id:'object-id',metadata:{size:3}}]);
  return new Response(new Uint8Array([1,2,3]),{headers:{'Content-Type':'image/jpeg'}});
 };
 try {
  const backup=await backupStorage({url:'https://example.invalid',key:'synthetic-service-key',directory,fetcher:backupFetch});
  assert.equal(backup.buckets[0].objects[0].name,'folder/evidence.jpg');
  assert.deepEqual(await verifyStorage(directory),JSON.parse(JSON.stringify(backup)));
  const restoreFetch=async(url,options)=>{
   if(options.method==='POST')writes.push({url,options});
   return json(url.endsWith('/bucket')&&options.method!=='POST'?[]:{});
  };
  await restoreStorage({url:'https://recovery.invalid',key:'synthetic',directory,fetcher:restoreFetch});
  assert.equal(JSON.parse(writes[0].options.body).public,false);
  assert.equal(writes[1].options.headers['x-upsert'],'false');
  await writeFile(join(directory,'objects',backup.buckets[0].objects[0].sha256),new Uint8Array([9]));
  await assert.rejects(verifyStorage(directory),/checksum mismatch/);
  writes.length=0;
  await assert.rejects(restoreStorage({url:'https://recovery.invalid',key:'synthetic',directory,fetcher:restoreFetch}),/checksum mismatch/);
  assert.equal(writes.length,0);
 }finally {
  if(!resolve(directory).startsWith(resolve(tmpdir())+'\\motel-storage-test-') && !resolve(directory).startsWith(resolve(tmpdir())+'/motel-storage-test-'))throw new Error('Unexpected test cleanup path');
  await rm(directory,{recursive:true,force:true});
 }
});
