const {chromium}=require('/opt/node-tools/node_modules/playwright');const http=require('http'),fs=require('fs'),path=require('path');
(async()=>{const srv=http.createServer((q,s)=>{const f=path.join(__dirname,q.url.split('?')[0]);if(!fs.existsSync(f)){s.writeHead(404);return s.end()}s.setHeader('Content-Type',{'.js':'text/javascript','.html':'text/html','.json':'application/json'}[path.extname(f)]||'');s.end(fs.readFileSync(f))}).listen(0);
const b=await chromium.launch({args:['--use-gl=swiftshader','--enable-webgl','--ignore-gpu-blocklist','--enable-unsafe-swiftshader']});const p=await b.newPage({viewport:{width:960,height:600}});p.on('console',m=>console.log(m.text()));p.on('pageerror',e=>console.log(e));
await p.goto('http://localhost:'+srv.address().port+'/page.html');await p.waitForFunction('window.ok');
const list=(process.argv[2]||'').split(',').filter(Boolean).map(Number);const views=['bow','stern','side','top'];
const all=list.length?list:[...Array(24)].map((_,i)=>i+1);
for(const i of all){const im=[];for(const v of views){await p.evaluate(([i,v])=>shot(i,v),[i-1,v]);im.push(await p.evaluate(()=>document.querySelector('canvas').toDataURL('image/png')))}
const q=await b.newPage({viewport:{width:1920,height:1200}});await q.setContent('<body style="margin:0;font-size:0;width:1920px">'+im.map(x=>`<img src="${x}">`).join(''));await q.screenshot({path:`stage_${String(i).padStart(2,'0')}.png`});await q.close()}
if(!list.length){await p.setViewportSize({width:1900,height:1000});await p.reload();await p.waitForFunction('window.ok');await p.evaluate(()=>fleet());await p.screenshot({path:'fleet.png'})}
await b.close();srv.close()})();
