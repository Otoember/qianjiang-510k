// Run with Node after compiling rtc_web.dart into .tools/rtc.js.
const { chromium }=require('playwright-core');
const { readFileSync }=require('node:fs');
const http=require('node:http');
const assert=require('node:assert/strict');
async function run(){
 const js=readFileSync('.tools/rtc.js');
 const server=http.createServer((req,res)=>{
   res.setHeader('Content-Type',req.url==='/rtc.js'?'application/javascript':'text/html');
   res.end(req.url==='/rtc.js'?js:'<meta charset="utf-8"><script src="/rtc.js"></script>');
 });
 await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
 let browser;
 try{
   browser=await chromium.launch({channel:'chrome',headless:true});
   const url='http://127.0.0.1:'+server.address().port+'/#';
   const scores=new Map();
   let restored=false,paused=false,invite;
   let failure;
   async function launch(name){
     const p=await browser.newPage();
     p.on('console',msg=>{
       const text=msg.text();
       if(text.startsWith('INVITE ')){invite=text.slice(7);return;}
       if(text==='RESTORED')restored=true;
       if(text==='PAUSED')paused=true;
       if(text.startsWith('FINAL '))scores.set(name,text);
       if(text.startsWith('FAILED '))failure=text;
       console.log(name,text.slice(0,180));
     });
     p.on('pageerror',e=>{failure=e.message;console.error(e.message.slice(0,200))});
     await p.goto(url+name+(invite?','+invite:''));
   }
   async function until(f){
     const deadline=Date.now()+65000;
     while(!f()){
       if(failure||Date.now()>deadline)throw Error(failure||'Timed out');
       await new Promise(resolve=>setTimeout(resolve,150));
     }
   }
   await launch('A');await until(()=>invite);
   await Promise.all(['B','C','D'].map(launch));
   await until(()=>scores.size===4);
   assert.equal(new Set(scores.values()).size,1);
   assert.ok(restored&&paused);
   console.log('PASS four real WebRTC endpoints, three direct DataChannels, identical settlement');
 }finally{if(browser)await browser.close();server.close()}
}
run().catch(e=>{console.error(e);process.exitCode=1});
