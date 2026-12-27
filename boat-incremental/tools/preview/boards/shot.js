const {chromium}=require('/opt/node-tools/node_modules/playwright');const fs=require('fs');
const list=JSON.parse(fs.readFileSync(process.argv[2])),pre=process.argv[3],per=+(process.argv[4]||9),cols=+(process.argv[5]||3);
const font=fs.readFileSync('node_modules/@fontsource/fredoka-one/files/fredoka-one-latin-400-normal.woff2').toString('base64');
const rgb=(c,t=0)=>`rgba(${c[0]},${c[1]},${c[2]},${1-t})`;
function el(o){ // -> html
 if(!o.pos) return ''; if(!o.vis) return '';
 let s=`position:absolute;box-sizing:border-box;left:calc(${o.pos[0]*100}% + ${o.pos[1]}px);top:calc(${o.pos[2]*100}% + ${o.pos[3]}px);width:calc(${o.size[0]*100}% + ${o.size[1]}px);height:calc(${o.size[2]*100}% + ${o.size[3]}px);z-index:${o.z};`;
 s+=`transform:translate(${-o.anchor[0]*100}%,${-o.anchor[1]*100}%) rotate(${o.rot}deg);`;
 let bg=rgb(o.bg,o.bt),max=100,stroke='';
 for(const c of o.c){ if(c.k=='UICorner')s+=`border-radius:${c.r}px;`; if(c.k=='UIStroke'){ if(c.ctx)stroke=`-webkit-text-stroke:${c.t*2}px ${rgb(c.col)};paint-order:stroke fill;`; else s+=`box-shadow:0 0 0 ${c.t}px ${rgb(c.col)};`;} if(c.k=='UITextSizeConstraint')max=c.max;
  if(c.k=='UIGradient'){const m=(g)=>rgb(o.bg.map((v,i)=>v*g[i]/255),o.bt);bg=`linear-gradient(${m(c.g[0])},${m(c.g[1])})`}}
 s+=`background:${bg};`; if(o.clip)s+='overflow:hidden;';
 let inner=''; if(o.text) inner=`<div class=t data-max=${max} style="color:${rgb(o.tc)};opacity:${1-o.tt};${stroke}justify-content:${{Left:'flex-start',Right:'flex-end',Center:'center'}[o.xa]};text-align:${o.xa.toLowerCase()};white-space:${o.wrap?'normal':'pre'}"><span>${o.text}</span></div>`;
 return `<div style="${s}">${inner}${o.c.map(el).join('')}</div>`;}
(async()=>{const b=await chromium.launch();const p=await b.newPage({viewport:{width:1500,height:900}});
for(let i=0,n=0;i<list.length;i+=per,n++){const cw=1480/cols;
 const h=`<style>@font-face{font-family:F;src:url(data:font/woff2;base64,${font})}body{margin:8px;background:#6a7486;font-family:F,'Noto Color Emoji',sans-serif}.g{display:grid;grid-template-columns:repeat(${cols},1fr);gap:8px}.t{position:absolute;inset:0;display:flex;align-items:center;line-height:1}.n{font:11px sans-serif}</style><div class=g>`+
 list.slice(i,i+per).map(x=>{const k=(cw-10)/x.w,kk=Math.min(k,.8);return `<div><div class=n>${x.name}</div><div style="width:${x.w*kk}px;height:${x.h*kk}px;overflow:hidden;border-radius:10px"><div class=root style="position:relative;width:${x.w}px;height:${x.h}px;transform:scale(${kk});transform-origin:0 0;${x.bg?`background:${x.bg}`:''}">${x.tree.c.map(el).join('')}</div></div></div>`}).join('')+'</div>';
 await p.setContent(h);await p.evaluate(()=>document.fonts.ready);
 const small=await p.evaluate(()=>{const out=[];document.querySelectorAll('.t').forEach(t=>{const s=t.firstChild;let lo=6,hi=+t.dataset.max;const W=t.clientWidth,H=t.clientHeight;while(lo<hi){const m=Math.ceil((lo+hi)/2);s.style.fontSize=m+'px';if(s.offsetWidth<=W&&s.offsetHeight<=H+1&&s.scrollWidth<=W)lo=m;else hi=m-1}s.style.fontSize=lo+'px';if(lo<17)out.push(lo+' '+s.textContent)});return out});
 if(small.length)console.log('small text',n,[...new Set(small)].join(' | '));
 await p.screenshot({path:`${pre}_${n}.png`,fullPage:true});}
await b.close()})();
