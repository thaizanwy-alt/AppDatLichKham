// Chỉ chạy một lần trong container khởi tạo. Không gắn vào tiến trình phục vụ người dùng.
const a=require('node:assert/strict'),fs=require('node:fs'),cr=require('node:crypto'),e=process.env;
const name='smart_healthcare_auth_test_20261229_204734';
a.equal(e.DB_HOST,'db');a.equal(e.DB_NAME,name);a.equal(e.SMART_HEALTHCARE_TEST_DATABASE,name);
a.equal(e.AI_TEXT_SUMMARY_MODE,'mock');a.equal(e.AI_TEXT_EXTERNAL_ENABLED,'0');a.equal(e.STORAGE_ROOT,'/private');
const accounts=Object.fromEntries(fs.readFileSync(0,'utf8').trim().split(/\r?\n/).map(l=>{
 const [code,login,password]=l.split(' | ');a.ok(/^[A-Za-z0-9]{16}$/.test(password));return [code,{login,password}];
}));
const codes=['AD1','BS1','BS2','BS3','BN1','BN2','BN3'];a.deepEqual(Object.keys(accounts),codes);
const Real=Date,now=Real.now(),day=offset=>new Real(now+25200000+offset*86400000).toISOString().slice(0,10);
const open=d=>![0,6].includes(new Real(d).getUTCDay());
const days=Array.from({length:14},(_,i)=>day(i-7)).filter(open);
const past=days.filter(x=>x<day(0)).slice(-2),future=days.filter(x=>x>day(0));
const at=(d,t)=>Real.parse(d+'T'+t+':00+07:00');
let clock=now,tokens={},base,db,stage='boot';
// Tái tạo các mốc khám giả trong đúng tiến trình seed, không đổi đồng hồ máy hoặc dịch vụ chạy thật.
global.Date=class extends Real{constructor(...args){super(...(args.length?args:[clock]))}static now(){return clock}};
function jump(t){clock=t;tokens={}}
async function guard(){a.equal((await db.query('select current_database() n'))[0].n,name)}
async function call(who,path,body,method=body?'POST':'GET'){
 await guard();
 if(who&&!tokens[who])tokens[who]=(await call(null,'/auth/login',accounts[who])).accessToken;
 const form=body instanceof FormData;
 const res=await fetch(base+path,{method,headers:{...(who?{Authorization:'Bearer '+tokens[who]}:{}),...(form?{}:{'Content-Type':'application/json'})},body:form?body:body?JSON.stringify(body):undefined});
 if(!res.ok){const z=await res.json().catch(()=>({}));throw Error('HTTP '+res.status+' '+path+' '+String(z.code||'').replace(/[^A-Z_]/g,''))}
 return res.headers.get('content-type')?.includes('json')?res.json():Buffer.from(await res.arrayBuffer())
}
function photo(field,file){
 const f=new FormData();f.append(field,new Blob([fs.readFileSync('/seed/'+file)],{type:file.endsWith('.jpg')?'image/jpeg':'image/png'}),file);return f;
}
async function start(){
 const app=await require('@nestjs/core').NestFactory.create(require('./dist/src/app.module').AppModule,{logger:false,abortOnError:false});
 try{
 db=app.get(require('typeorm').DataSource);await guard();await require('./dist/src/database/preflight').verifySchema(db);
 a.equal((await db.query('select count(*)::int n from auth_account'))[0].n,0);
 a.ok(!fs.existsSync('/private/r4-ready.json'));
 await app.listen(0,'127.0.0.1');base=await app.getUrl();
 // Không ghi mật khẩu vào SQL hoặc log. Dùng chính cách băm của dịch vụ đăng nhập.
 for(const code of codes){
 stage='create '+code;const role=code.startsWith('AD')?'ADMIN':code.startsWith('BS')?'DOCTOR':'PATIENT';
 const hash=await require('./dist/src/auth/password').hashPassword(accounts[code].password);
 await guard();await db.query('INSERT INTO auth_account(login,"passwordHash",role,"doctorId","patientId",active) VALUES ($1,$2,$3,$4,$5,true)',[accounts[code].login,hash,role,role==='DOCTOR'?+code[2]:null,role==='PATIENT'?+code[2]:null]);
 }
 stage='media';
 for(let i=1;i<=3;i++)await call('BN'+i,'/patient/'+i+'/avatar',photo('avatar','BN'+i+'.png'));
 const proof='/admin/doctors/1/credentials';
 const cert=await call('AD1',proof,{kind:'DEGREE',title:'Minh chứng mô phỏng R4',issuer:'Cơ sở thực hành giả lập',isPublic:true,issuedOn:'2020-02-01'});
 await call('AD1',proof+'/'+cert.id+'/proof',photo('proof','proof.png'),'PUT');
 // Hai bác sĩ trực cả ngày, chừa chỗ ngày cuối cho thao tác đăng ký của BS3.
 for(const d of [...past,...days.filter(x=>x>=day(0))]){
 stage='shifts '+d;jump(at(d,'06:00'));
 for(const doctor of ['BS1','BS2',...(d===future[0]?['BS3']:[])])await call(doctor,'/doctor/clinic-shifts',{date:d,period:'all'})
 }
 let recommendation;
 const cases=[],data={observations:'Ghi nhận mô phỏng tại phòng khám R4.',conclusion:'Kết luận do bác sĩ nhập trong buổi thực hành.',instructions:'Lời dặn minh họa, không dùng điều trị.'};
 // Gọi cùng API của APK để sinh ảnh, thông báo và lịch sử phiên bản nhất quán.
 async function visit(d,t,p,bs,mode){
 stage=mode;const instant=at(d,t);jump(instant-90*60000);
 const pay={doctorId:+bs[2],apTime:d+'T'+t+':00+07:00',address:'Phòng khám MedAI · R4',note:'Thực hành '+mode};
 if(['full','draft','checkin'].includes(mode)){
 pay.patientImageId=(await call(p,'/ai/images',photo('image','sample.jpg'))).id;
 const summary=await call(p,'/ai/symptom-summary/preview',{symptoms:'Ngứa ở tay, không đau',onset:'Ba ngày',progression:'Không lan thêm'});
 pay.symptomSummaryResultId=summary.resultId;pay.symptomSummarySourceVersion=summary.sourceVersion;
 }
 if(mode==='followup'){pay.followupRecommendationId=recommendation;pay.followupRequestKey=cr.randomBytes(16).toString('hex')}
 const {id}=await call(p,'/patient/create-appointment',pay);
 const item={id,d,t,p,bs,mode};cases.push(item);let rev=0;
 const path='/visits/'+id+'/';
 const act=async(op,fields={},doctor=bs)=>{clock+=5000;return call(doctor,path+op,{expectedRevision:rev++,...fields})};
 if(['pending','followup'].includes(mode))return;
 if(mode==='cancel')return call(p,'/patient/cancel-appointment/'+id,{expectedRevision:0});
 if(mode==='reject')return act('reject',{reason:'Tình huống từ chối mô phỏng'});
 await act('confirm');
 if(mode==='confirmed'||mode==='checkin')return;
 jump(instant);await act('check-in');await act('start');
 if(mode==='draft'){await act('draft',{...data,conclusion:'',instructions:''});return}
 await act('complete',data);
 const v1=await call(p,path+'versions/1/result-pdf');a.equal(v1.subarray(0,4).toString(),'%PDF');
 if(mode==='full'){
 await act('corrections',{...data,observations:'Bổ sung thông tin cho buổi thực hành R4.',version:1,reason:'Bổ sung mô tả',explanation:'Đã bổ sung phần quan sát minh họa.'});
 await call(p,path+'result-pdf');
 recommendation=(await call(bs,path+'followup-recommendation',{fromDate:future[0],toDate:future.at(-1),advice:'Hẹn kiểm tra mô phỏng'})).id;
 }
 }
 await visit(past[0],'09:00','BN1','BS1','full');
 await visit(past[0],'10:00','BN2','BS2','simple');
 await visit(past[1],'08:30','BN3','BS1','draft');
 await visit(past[1],'09:15','BN3','BS2','reject');
 await visit(past[1],'11:00','BN2','BS1','cancel');
 await visit(future[0],'09:00','BN1','BS1','pending');
 await visit(future[0],'10:00','BN2','BS2','confirmed');
 await visit(future[1],'14:00','BN1','BS1','followup');
 // Lịch chờ tiếp nhận theo ca thực. Buổi đã kết thúc thì dùng lịch nháp #3 để tập bàn giao.
 const today=day(0),minute=Math.floor((now-at(today,'00:00'))/60000);
 const active=open(today)&&((minute>=480&&minute<720)||(minute>=780&&minute<1020));
 const slot=active?Math.floor(minute/15)*15:480;
 const time=[Math.floor(slot/60),slot%60].map(x=>String(x).padStart(2,'0')).join(':');
 await visit(active?today:future[0],time,'BN3','BS1','checkin');
 jump(now);await guard();
 const count=async table=>(await db.query('SELECT count(*)::int n FROM '+table))[0].n;
 a.equal(await count('auth_account'),7);a.equal(await count('appointment'),9);a.equal(await count('visit_result_version'),3);
 fs.writeFileSync('/private/r4-ready.json',JSON.stringify({release:'R4',anchor:today,cases,freeDay:future[1]},null,2),{flag:'wx'});
 console.log('R4 ready 7 accounts, 9 appointments, 3 versions');
 }finally{await app.close()}
}
start().catch(e=>{console.error('INIT ERROR',stage,e.name,e.code||'',e.message?.startsWith('HTTP ')?e.message:'',e.stack.split('\n').filter(l=>l.includes('/seed.cjs:')).slice(0,2));process.exitCode=1});
