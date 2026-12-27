'use strict';
const assert=require('node:assert/strict');

// In-memory adapter for exercising the production repository; not a Firebase
// Rules emulator or a concurrency simulator. Every transaction checks reads
// before writes and applies its writes only after successful completion.
function createMemoryFirestore(docs=new Map()){
  // Date values mimic the Admin SDK Timestamp surface on snapshots only.
  const sdkData=data=>data&&Object.fromEntries(Object.entries(data).map(([k,v])=>{
    if(v instanceof Date){const copy=new Date(v);copy.toDate=()=>copy;return [k,copy];}
    return [k,v];
  }));
  function ref(path){return {path,id:path.split('/').at(-1),collection:n=>query(path+'/'+n),
    doc:n=>ref(path+'/'+n),get:async()=>get(ref(path))};}
  function query(path,filters=[],sort=null,size=Infinity,after=null,group=false){
    return {...ref(path),kind:'query',filters,sort,size,after,group,
      where:(key,op,v)=>query(path,[...filters,[key,op,v]],sort,size,after,group),
      orderBy:(key,dir='asc')=>query(path,filters,[key,dir],size,after,group),
      limit:n=>query(path,filters,sort,n,after,group),get:async()=>get(query(path,filters,sort,size,after,group)),
      startAfter:snap=>query(path,filters,sort,size,snap.ref.path,group),
      count:()=>({get:async()=>({data:()=>({count:get(query(path,filters,sort,size,after,group)).docs.length})})})};
  }
  function snap(path){return {id:path.split('/').at(-1),ref:ref(path),exists:docs.has(path),data:()=>sdkData(docs.get(path))};}
  function get(r){
    if(r.kind!=='query')return snap(r.path);
    let rows=[...docs.keys()].filter(p=>r.group?p.split('/').at(-2)===r.path:p.startsWith(r.path+'/')&&p.split('/').length===r.path.split('/').length+1)
      .map(snap).filter(d=>r.filters.every(([k,op,v])=>{
        const x=d.data()[k];
        if(op==='==')return x===v;
        if(op==='>')return x>v;
        if(op==='>=')return x>=v;
        if(op==='<')return x<v;
        if(op==='<=')return x<=v;
        if(op==='array-contains')return Array.isArray(x)&&x.includes(v);
        if(op==='in')return Array.isArray(v)&&v.includes(x);
        throw Error('Unsupported test query operator '+op);
      }));
    if(r.sort){const [k,dir]=r.sort,val=d=>k==='__name__'?d.ref.path:d.data()[k];rows=rows.filter(d=>val(d)!==undefined);
      rows.sort((a,b)=>((val(a)<val(b)?-1:val(a)>val(b)?1:0)||a.ref.path.localeCompare(b.ref.path))*(dir==='desc'?-1:1));}
    else rows.sort((a,b)=>a.ref.path.localeCompare(b.ref.path));
    if(r.after)rows=rows.slice(rows.findIndex(d=>d.ref.path===r.after)+1);
    return {docs:rows.slice(0,r.size)};
  }
  let lastWrites=0;
  const db={collection:query,doc:ref,collectionGroup:path=>query(path,[],null,Infinity,null,true),
    recursiveDelete:async r=>{for(const k of [...docs.keys()])if(k===r.path||k.startsWith(r.path+'/'))docs.delete(k);},
    getAll:async(...refs)=>refs.map(get),runTransaction:async fn=>{
    const writes=[],read=async r=>{assert.equal(writes.length,0,'all reads must precede writes');return get(r);};
    const result=await fn({get:read,getAll:async(...refs)=>Promise.all(refs.map(read)),
      create:(r,d)=>{assert.ok(!docs.has(r.path),'duplicate '+r.path);writes.push(()=>docs.set(r.path,d));},
      update:(r,d)=>{assert.ok(docs.has(r.path),'missing '+r.path);writes.push(()=>docs.set(r.path,{...docs.get(r.path),...d}));},
      set:(r,d,opts)=>writes.push(()=>docs.set(r.path,opts?.merge?{...docs.get(r.path),...d}:d)),
      delete:r=>writes.push(()=>docs.delete(r.path))});
    assert.ok(writes.length<=500);lastWrites=writes.length;writes.forEach(w=>w());return result;
  }};
  return {docs,db,lastWrites:()=>lastWrites};
}
module.exports={createMemoryFirestore};
