import {mkdir,readFile,writeFile,access} from 'node:fs/promises';
import {createHash} from 'node:crypto';
import {resolve,join} from 'node:path';
import {pathToFileURL} from 'node:url';

const digest=data=>createHash('sha256').update(data).digest('hex');
const encoded=name=>name.split('/').map(encodeURIComponent).join('/');
async function api(url,key,path,options={},fetcher=fetch) {
 const response=await fetcher(`${url.replace(/\/$/,'')}/storage/v1/${path}`,{
  ...options,headers:{apikey:key,Authorization:`Bearer ${key}`,...options.headers},
 });
 if(!response.ok) throw new Error(`Storage operation failed (HTTP ${response.status}). No server credentials are logged.`);
 return response;
}
export async function backupStorage({url,key,directory,fetcher=fetch}) {
 const root=resolve(directory);await mkdir(join(root,'objects'),{recursive:true});
 try {await access(join(root,'manifest.json'));throw new Error('Backup manifest already exists; choose a NEW directory.');}
 catch(error){if(error.code!=='ENOENT')throw error;}
 const buckets=await (await api(url,key,'bucket',{},fetcher)).json();
 const manifest={version:1,created_at:new Date().toISOString(),complete:false,buckets:[]};
 for(const bucket of buckets) {
  const entry={id:bucket.id,public:bucket.public===true,file_size_limit:bucket.file_size_limit,
    allowed_mime_types:bucket.allowed_mime_types,objects:[]};manifest.buckets.push(entry);
  async function walk(prefix='') {
   for(let offset=0;;offset+=100) {
    const list=await (await api(url,key,`object/list/${encodeURIComponent(bucket.id)}`,{
      method:'POST',headers:{'Content-Type':'application/json'},
      body:JSON.stringify({prefix,limit:100,offset,sortBy:{column:'name',order:'asc'}}),
    },fetcher)).json();
    if(!Array.isArray(list))throw new Error('Invalid Storage listing.');
    for(const item of list) {
     const name=prefix?`${prefix}/${item.name}`:item.name;
     if(item.id==null && item.metadata==null) {await walk(name);continue;}
     const response=await api(url,key,`object/${encodeURIComponent(bucket.id)}/${encoded(name)}`,{},fetcher);
     const bytes=Buffer.from(await response.arrayBuffer());const hash=digest(bytes);
     // Hash filenames prevent arbitrary object names from escaping the backup directory.
     await writeFile(join(root,'objects',hash),bytes,{flag:'w'});
     entry.objects.push({name,sha256:hash,size:bytes.length,content_type:response.headers.get('content-type')||'application/octet-stream'});
    }
    if(list.length<100)break;
   }
  }
  await walk();
 }
 manifest.complete=true;
 await writeFile(join(root,'manifest.json'),JSON.stringify(manifest,null,2),{flag:'wx'});
 return manifest;
}
export async function verifyStorage(directory) {
 const root=resolve(directory);const manifest=JSON.parse(await readFile(join(root,'manifest.json'),'utf8'));
 if(manifest.version!==1||!manifest.complete||!Array.isArray(manifest.buckets))throw new Error('Backup is incomplete or unsupported.');
 for(const bucket of manifest.buckets)for(const item of bucket.objects) {
  if(!/^[a-f0-9]{64}$/.test(item.sha256))throw new Error('Invalid backup checksum path.');
  const data=await readFile(join(root,'objects',item.sha256));
  if(data.length!==item.size||digest(data)!==item.sha256)throw new Error('Backup checksum mismatch. Restore stopped.');
 }
 return manifest;
}
export async function restoreStorage({url,key,directory,fetcher=fetch}) {
 // Validate ALL bytes before uploading anything.
 const manifest=await verifyStorage(directory);
 const existing=await (await api(url,key,'bucket',{},fetcher)).json();
 for(const bucket of manifest.buckets) {
  if(!existing.some(b=>b.id===bucket.id))await api(url,key,'bucket',{
    method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({id:bucket.id,name:bucket.id,
      public:false,file_size_limit:bucket.file_size_limit,allowed_mime_types:bucket.allowed_mime_types}),
  },fetcher);
  for(const item of bucket.objects) {
   await api(url,key,`object/${encodeURIComponent(bucket.id)}/${encoded(item.name)}`,{
    method:'POST',headers:{'Content-Type':item.content_type,'x-upsert':'false'},
    body:await readFile(join(resolve(directory),'objects',item.sha256)),
   },fetcher);
  }
 }
 return manifest;
}
if(process.argv[1] && import.meta.url===pathToFileURL(resolve(process.argv[1])).href) {
 try {
  const [mode,directory]=process.argv.slice(2);
  if(!directory||!['backup','verify','restore'].includes(mode))throw new Error('Usage: node scripts/storage-backup.mjs backup|verify|restore DIRECTORY');
  let result;
  if(mode==='verify')result=await verifyStorage(directory);
  else {
   const url=process.env.MOTEL_SUPABASE_URL,key=process.env.MOTEL_SERVICE_ROLE_KEY;
   if(!url||!key)throw new Error('Set server-side MOTEL_SUPABASE_URL and MOTEL_SERVICE_ROLE_KEY securely.');
   if(mode==='restore'&&process.env.MOTEL_RESTORE_TARGET_CONFIRM!==url)throw new Error('Restore requires MOTEL_RESTORE_TARGET_CONFIRM to match the target URL exactly. Use an isolated recovery project.');
   result=await (mode==='backup'?backupStorage:restoreStorage)({url,key,directory});
  }
  console.log(`${mode}: ${result.buckets.length} buckets, ${result.buckets.reduce((n,b)=>n+b.objects.length,0)} objects. Complete.`);
 } catch(error){console.error(error.message);process.exitCode=1;}
}
