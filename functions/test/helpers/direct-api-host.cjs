'use strict';
// Local diagnostic only. Never import this module from a deployment entrypoint.
const http=require('node:http');
const {monitorEventLoopDelay,performance}=require('node:perf_hooks');
const project='demo-qr-attendly',port=5051,prefix='/'+project+'/asia-southeast1/qrApi';
const directMode='persistent-http';
function assertDirectEnvironment(env=process.env){
  if(env.QR_LOAD_API_MODE!==directMode||env.GCLOUD_PROJECT!==project||
    !/^(localhost|127\.0\.0\.1):8188$/.test(env.FIRESTORE_EMULATOR_HOST||'')||
    !/^(localhost|127\.0\.0\.1):9099$/.test(env.FIREBASE_AUTH_EMULATOR_HOST||'')||
    ['GOOGLE_CLOUD_PROJECT','GCLOUD_PROJECT_ID','FIREBASE_PROJECT_ID'].some(k=>env[k]&&env[k]!==project)||
    env.QR_PRIVATE_DEMO_DEFER==='1'||env.GOOGLE_APPLICATION_CREDENTIALS)
    throw Error('Direct load host requires explicit synthetic local Auth and Firestore emulators.');
}
function loadApiBase(env=process.env){
  if(env.QR_LOAD_API_MODE===undefined)return 'http://127.0.0.1:5001'+prefix;
  assertDirectEnvironment(env);
  return 'http://127.0.0.1:'+port+prefix;
}
const maxBody=1024*1024;
function createDirectServer(handler){
  let active=0,peak=0,completed=0,errors=0,peakRss=process.memoryUsage().rss;
  const start=performance.now(),cpu=process.cpuUsage(),loop=monitorEventLoopDelay({resolution:20});
  loop.enable();
  const monitor=setInterval(()=>{peakRss=Math.max(peakRss,process.memoryUsage().rss);},500);
  monitor.unref();
  const server=http.createServer(async(req,res)=>{
    active++;peak=Math.max(peak,active);
    const send=(code,body)=>{
      if(res.writableEnded||res.destroyed)return;
      res.statusCode=code;
      res.setHeader('content-type','application/json; charset=utf-8');
      res.setHeader('cache-control','no-store');
      res.end(JSON.stringify(body));
    };
    const invalid=(code=400)=>send(code,{error:{code:'INVALID_DIAGNOSTIC_REQUEST',message:'Invalid request.'}});
    try{
      const url=new URL(req.url,'http://127.0.0.1');
      if(!url.pathname.startsWith(prefix+'/'))return invalid(404);
      const query=Object.create(null);
      for(const [key,value] of url.searchParams){
        if(Object.hasOwn(query,key))query[key]=Array.isArray(query[key])?[...query[key],value]:[query[key],value];
        else query[key]=value;
      }
      let body;
      if(req.method==='POST'){
        if(!/^application\/json(?:\s*;|$)/i.test(req.headers['content-type']||''))return invalid(415);
        const chunks=[];let size=0,oversize=false;
        for await(const chunk of req){
          size+=chunk.length;
          if(size>maxBody){oversize=true;continue;}
          chunks.push(chunk);
        }
        if(oversize)return invalid(413);
        try{body=JSON.parse(Buffer.concat(chunks).toString('utf8'));}catch(_){return invalid();}
      }
      const request={path:url.pathname.slice(prefix.length),method:req.method,query,body,
        get:key=>req.headers[key.toLowerCase()]};
      const response={
        set(key,value){if(!res.headersSent&&!res.destroyed)res.setHeader(key,value);return this;},
        status(code){res.statusCode=code;return this;},
        json(value){send(res.statusCode,value);return this;},
      };
      await handler(request,response);
      if(!res.writableEnded&&!res.destroyed)send(500,{error:{code:'DIAGNOSTIC_HANDLER_NO_RESPONSE'}});
    }catch(_){
      errors++;send(500,{error:{code:'DIAGNOSTIC_HOST_ERROR'}});
    }finally{active--;completed++;peakRss=Math.max(peakRss,process.memoryUsage().rss);}
  });
  server.on('close',()=>{clearInterval(monitor);loop.disable();});
  const snapshot=()=>{
    const usage=process.cpuUsage(cpu);
    return {mode:directMode,active,peakHandlerRequests:peak,completed,hostErrors:errors,
      elapsedMs:Math.round(performance.now()-start),cpuUserMs:Math.round(usage.user/1000),cpuSystemMs:Math.round(usage.system/1000),
      peakRssMiB:Math.round(peakRss/1048576),eventLoopP95Ms:Math.round(loop.percentile(95)/1000000*100)/100};
  };
  return {server,snapshot};
}
module.exports={project,port,prefix,directMode,assertDirectEnvironment,loadApiBase,createDirectServer};
