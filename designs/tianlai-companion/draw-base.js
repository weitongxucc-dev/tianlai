// OpenPencil 0.16 Figma API. Input screens are the layout captured from index.html.
await figma.loadFontAsync({family:'PingFang SC',style:'Regular'});
await figma.loadFontAsync({family:'PingFang SC',style:'Medium'});
if(figma.root.children.some(p=>!['Page 1','01 · 陪伴高保真','02 · 颜色与交互语言'].includes(p.name)))throw Error('Unexpected document; refusing to redraw');
const first=figma.root.children[0];for(const p of [...figma.root.children].slice(1))p.remove();for(const n of [...first.children])n.remove();first.name='01 · 陪伴高保真';
const rgb=(h)=>({r:parseInt(h.slice(1,3),16)/255,g:parseInt(h.slice(3,5),16)/255,b:parseInt(h.slice(5,7),16)/255,a:1});
const solid=(c)=>[{type:'SOLID',color:{r:c.r,g:c.g,b:c.b},opacity:c.a??1}];
const grad=(cs)=>[{type:'GRADIENT_LINEAR',gradientTransform:{m00:.8,m01:.6,m02:-.2,m10:-.6,m11:.8,m12:.4},gradientStops:cs.map((c,i)=>({position:i/(cs.length-1),color:{r:c.r,g:c.g,b:c.b,a:c.a??1}}))}];
function rect(p,x,y,w,h,c,r=0,name='面板'){const n=figma.createRectangle();p.appendChild(n);n.name=name;n.x=x;n.y=y;n.resize(w,h);n.cornerRadius=Math.min(r,w/2,h/2);n.fills=typeof c==='string'?solid(rgb(c)):c;n.strokes=[];return n}
function frame(p,x,y,w,h,name,c='#eeecef',r=0){const n=figma.createFrame();p.appendChild(n);n.name=name;n.x=x;n.y=y;n.resize(w,h);n.fills=solid(rgb(c));n.cornerRadius=r;n.clipsContent=true;return n}
function text(p,str,x,y,w,size=16,weight=400,c='#302d3b',lh=size*1.5){const n=figma.createText();p.appendChild(n);n.name=str.slice(0,28);n.fontName={family:'PingFang SC',style:weight>=500?'Medium':'Regular'};n.fontSize=size;n.characters=str;n.lineHeight={unit:'PIXELS',value:lh};n.fills=typeof c==='string'?solid(rgb(c)):solid(c);n.resize(w,Math.max(lh,30));n.textAutoResize='HEIGHT';n.x=x;n.y=y;return n}
const board=frame(first,0,0,1362,1060,'天籁之声 · 陪伴高保真');
text(board,'天籁之声 · 陪伴',54,37,850,29,500);text(board,'高保真设计评审 · 示例内容 · 动效与交互见同目录 index.html',54,83,1140,13,400,'#716777');
const frames=[];
for(let i=0;i<screens.length;i++){
 const x=54+i*420;text(board,screens[i].title,x,125,380,17,500);const p=frame(board,x,165,390,844,`${i+1} · ${screens[i].title}`,'#faf7fa',32);frames.push(p);
 for(const item of screens[i].items){let n; if(item.type==='box'){
  if(item.name.startsWith('screen')){
   rect(p,0,0,390,844,grad([rgb('#f3edf3'),rgb('#f8f7fc'),rgb('#f9f3ef')]),0,'柔和底色');
   const a=rect(p,190,-160,350,560,solid({...rgb('#dcd5ef'),a:.65}),175,'雾紫光层');a.effects=[{type:'LAYER_BLUR',radius:90,visible:true}];
   const b=rect(p,-180,180,390,450,solid({...rgb('#f3d7c8'),a:.65}),195,'浅桃光层');b.effects=[{type:'LAYER_BLUR',radius:90,visible:true}];continue;
  }
  const fills=item.colors.length>=2?grad(item.colors):item.bg&&item.bg.a>0?solid(item.bg):[];
  n=rect(p,item.x,item.y,item.w,item.h,fills,item.radius,item.name);
  if(item.borderWidth>0&&item.border?.a>0){if(item.topOnly){rect(p,item.x,item.y,item.w,item.borderWidth,solid(item.border),0,'细分隔');}else{n.strokes=solid(item.border);n.strokeWeight=item.borderWidth;}}
  if(item.shadow&&item.shadow!=='none'&&!item.shadow.startsWith('inset'))n.effects=[{type:'DROP_SHADOW',color:{r:.35,g:.25,b:.40,a:.075},offset:{x:0,y:8},radius:18,spread:-7,visible:true,blendMode:'NORMAL'}];
 }else if(item.type==='svg'){
  n=figma.createNodeFromSvg(item.svg);p.appendChild(n);n.name=item.name;n.fills=[];n.resize(item.w,item.h);n.x=item.x;n.y=item.y;
 }else if(item.type==='text'){
  n=text(p,item.text,item.x,item.y,Math.max(item.w+1,3),item.size,item.weight,item.color,item.lineHeight);if(item.name!=='可编辑记录正文')n.textAutoResize='WIDTH_AND_HEIGHT';
 } if(n)n.opacity=item.opacity;
 }
 // Keep action labels inside their colored surface for editing and contrast inspection.
 for(const base of [...p.children].filter(n=>n.type==='RECTANGLE'&&['speak','primary'].includes(n.name))){
  const x=base.x,y=base.y,w=base.width,h=base.height,fill=base.fills,r=base.cornerRadius;
  const members=[...p.children].filter(n=>n.id!==base.id&&['TEXT','FRAME','GROUP'].includes(n.type)&&n.x>=x-1&&n.y>=y-3&&n.x+n.width<=x+w+1&&n.y+n.height<=y+h+3);
  const action=frame(p,x,y,w,h,'主操作 · '+(members.find(n=>n.type==='TEXT')?.characters||'按钮'),'#98505f',r);action.fills=fill;
  for(const n of members){const nx=n.x,ny=n.y;action.appendChild(n);n.x=nx-x;n.y=ny-y;}base.remove();
 }
 rect(p,139,832,113,4,solid({...rgb('#6f6574'),a:.5}),2,'手势返回提示');
}
const p2=figma.createPage();p2.name='02 · 颜色与交互语言';const b=frame(p2,0,0,1362,920,'颜色、字体、控件与声音状态');
text(b,'从颜色到声音，一致的交流感',54,38,1190,29,500);text(b,'原型设计参数 · 2026-11-11 · 当前为设计建议，产品规则仍以 PRD 为准',54,85,1190,13,400,'#716777');
const colors=[['珍珠白','#faf7f5'],['雾紫','#e5dff0'],['浅桃','#f3dcd0'],['莓红','#98505f'],['深墨','#302d3b']];
colors.forEach(([label,c],i)=>{rect(b,54+i*252,137,225,86,c,16,label);text(b,label,54+i*252,239,225,15,500);text(b,c.toUpperCase(),54+i*252,266,225,12,400,'#716777')});
text(b,'中文排版',54,333,380,20,500);text(b,'慢慢说，我在听。',54,383,430,30,500);text(b,'层级清楚，让内容有呼吸。',54,440,430,17);text(b,'PingFang SC · 正文 16–17 · 标题 23–30',54,485,430,12,400,'#716777');
text(b,'按钮与标签',524,333,380,20,500);rect(b,524,387,294,54,grad([rgb('#a45c69'),rgb('#8d4b5d')]),16,'主操作');text(b,'说一会儿',624,401,160,16,500,'#ffffff');rect(b,524,463,140,40,'#fffdfb',12,'次操作');text(b,'继续说',567,471,120,14,400,'#725b79');rect(b,684,467,134,32,'#eadfe9',9,'标签');text(b,'听歌时的想法',700,473,110,12,400,'#705b7b');
text(b,'材质与反馈',898,333,380,20,500);text(b,'阅读区保持实色与对比\n浮动导航适度透明\n按下缩小至 97.5% · 150 ms\n底部操作层出现 · 380 ms\n系统减少动态时停止装饰动画',898,386,380,15,400,'#716777',30);
text(b,'声音交互的四种状态',54,573,1190,20,500);
const labels=[['正在听','声纹起伏；允许暂停和结束'],['已暂停','声纹静止；原有内容保留'],['正在整理','仅在用户说完后开始回应'],['正在回应','可打断、重听或切换文字']];
labels.forEach(([label,desc],i)=>{const x=54+i*318;rect(b,x,627,294,203,'#fffaf8',16,label);for(let k=0;k<17;k++){let h=i===1?5:10+(k*11%31);rect(b,x+70+k*9,667-h/2,3,h,i===2?'#8c779b':'#a37391',1.5,'声纹')}text(b,label,x+20,708,254,18,500);text(b,desc,x+20,750,254,12,400,'#716777');});
text(b,'声音：提示音默认关闭；开始 / 保存使用短促柔和双音。语音只在可用的本机中文音色下试听，不模拟亲人真实回复。',54,862,1254,12,400,'#716777');
figma.currentPage=first;figma.viewport.scrollAndZoomIntoView([board]);return{pages:figma.root.children.map(p=>({id:p.id,name:p.name})),screens:frames.map(p=>({id:p.id,name:p.name})),nodeCount:figma.root.findAll().length};
