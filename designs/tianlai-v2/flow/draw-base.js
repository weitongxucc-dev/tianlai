// Rebuild only this generated full-flow document, not the accepted three-screen file.
await figma.loadFontAsync({family:'Noto Sans CJK SC',style:'Regular'});
await figma.loadFontAsync({family:'Noto Sans CJK SC',style:'Medium'});
if(figma.root.children.some(p=>!['Page 1','01 · 四个首页','02 · 音乐','03 · 记录','04 · 小桐相册','05 · 陪伴'].includes(p.name)))throw Error('Unexpected document; refusing to redraw');
const first=figma.root.children[0];for(const p of [...figma.root.children].slice(1))p.remove();for(const n of [...first.children])n.remove();
const rgb=h=>({r:parseInt(h.slice(1,3),16)/255,g:parseInt(h.slice(3,5),16)/255,b:parseInt(h.slice(5,7),16)/255,a:1});
const solid=c=>[{type:'SOLID',color:{r:c.r,g:c.g,b:c.b},opacity:c.a??1}];
function rect(p,x,y,w,h,c,r=0,name='形状'){const n=figma.createRectangle();p.appendChild(n);n.name=name;n.x=x;n.y=y;n.resize(w,h);n.cornerRadius=Math.min(r,w/2,h/2);n.fills=typeof c==='string'?solid(rgb(c)):c;n.strokes=[];return n}
function frame(p,x,y,w,h,name,c='#fff',r=0){const n=figma.createFrame();p.appendChild(n);n.name=name;n.x=x;n.y=y;n.resize(w,h);n.fills=solid(rgb(c));n.cornerRadius=r;n.clipsContent=true;return n}
function text(p,str,x,y,w,size=16,weight=400,c='#152232',lh=size*1.5){const n=figma.createText();p.appendChild(n);n.name=str.slice(0,30);n.fontName={family:'Noto Sans CJK SC',style:weight>=500?'Medium':'Regular'};n.fontSize=size;n.characters=str;n.lineHeight={unit:'PIXELS',value:lh};n.fills=typeof c==='string'?solid(rgb(c)):solid(c);n.resize(w,Math.max(lh,30));n.textAutoResize='WIDTH_AND_HEIGHT';n.x=x;n.y=y;return n}
const images={};for(const [key,b64] of Object.entries(layout.assets)){const bytes=Uint8Array.from(atob(b64),c=>c.charCodeAt(0));images[key]=figma.createImage(bytes).hash;}
function image(p,x,y,w,h,key,r=0,name='摄影'){return rect(p,x,y,w,h,[{type:'IMAGE',imageHash:images[key],scaleMode:'FILL'}],r,name)}

function renderScreen(p,s){
 for(const a of s.items){let n;
  if(a.type==='image')n=image(p,a.x,a.y,a.w,a.h,a.key,a.radius,a.name);
  if(a.type==='box'){
   n=rect(p,a.x,a.y,a.w,a.h,a.bg&&a.bg.a>0?solid(a.bg):[],a.radius,a.name);
   if(a.borderWidth>0&&a.border?.a>0){if(a.borderSide==='all'){n.strokes=solid(a.border);n.strokeWeight=a.borderWidth;}else if(a.borderSide==='Bottom'||a.borderSide==='Top'){rect(p,a.x,a.y+(a.borderSide==='Bottom'?a.h-a.borderWidth:0),a.w,a.borderWidth,solid(a.border),0,'分隔线');}}
  }
  if(a.type==='text')n=text(p,a.text,a.x,a.y,a.w,a.size,a.weight,a.color,a.lineHeight);
  if(a.type==='svg'){n=figma.createNodeFromSvg(a.svg);p.appendChild(n);n.name=a.name;n.fills=[];n.resize(a.w,a.h);n.x=a.x;n.y=a.y;}
  if(a.type==='seek'){rect(p,a.x,a.y,a.w,a.h,solid({...rgb('#ffffff'),a:.2}),2,'播放进度轨道');rect(p,a.x,a.y,a.w*a.value,a.h,'#ffffff',2,'已播放');n=rect(p,a.x+a.w*a.value-3.5,a.y-2,7,7,'#ffffff',3.5,'进度拖动点');}
  if(n)n.opacity=a.opacity;
 }

}

const groups=[['01 · 四个首页',[0,1,2,3]],['02 · 音乐',[4,5,6,7]],['03 · 记录',[8,9]],['04 · 小桐相册',[10,11,12,13]],['05 · 陪伴',[14,15,16,17]]];
let firstBoard;
for(let g=0;g<groups.length;g++){
 const [name,indices]=groups[g],page=g===0?first:figma.createPage();page.name=name;
 const board=frame(page,0,0,54+indices.length*432,1050,name,'#e8edf3');if(!firstBoard)firstBoard=board;
 text(board,'天籁之声 · '+name.split(' · ')[1],54,34,1600,28,500);text(board,'完整交互原型对应稿 · 全部为示例内容 · 动态流程见 app.html',54,82,1600,13,400,'#607188');
 indices.forEach((idx,i)=>{const s=layout.screens[idx],x=54+i*432;text(board,s.title,x,126,390,16,500);const p=frame(board,x,164,390,844,s.title,'#ffffff',32);image(p,0,0,390,844,s.background,0,'背景材质 · 位图');renderScreen(p,s)});
}
figma.currentPage=first;figma.viewport.scrollAndZoomIntoView([firstBoard]);return {pages:figma.root.children.map(p=>p.name),nodes:figma.root.findAll().length};
