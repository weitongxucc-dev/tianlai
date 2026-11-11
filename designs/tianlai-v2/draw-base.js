// OpenPencil 0.16. Run only against this generated document; rebuilds its pages.
await figma.loadFontAsync({family:'Noto Sans CJK SC',style:'Regular'});
await figma.loadFontAsync({family:'Noto Sans CJK SC',style:'Medium'});
if(figma.root.children.some(p=>!['Page 1','01 · 第二版三屏','02 · 视觉语言'].includes(p.name)))throw Error('Unexpected document; refusing to redraw');
const first=figma.root.children[0];for(const p of [...figma.root.children].slice(1))p.remove();for(const n of [...first.children])n.remove();first.name='01 · 第二版三屏';
const rgb=h=>({r:parseInt(h.slice(1,3),16)/255,g:parseInt(h.slice(3,5),16)/255,b:parseInt(h.slice(5,7),16)/255,a:1});
const solid=c=>[{type:'SOLID',color:{r:c.r,g:c.g,b:c.b},opacity:c.a??1}];
function rect(p,x,y,w,h,c,r=0,name='形状'){const n=figma.createRectangle();p.appendChild(n);n.name=name;n.x=x;n.y=y;n.resize(w,h);n.cornerRadius=Math.min(r,w/2,h/2);n.fills=typeof c==='string'?solid(rgb(c)):c;n.strokes=[];return n}
function frame(p,x,y,w,h,name,c='#fff',r=0){const n=figma.createFrame();p.appendChild(n);n.name=name;n.x=x;n.y=y;n.resize(w,h);n.fills=solid(rgb(c));n.cornerRadius=r;n.clipsContent=true;return n}
function text(p,str,x,y,w,size=16,weight=400,c='#152232',lh=size*1.5){const n=figma.createText();p.appendChild(n);n.name=str.slice(0,30);n.fontName={family:'Noto Sans CJK SC',style:weight>=500?'Medium':'Regular'};n.fontSize=size;n.characters=str;n.lineHeight={unit:'PIXELS',value:lh};n.fills=typeof c==='string'?solid(rgb(c)):solid(c);n.resize(w,Math.max(lh,30));n.textAutoResize='WIDTH_AND_HEIGHT';n.x=x;n.y=y;return n}
const images={};for(const [key,b64] of Object.entries(layout.assets)){const bytes=Uint8Array.from(atob(b64),c=>c.charCodeAt(0));images[key]=figma.createImage(bytes).hash;}
function image(p,x,y,w,h,key,r=0,name='摄影'){return rect(p,x,y,w,h,[{type:'IMAGE',imageHash:images[key],scaleMode:'FILL'}],r,name)}
const board=frame(first,0,0,1362,1050,'天籁之声 · 第二版','#e8edf3');
text(board,'天籁之声 · 第二版',54,34,1200,28,500);text(board,'新视觉提案 · 示例内容 · 交互请打开 index.html',54,82,1200,13,400,'#677b91');
for(let i=0;i<layout.screens.length;i++){
 const s=layout.screens[i],x=54+i*432;text(board,s.title,x,124,390,16,500);
 const p=frame(board,x,164,390,844,s.title,'#ffffff',32);image(p,0,0,390,844,'background-'+s.name,0,'背景材质 · 位图');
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
const second=figma.createPage();second.name='02 · 视觉语言';const b=frame(second,0,0,1362,770,'第二版 · 颜色、字体与控件','#f7f9fc');
text(b,'让音乐、谈话与记录各有重心',54,38,1250,28,500);text(b,'2026-11-11 · 待评审，不作为正式开发定稿',54,85,1250,13,400,'#677b91');
const palette=[['夜蓝','#0b2344'],['动作蓝','#2064ed'],['湖青','#67b8cf'],['阅读白','#f7f9fc'],['墨色','#152232']];
palette.forEach(([name,color],i)=>{rect(b,54+i*253,135,220,80,color,16,name);text(b,name,54+i*253,230,220,16,500);text(b,color.toUpperCase(),54+i*253,260,220,12,400,'#677b91')});
text(b,'中文排版',54,335,390,20,500);text(b,'给周末留半天',54,385,390,29,500);text(b,'思源黑体 · Noto Sans CJK SC',54,444,390,14);text(b,'标题 25–30 / 正文 15 / 辅助 10–13',54,480,390,12,400,'#677b91');
text(b,'按操作选择控件',516,335,390,20,500);
rect(b,516,390,66,66,'#2064ed',33,'圆形主要操作');text(b,'↑',538,400,30,28,500,'#ffffff');
text(b,'接着聊 →',618,404,200,16,500,'#2064ed');text(b,'圆形播放、录音、发送；次操作使用文字。',516,480,400,12,400,'#677b91');
text(b,'内容与动效',970,335,350,20,500);text(b,'播放器：唱片居中\n陪伴页：问题、来源、行动\n记录页：正文、原音、补充\n播放才转动，录音可上滑锁定',970,385,350,15,400,'#58697c',31);
text(b,'制作说明',54,588,1200,20,500);text(b,'文字、图标、按钮及分隔线为原生可编辑图层。摄影、唱片纹理、背景渐变为位图素材。\n静态设计稿不包含真实歌曲、录音、AI 或同步；交互与动效以浏览器原型为准。',54,632,1240,14,400,'#677b91',28);
figma.currentPage=first;figma.viewport.scrollAndZoomIntoView([board]);return{pages:figma.root.children.map(p=>({id:p.id,name:p.name})),nodes:figma.root.findAll().length};
