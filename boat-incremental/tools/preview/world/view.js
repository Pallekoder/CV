const { chromium } = require('playwright'); const fs = require('fs'), http = require('http'), path = require('path');
const D = __dirname;
const html = `<body style="margin:0"><script type="importmap">{"imports":{"three":"/node_modules/three/build/three.module.js"}}</script><script type="module">
import * as T from 'three';
const W=1200,H=700;const R=new T.WebGLRenderer({antialias:true,preserveDrawingBuffer:true});R.setSize(W,H);R.shadowMap.enabled=true;R.shadowMap.type=T.PCFSoftShadowMap;document.body.append(R.domElement);
const data=await (await fetch('/parts.json')).json();
const S=new T.Scene();const hemi=new T.HemisphereLight(0xffffff,0x8888aa,1.7);S.add(hemi);
const sun=new T.DirectionalLight(0xfff2dd,2.4);sun.castShadow=true;sun.shadow.mapSize.set(2048,2048);const sc=sun.shadow.camera;sc.left=sc.bottom=-130;sc.right=sc.top=130;sc.far=500;sun.shadow.bias=-0.0008;sun.shadow.normalBias=.3;S.add(sun,sun.target);
const box=new T.BoxGeometry(1,1,1),cyl=new T.CylinderGeometry(.5,.5,1,24).rotateZ(-Math.PI/2),sph=new T.SphereGeometry(.5,20,14);
const wd=new T.BufferGeometry();{const a=[-.5,-.5,-.5],b=[.5,-.5,-.5],c=[-.5,-.5,.5],d=[.5,-.5,.5],e=[-.5,.5,.5],f=[.5,.5,.5];const t=[a,e,f,a,f,b, c,d,f,c,f,e, a,b,d,a,d,c, a,c,e, b,f,d];wd.setAttribute('position',new T.Float32BufferAttribute(t.flat(),3));wd.computeVertexNormals();}
const G={Block:box,Cylinder:cyl,Ball:sph,Wedge:wd};
const mats=new Map();function mat(p){const k=[p.k,p.m,p.t].join();if(!mats.has(k)){const c=new T.Color().setRGB(...p.k,T.SRGBColorSpace);const o={color:c,transparent:p.t>0,opacity:p.m=='ForceField'?.3:1-p.t,side:p.h=='Wedge'?2:0,depthWrite:p.t<.3};mats.set(k,p.m=='Neon'?new T.MeshBasicMaterial(o):new T.MeshLambertMaterial(o));}return mats.get(k)}
function txt(p){const c=document.createElement('canvas');c.width=512;c.height=512*p.s[1]/p.s[0]|0;const x=c.getContext('2d');x.fillStyle='#26305a';x.fillRect(0,0,c.width,c.height);x.strokeStyle='#5fd';x.lineWidth=10;x.strokeRect(5,5,c.width-10,c.height-10);x.fillStyle='#fff';x.textAlign='center';x.font='bold 54px sans-serif';const L=p.kind=='sign'?[p.arg]:[p.g=='RankMachine'?'ROLL SCREEN':p.kind||p.g, p.arg||''];L.forEach((l,i)=>x.fillText(l,256,c.height/2+18+(i-(L.length-1)/2)*70,480));const t=new T.CanvasTexture(c);t.colorSpace=T.SRGBColorSpace;return new T.MeshBasicMaterial({map:t})}
const objs=[];function add(p){const m=new T.Mesh(G[p.h],mat(p));const c=p.c;m.matrixAutoUpdate=false;m.matrix.set(c[3]*p.s[0],c[4]*p.s[1],c[5]*p.s[2],c[0],c[6]*p.s[0],c[7]*p.s[1],c[8]*p.s[2],c[1],c[9]*p.s[0],c[10]*p.s[1],c[11]*p.s[2],c[2],0,0,0,1);m.castShadow=p.sh;m.receiveShadow=true;m.userData=p;S.add(m);objs.push(m);
 if(p.g=='Board'||p.g=='RankMachine'){const q=new T.Mesh(new T.PlaneGeometry(1,1),txt(p));q.matrixAutoUpdate=false;q.matrix.copy(m.matrix).multiply(new T.Matrix4().makeRotationY(Math.PI)).multiply(new T.Matrix4().makeTranslation(0,0,.52));q.userData=p;S.add(q);objs.push(q)}}
data.parts.forEach(add);
const sway=p=>{p=Math.max(0,Math.min(1010,p));const i=Math.floor(p);return data.sway[i]+((data.sway[i+1]??0)-data.sway[i])*(p-i)};
for(let i=1;i<=1010;i++){const r=data.regions.find(r=>i<=r.to);add({s:[12,1,8.4],c:[sway(i-.5),-.5,-(i-.5)*8,1,0,0,0,1,0,0,0,1],k:r.wood.map(v=>v/255*.95),m:'Wood',t:0,h:'Block',sh:false,g:'plank'})}
const water=new T.Mesh(new T.PlaneGeometry(520,9200).rotateX(-Math.PI/2),new T.MeshPhongMaterial({color:0x3377cc,shininess:60}));water.position.set(252,-3,-4000);water.receiveShadow=true;S.add(water);
window.shot=(o)=>{const r=data.regions[o.g-1];const rgb=a=>new T.Color().setRGB(a[0]/255,a[1]/255,a[2]/255,T.SRGBColorSpace);S.background=rgb(r.sky);S.fog=new T.Fog(rgb(r.sky),150,520);water.material.color=rgb(r.water);
 const c=new T.PerspectiveCamera(o.fov||70,W/H,.3,900);c.position.set(...o.p);c.lookAt(...o.t);const t=new T.Vector3(...o.t);sun.target.position.copy(t);sun.position.copy(t).add(new T.Vector3(70,150,50));
 objs.forEach(m=>{const d=m.userData;m.visible=Math.abs(d.c[2]-o.p[2])<560&&!(d.g=='RoomDoor'&&o.open)&&!(d.g=='RegionGate'&&o.open)});R.render(S,c)};
window.ready=1</script>`;
const srv = http.createServer((q, s) => { if (q.url == '/') { s.setHeader('content-type', 'text/html'); return s.end(html) } const f = path.join(D, q.url); if (!fs.existsSync(f)) { s.statusCode = 404; return s.end() } s.setHeader('content-type', f.endsWith('js') ? 'text/javascript' : 'application/json'); s.end(fs.readFileSync(f)) }).listen(8791);
(async () => {
  const rooms = JSON.parse(fs.readFileSync(D + '/parts.json')).rooms;
  const b = await chromium.launch({ args: ['--use-gl=swiftshader', '--enable-unsafe-swiftshader'] }); const p = await b.newPage({ viewport: { width: 1200, height: 700 } });
  p.on('pageerror', e => console.log('ERR', e.message)); p.on('console', m => m.type() == 'error' && console.log(m.text()));
  await p.goto('http://localhost:8791/'); await p.waitForFunction('window.ready', null, { timeout: 60000 });
  for (const a of process.argv.slice(2)) {
    let o, m;
    if (m = a.match(/^canal(\d+)(l?)$/)) { const z = -m[1] * 8; const g = [110,230,360,490,620,745,870,1010].findIndex(t => +m[1] <= t) + 1; o = m[2] ? { g, p: [75, 18, z + 20], t: [-10, 10, z - 25], open: 0 } : { g, p: [12, 11, z + 16], t: [10, 8, z - 40], open: 0 } }
    else if (a == 'home') o = { g: 1, p: [2, 11, 36], t: [-12, 7, 0] }
    else if (a == 'home2') o = { g: 1, p: [45, 30, 45], t: [-20, 5, 15] }
    else if (a == 'end') o = { g: 8, p: [55, 26, -8000], t: [-10, 20, -8110] }
    else if (a == 'end2') o = { g: 8, p: [0, 9, -8060], t: [-8, 10, -8110] }
    else { const r = rooms.find(r => r.id == a.replace(/_.*/, '')); const z = -r.piece * 8; o = a.endsWith('_f') ? { g: r.region, p: [32, 14, z + 6], t: [-20, 11, z] } : a.endsWith('_t') ? { g: r.region, p: [18, 50, z + 1], t: [-42, 0, z], open: 1 } : { g: r.region, p: [-6, 13, z], t: [-50, 6, z], open: 1, fov: 82 } }
    await p.evaluate(o => shot(o), o); await p.screenshot({ path: `${D}/${a}.png` });
  }
  await b.close(); srv.close();
})();
