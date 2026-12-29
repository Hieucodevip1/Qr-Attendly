'use strict';
const {createHash,randomUUID,scryptSync,timingSafeEqual}=require('node:crypto');
const {TimetableError}=require('./timetable.cjs');
const {accountOpen,controlRef}=require('./account-state.cjs');
const {independentId}=require('./class-scope.cjs');

const fail=(status,code,message)=>{throw new TimetableError(status,code,message);};
const invalid=()=>fail(400,'INVALID_PROFILE','Invalid profile fields.');
const plain=v=>v&&typeof v==='object'&&!Array.isArray(v);
const only=(value,keys)=>plain(value)&&Object.keys(value).every(k=>keys.includes(k));
const clean=(v,max=120)=>typeof v==='string'&&v.length<=max&&!/[\x00-\x1f\x7f]/.test(v)?v.trim():null;
const schoolIdOk=s=>typeof s==='string'&&/^[a-z0-9][a-z0-9-]{0,39}$/.test(s)&&!independentId(s);
const roles=['student','lecturer'];
const degrees=['','Cử nhân','Kỹ sư','Thạc sĩ','Tiến sĩ'];
const ranks=['','Phó Giáo sư','Giáo sư'];
const fields=['memberCode','faculty','major','classCode','cohort','trainingMode','degree','academicRank','employmentType'];
const affiliationKeys=['schoolId','schoolName','role',...fields];
const profileKeys=['displayName','contactEmail','contactPhone','affiliations','onboardingComplete'];
const officialKeys=['displayName',...fields];
const authProviderOk=s=>typeof s==='string'&&/^(oidc|saml)\.[A-Za-z0-9_-]{1,80}$/.test(s);
const emailOk=s=>s===''||/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(s);
const phoneOk=s=>s===''||/^\+?[0-9]{8,15}$/.test(s);
const digest=s=>createHash('sha256').update(s).digest('hex');
const localAliasKey=(school,identifier)=>digest(school+'\0'+identifier);
const credentialRef=(db,uid)=>db.collection('demo_credentials').doc(uid);
const profileRef=(db,uid)=>db.collection('users').doc(uid).collection('profile').doc('current');
function profileText(v,key){
  const s=clean(v,key==='contactEmail'?254:key==='contactPhone'?16:120);
  if(s===null||(key==='contactEmail'&&!emailOk(s))||(key==='contactPhone'&&!phoneOk(s))||
     (key==='degree'&&!degrees.includes(s))||(key==='academicRank'&&!ranks.includes(s)))invalid();
  return s;
}
function parseOfficialProfile(raw,role){
  if(!only(raw,officialKeys)||!roles.includes(role))invalid();
  const out={};
  for(const k of officialKeys)if(raw[k]!==undefined){
    if(role==='student'&&['degree','academicRank','employmentType'].includes(k))invalid();
    if(role==='lecturer'&&['major','classCode','cohort','trainingMode'].includes(k))invalid();
    out[k]=profileText(raw[k],k);
  }
  return out;
}
function parseProfile(body){
  if(!only(body,profileKeys)||!Object.keys(body).length)invalid();
  const out={};
  for(const k of ['displayName','contactEmail','contactPhone'])if(k in body)out[k]=profileText(body[k],k);
  if('onboardingComplete' in body){
    if(body.onboardingComplete!==true)invalid();out.onboardingComplete=true;
  }
  if('affiliations' in body){
    if(!Array.isArray(body.affiliations)||body.affiliations.length>10)invalid();
    const seen=new Set();out.affiliations=body.affiliations.map(v=>{
      if(!only(v,affiliationKeys)||!roles.includes(v.role)||!clean(v.schoolName)||
        (v.schoolId!==undefined&&v.schoolId!==''&&!schoolIdOk(v.schoolId)))invalid();
      const a={schoolName:clean(v.schoolName),schoolId:v.schoolId||'',role:v.role};
      for(const k of fields)if(k in v){
        if(v.role==='student'&&['degree','academicRank','employmentType'].includes(k))invalid();
        if(v.role==='lecturer'&&['major','classCode','cohort','trainingMode'].includes(k))invalid();
        a[k]=profileText(v[k],k);
      }
      const key=(a.schoolId||a.schoolName.normalize('NFC').toLowerCase())+':'+a.role;
      if(seen.has(key))invalid();seen.add(key);return a;
    });
  }
  return out;
}
function demoPasswordDigest(uid,password){return scryptSync(password,'qr-demo-password:'+uid,32).toString('hex');}
function parseDemoLogin(body){
  if(!only(body,['schoolId','identifier'])||body.schoolId!=='demo-k46-school'||typeof body.identifier!=='string'||!/^\d{10}$/.test(body.identifier))
    fail(400,'INVALID_LOGIN','Invalid school login.');
  return body;
}
function publicPersonal(data){
  const out={};for(const k of profileKeys)if(data?.[k]!==undefined)out[k]=data[k];
  return out;
}
async function readOfficial(db,uid){
  const u=db.collection('users').doc(uid),warnings=[];
  const [ms,as,platform]=await Promise.all([
    u.collection('memberships').limit(101).get(),u.collection('school_admins').limit(101).get(),db.collection('admins').doc(uid).get()]);
  const official=[];
  for(const snap of ms.docs.slice(0,100)){
    const g=snap.data();if(g?.status!=='active'||!schoolIdOk(g.schoolId)||!roles.includes(g.role)||snap.id!==g.role+'__'+g.schoolId)continue;
    const school=db.collection('schools').doc(g.schoolId),root=(await school.get()).data();
    if(!root||root.status&&root.status!=='active')continue;
    let profile={},source='membership';
    if(g.source==='school_api'&&typeof g.sourceMemberId==='string'&&/^[A-Za-z0-9_-]{1,80}$/.test(g.sourceMemberId)){
      const member=(await school.collection('school_api_members').doc(g.sourceMemberId).get()).data();
      if(member?.uid!==uid||member.role!==g.role||member.status!=='active')continue;
      source='school_api';profile=member.profile||{};
    }else if(g.source==='k46_demo'&&g.schoolId==='demo-k46-school'){
      const d=(await u.collection('school_profiles').doc(g.schoolId+'__'+g.role).get()).data();
      source='demo';profile=d?.profile||{};
    }
    const row={schoolId:g.schoolId,schoolName:clean(root.name)||g.schoolId,role:g.role,source,
      verified:true,profile:parseOfficialProfile(profile,g.role)};
    if(source==='demo'){
      const courses=(await u.collection('school_profiles').doc(g.schoolId+'__'+g.role).get()).data()?.courses;
      if(Array.isArray(courses))row.courses=courses.slice(0,100);
      row.demo=true;
    }
    official.push(row);
  }
  for(const snap of as.docs.slice(0,100)){
    const g=snap.data();if(g?.status!=='active'||g.role!=='school_admin'||g.schoolId!==snap.id||!schoolIdOk(g.schoolId))continue;
    const root=(await db.collection('schools').doc(g.schoolId).get()).data();
    if(root&&(!root.status||root.status==='active'))official.push({schoolId:g.schoolId,schoolName:clean(root.name)||g.schoolId,role:'school_admin',source:'membership',verified:true,profile:{}});
  }
  if(platform.data()?.role==='platform_admin')official.push({role:'platform_admin',source:'platform',verified:true,profile:{}});
  if(ms.docs.length>100||as.docs.length>100)warnings.push('PROFILE_TRUNCATED');
  return {official,warnings};
}
// Local fixtures only. A deferred password gate never survives a new
// authentication session or the expiry window, and is not available to admins.
const deferMillis=8*60*60*1000;
const dateMillis=v=>v instanceof Date?+v:typeof v?.toMillis==='function'?v.toMillis():NaN;
function createProfileRepository(db,now=()=>new Date(),{local=false,allowDefer=false,authDirectory}={}){
  const deferEnabled=local&&allowDefer;
  function eligible(uid,row,identity){
    return deferEnabled&&row?.mustChange===true&&row.deferEligible===true&&
      /^demo-k46-[a-z0-9-]+$/.test(uid)&&identity?.uid===uid&&identity.email_verified===true&&
      typeof identity.email==='string'&&/^[a-z0-9-]+@example[.]test$/.test(identity.email)&&
      Number.isInteger(identity.auth_time)&&identity.auth_time>0;
  }
  function initialPasswordMinimum(uid,row,identity){
    return eligible(uid,row,identity)?8:12;
  }
  function deferred(uid,row,identity){
    return eligible(uid,row,identity)&&row.deferredAuthTime===identity.auth_time&&
      dateMillis(row.deferredUntil)>+now();
  }
  async function credentialRequired(uid,identity){
    if(!local)return false;
    const row=(await credentialRef(db,uid).get()).data();
    return row?.mustChange===true&&!deferred(uid,row,identity);
  }
  async function getProfile(identity){
    const uid=identity.uid;
    const row=local?(await credentialRef(db,uid).get()).data():undefined;
    const pending=row?.mustChange===true;
    const canDefer=eligible(uid,row,identity);
    const mustChange=pending&&!deferred(uid,row,identity);
    const initialPasswordMinLength=initialPasswordMinimum(uid,row,identity);
    if(mustChange)return {uid,mustChangePassword:true,initialPasswordPending:true,canDeferPassword:canDefer,initialPasswordMinLength,personal:{},official:[],warnings:[],identity:{},recovery:{}};
    const [snap,scopes]=await Promise.all([profileRef(db,uid).get(),readOfficial(db,uid)]);
    const data=publicPersonal(snap.data());
    // Recovery eligibility is from Firebase Auth, never from a self-entered contact.
    let recovery={emailVerified:identity.email_verified===true,phoneVerified:typeof identity.phone_number==='string'&&identity.phone_number.length>0};
    if(authDirectory?.getUser){
      try{
        const auth=await authDirectory.getUser(uid);
        recovery={emailVerified:auth.emailVerified===true&&typeof auth.email==='string'&&!auth.email.endsWith('@example.test'),
          phoneVerified:typeof auth.phoneNumber==='string'&&auth.phoneNumber.length>0,
          passwordProvider:(auth.providerData||[]).some(p=>p.providerId==='password'),
          googleLinked:(auth.providerData||[]).some(p=>p.providerId==='google.com')};
      }catch(_){recovery={emailVerified:false,phoneVerified:false,passwordProvider:false,googleLinked:false};}
    }
    return {uid,personal:data,official:scopes.official,warnings:scopes.warnings,
      identity:{displayName:clean(identity.name)||'',email:typeof identity.email==='string'?identity.email:'',photoUrl:typeof identity.picture==='string'&&identity.picture.startsWith('https://')?identity.picture:''},
      recovery,mustChangePassword:mustChange,initialPasswordPending:pending,canDeferPassword:canDefer,initialPasswordMinLength};
  }
  async function updateProfile(identity,body){
    const data=parseProfile(body),uid=identity.uid,ref=profileRef(db,uid);
    // A chosen catalogue entry supplies a name, never a membership.
    for(const a of data.affiliations||[])if(a.schoolId){
      const root=(await db.collection('schools').doc(a.schoolId).get()).data();
      if(!root||root.status&&root.status!=='active')invalid();
      a.schoolName=clean(root.name)||a.schoolId;
    }
    await db.runTransaction(async tx=>{
      const [old,control]=await tx.getAll(ref,controlRef(db,uid));
      if(!accountOpen(control.data()))fail(403,'ACCOUNT_RESTRICTED','Account access restricted.');
      const stamp=now();
      tx.set(ref,{...publicPersonal(old.data()),...data,updatedAt:stamp});
      // Only changed field names; no contacts, passwords or private values in logs.
      tx.create(ref.collection('audit').doc(randomUUID()),{actorUid:uid,action:'profile_update',fields:Object.keys(data).sort(),createdAt:stamp});
    });
    return getProfile(identity);
  }
  async function resolveDemoLogin(body){
    if(!local)fail(404,'NOT_FOUND','Endpoint not found.');
    const {schoolId,identifier}=parseDemoLogin(body);
    const root=(await db.collection('schools').doc(schoolId).get()).data();
    const record=(await db.collection('demo_login_index').doc(localAliasKey(schoolId,identifier)).get()).data();
    // Always return a synthetic alias; never return a real email or private profile.
    const email=root?.status==='active'&&record?.schoolId===schoolId&&typeof record.email==='string'&&/^[-a-z0-9]+@example\.test$/.test(record.email)?
      record.email:'missing-'+localAliasKey(schoolId,identifier).slice(0,30)+'@example.test';
    return {email};
  }
  async function deferDemoPassword(identity,body){
    if(!deferEnabled)fail(404,'NOT_FOUND','Endpoint not found.');
    if(!only(body,[])||Object.keys(body).length)fail(400,'INVALID_REQUEST','Invalid request.');
    const uid=identity.uid,ref=credentialRef(db,uid),stamp=now();
    const age=Math.floor(+stamp/1000)-identity.auth_time;
    if(!Number.isInteger(identity.auth_time)||!Number.isFinite(age)||age<0||age>300)
      fail(401,'RECENT_LOGIN_REQUIRED','Sign in again before deferring the password change.');
    return db.runTransaction(async tx=>{
      const [snap,control]=await tx.getAll(ref,controlRef(db,uid));
      const row=snap.data();
      if(!accountOpen(control.data()))fail(403,'ACCOUNT_RESTRICTED','Account access restricted.');
      if(!eligible(uid,row,identity))fail(403,'DEFER_UNAVAILABLE','Password deferral unavailable.');
      // The user still has the initial password. Store only session time and expiry.
      const until=new Date(+stamp+deferMillis);
      tx.update(ref,{deferredAuthTime:identity.auth_time,deferredUntil:until});
      return {deferred:true,expiresAt:until.toISOString()};
    });
  }
  async function changeDemoPassword(identity,body){
    if(!local||!authDirectory?.updatePassword)fail(404,'NOT_FOUND','Endpoint not found.');
    if(!only(body,['password'])||typeof body.password!=='string'||body.password.length<8||body.password.length>128||
       !/[A-Za-z]/.test(body.password)||!/[0-9]/.test(body.password)||/[\x00-\x1f\x7f]/.test(body.password))
      fail(400,'INVALID_PASSWORD','Choose a valid new password with letters and numbers.');
    const age=Math.floor(now().getTime()/1000)-identity.auth_time;
    if(!Number.isInteger(identity.auth_time)||!Number.isFinite(age)||age<0||age>300)fail(401,'RECENT_LOGIN_REQUIRED','Sign in again before changing your password.');
    const uid=identity.uid,ref=credentialRef(db,uid);
    const [snap,control]=await Promise.all([ref.get(),controlRef(db,uid).get()]);
    const row=snap.data();
    if(!accountOpen(control.data()))fail(403,'ACCOUNT_RESTRICTED','Account access restricted.');
    if(row?.mustChange!==true||!/^([a-f0-9]{64})$/.test(row.initialDigest||''))fail(409,'PASSWORD_CHANGE_UNAVAILABLE','Password change is not pending.');
    const minimum=initialPasswordMinimum(uid,row,identity);
    if(body.password.length<minimum)fail(400,'INVALID_PASSWORD','Choose a new password meeting the account minimum.');
    const a=Buffer.from(demoPasswordDigest(uid,body.password),'hex'),b=Buffer.from(row.initialDigest,'hex');
    if(timingSafeEqual(a,b)||body.password===row.identifier)fail(400,'INVALID_PASSWORD','Choose a different password.');
    // A crash after Auth update leaves the control closed. Sign in with the
    // new password and retry; never unlock before the Auth write succeeds.
    await authDirectory.updatePassword(uid,body.password);
    await db.runTransaction(async tx=>{
      const [current,ctrl]=await tx.getAll(ref,controlRef(db,uid));
      if(!accountOpen(ctrl.data()))fail(403,'ACCOUNT_RESTRICTED','Account access restricted.');
      if(current.data()?.mustChange!==true)return;
      tx.set(ref,{mustChange:false,changedAt:now()});
    });
    return {changed:true};
  }
  return {credentialRequired,getProfile,updateProfile,resolveDemoLogin,changeDemoPassword,deferDemoPassword};
}
module.exports={parseProfile,parseOfficialProfile,authProviderOk,localAliasKey,demoPasswordDigest,createProfileRepository};
