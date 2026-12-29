// CHECK chỉ truy vấn trong database của R4. Không in tên người, nội dung PDF hay đường dẫn ảnh.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict'),pg=require('pg');
const e=process.env,db='smart_healthcare_auth_test_20261229_204734';
async function verify(){
 assert.equal(e.DB_NAME,db);assert.equal(e.DB_HOST,'db');assert.equal(e.STORAGE_ROOT,'/private');
 assert.equal(e.AI_TEXT_SUMMARY_MODE,'mock');assert.equal(e.AI_TEXT_EXTERNAL_ENABLED,'0');
 const c=new pg.Client({database:db,host:e.DB_HOST,user:e.DB_USERNAME,password:e.DB_PASSWORD});
 await c.connect();
 try{
 await c.query('BEGIN READ ONLY');
 const rows=async s=>(await c.query(s)).rows;
 assert.equal((await rows('SELECT current_database() n'))[0].n,db);
 const media='/private/'+db;
 const info=JSON.parse(fs.readFileSync('/private/r4-ready.json','utf8'));
 assert.equal(info.release,'R4');assert.equal(info.cases.length,9);
 const photos=await rows('SELECT id,bytes FROM ai_image');
 for(const r of photos)assert.equal(fs.statSync(media+'/ai-images/'+r.id+'.jpg').size,r.bytes);
 const pics=await rows('select avatar from patient where avatar is not null');
 for(const r of pics)assert.ok(fs.statSync(media+'/avatars/'+path.basename(r.avatar)).size);
 const docs=await rows("select booking,version from visit_result_document where status='ready' and encode(sha256(payload),'hex')=sha256");
 for(const [id,v] of [[1,1],[1,2],[2,1]])assert.ok(docs.some(x=>+x.booking===id&&+x.version===v));
 const total=async table=>(await rows('select count(*)::int n from '+table))[0].n;
 const users=await total('auth_account'),bookings=await total('appointment');assert.ok(users>=7&&bookings>=9);
 await c.query('COMMIT');
 console.log('OK R4. Users',users,'appointments',bookings,'private images',photos.length,'avatars',pics.length,'verified PDFs',docs.length);
 console.log('Demo anchor',info.anchor,'| open slot day at installation',info.freeDay);
 for(const r of info.cases)console.log('Initial #'+r.id,r.d,r.t,r.p,r.bs,r.mode);
 }finally{await c.end()}
}
verify().catch(e=>{console.error('Check DB and private storage',e.name,e.code||'');process.exitCode=1});