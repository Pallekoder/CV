// node render.js out.png WxH cols view.json...   view = {file, eye, look, fov, fog, bg}
const fs=require('fs'),path=require('path');const pw=(()=>{try{return require('playwright')}catch{return require('/opt/node22/lib/node_modules/playwright')}})();
const [,,out,size,cols,spec]=process.argv;const [W,Hh]=size.split('x').map(Number);const views=JSON.parse(fs.readFileSync(spec));
for(const v of views)v.data=JSON.parse(fs.readFileSync(v.file)).parts;
const three=fs.readFileSync(require.resolve('three').replace('three.cjs','three.module.js'),'utf8');
(async()=>{const b=await pw.chromium.launch({args:['--use-gl=swiftshader','--enable-webgl','--ignore-gpu-blocklist']});
const http=require('http');const srv=http.createServer((q,r)=>{const p=q.url==='/'?null:path.join(__dirname,'node_modules/three/build',path.basename(q.url));
 if(!p){r.setHeader('content-type','text/html');return r.end('<body style="margin:0;background:#222"></body>')}r.setHeader('content-type','text/javascript');r.end(fs.readFileSync(p))}).listen(0);
const pg=await b.newPage({viewport:{width:W*cols,height:Hh*Math.ceil(views.length/cols)}});pg.on('console',m=>console.log(m.text()));pg.on('pageerror',e=>console.log('PE',e.message));
await pg.goto('http://localhost:'+srv.address().port+'/');
await pg.evaluate(async({views,W,Hh})=>{const T=await import('/three.module.js');document.body.style.cssText+='display:flex;flex-wrap:wrap';
const r=new T.WebGLRenderer({antialias:true,preserveDrawingBuffer:true});r.setSize(W,Hh);r.shadowMap.enabled=true;
const G={block:new T.BoxGeometry(1,1,1),ball:new T.SphereGeometry(.5,28,18),egg:new T.SphereGeometry(.5,28,18),cylinder:new T.CylinderGeometry(.5,.5,1,32).rotateZ(Math.PI/2)};
{const p=[[-.5,-.5,-.5],[-.5,-.5,.5],[-.5,.5,.5],[.5,-.5,-.5],[.5,-.5,.5],[.5,.5,.5]];const t=[0,1,2,3,5,4,0,3,4,0,4,1,1,4,5,1,5,2,0,2,5,0,5,3];const g=new T.BufferGeometry();g.setAttribute('position',new T.Float32BufferAttribute(t.flatMap(i=>p[i]),3));g.computeVertexNormals();G.wedge=g}
for(const v of views){const s=new T.Scene();s.background=new T.Color(v.bg||'#5b6b8c');if(v.fog)s.fog=new T.Fog(v.bg,v.fog[0],v.fog[1]);
 s.add(new T.HemisphereLight(0xffffff,0x8888aa,v.hemi||1.6));const d=new T.DirectionalLight(0xffffff,v.sun||2);d.position.set(...(v.sunAt||[-20,50,-40]));d.castShadow=true;d.shadow.camera.left=d.shadow.camera.bottom=-60;d.shadow.camera.right=d.shadow.camera.top=60;d.shadow.mapSize.set(2048,2048);
 if(v.look){d.position.add(new T.Vector3(...v.look));d.target.position.set(...v.look);s.add(d.target)}s.add(d);
 for(const q of v.data){const neon=q.n==='Neon';const c=new T.Color().setRGB(...q.c,T.SRGBColorSpace);const o={color:c,transparent:q.t>0,opacity:1-q.t,side:q.s==='wedge'?T.DoubleSide:T.FrontSide};
  if(q.t>0)o.depthWrite=false;const m=neon?new T.MeshBasicMaterial(o):new T.MeshStandardMaterial({...o,roughness:q.n==='Metal'?.35:.75,metalness:q.n==='Metal'?.3:0});
  const e=new T.Mesh(G[q.s],m);const sz=q.s==='ball'?[Math.min(...q.d),Math.min(...q.d),Math.min(...q.d)]:q.d;const[a,b,c2,r0,r1,r2,r3,r4,r5,r6,r7,r8]=q.m;
  e.matrixAutoUpdate=false;e.matrix.set(r0,r1,r2,a,r3,r4,r5,b,r6,r7,r8,c2,0,0,0,1).multiply(new T.Matrix4().makeScale(...sz));e.castShadow=!neon&&!q.t;e.receiveShadow=!neon;s.add(e)}
 if(v.ground){const g=new T.Mesh(new T.BoxGeometry(v.ground[0]||400,.1,400),new T.MeshStandardMaterial({color:v.ground[1]}));g.position.set(v.look?.[0]||0,v.ground[2]-.05,v.look?.[2]||0);g.receiveShadow=true;s.add(g)}
 const cam=new T.PerspectiveCamera(v.fov||45,W/Hh,.1,2000);cam.position.set(...v.eye);cam.lookAt(...v.look);r.render(s,cam);
 const im=new Image();im.src=r.domElement.toDataURL();im.width=W;im.height=Hh;await im.decode();document.body.append(im)}
},{views,W,Hh});await pg.screenshot({path:out});await b.close();srv.close()})();
