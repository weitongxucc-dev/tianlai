// Run in OpenPencil 0.16 with `openpencil eval --document-id <our-tab> --stdin`.
// Editable static wireframes. All content is illustrative; no private media is used.
const FONT = "PingFang SC";
await figma.loadFontAsync({ family: FONT, style: "Regular" });
await figma.loadFontAsync({ family: FONT, style: "Medium" });
const allowed = ["DOM/CSS", "01 · 四个首页", "02 · 听歌与记录", "03 · 相册与陪伴"];
if (figma.root.children.some(p => !allowed.includes(p.name))) throw new Error("Unexpected document pages; refusing to replace.");
const first = figma.root.children[0];
for (const p of [...figma.root.children].slice(1)) p.remove();
for (const n of [...first.children]) n.remove();
first.name = allowed[1];
const pages = [first, figma.createPage(), figma.createPage()];
pages[1].name = allowed[2]; pages[2].name = allowed[3];
const C = { ink: "#24282D", gray: "#626970", line: "#D3D7DB", fill: "#F2F3F4", paper: "#FFFFFF", muted: "#E4E7EA", active: "#DFE3E7", canvas: "#F6F7F8" };
function rgb(h) { return {r:parseInt(h.slice(1,3),16)/255,g:parseInt(h.slice(3,5),16)/255,b:parseInt(h.slice(5,7),16)/255}; }
function paint(h) { return [{type:"SOLID",color:rgb(h)}]; }
function box(parent,x,y,w,h,fill=C.paper,stroke=C.line,radius=10,name="容器") {
  const n=figma.createRectangle();parent.appendChild(n);n.name=name;n.x=x;n.y=y;n.resize(w,h);n.fills=paint(fill);n.cornerRadius=radius;
  n.strokes=stroke?paint(stroke):[];n.strokeWeight=1;return n;
}
function frame(parent,x,y,w,h,name,fill=C.paper,radius=0) {
  const n=figma.createFrame();parent.appendChild(n);n.name=name;n.x=x;n.y=y;n.resize(w,h);n.fills=paint(fill);n.cornerRadius=radius;n.clipsContent=true;return n;
}
function tx(parent,str,x,y,w=340,size=16,bold=false,color=C.ink,align="LEFT") {
  const n=figma.createText();parent.appendChild(n);n.name=str.slice(0,36);n.fontName={family:FONT,style:bold?"Medium":"Regular"};n.fontSize=size;
  n.lineHeight={unit:"PIXELS",value:Math.round(size*1.5)};n.fills=paint(color);n.characters=str;n.resize(w,Math.max(size*1.5,str.split("\n").length*size*1.5));
  n.textAutoResize="HEIGHT";n.textAlignHorizontal=align;n.x=x;n.y=y;return n;
}
function rule(parent,x,y,w) {return box(parent,x,y,w,1,C.line,null,0,"分隔线");}
const paths={
  music:'<path d="M9 18V5l11-2v13"/><ellipse cx="6" cy="18" rx="3" ry="2.5"/><ellipse cx="17" cy="16" rx="3" ry="2.5"/>',
  note:'<rect x="4" y="3" width="16" height="18" rx="2"/><path d="M8 8h8M8 12h8M8 16h5"/>',
  photo:'<rect x="3" y="3" width="18" height="18" rx="2"/><circle cx="8" cy="8" r="1.5"/><path d="m3 17 6-6 4 4 3-3 5 5"/>',
  chat:'<path d="M5 3h14a2 2 0 0 1 2 2v11a2 2 0 0 1-2 2H9l-6 4V5a2 2 0 0 1 2-2Z"/><path d="M7 8h10M7 12h7"/>',
  search:'<circle cx="10" cy="10" r="6"/><path d="m15 15 6 6"/>',
  user:'<circle cx="12" cy="8" r="4"/><path d="M4 22v-3a8 8 0 0 1 16 0v3"/>',
  plus:'<path d="M12 4v16M4 12h16"/>',
  mic:'<rect x="9" y="2" width="6" height="13" rx="3"/><path d="M5 10v2a7 7 0 0 0 14 0v-2M12 19v3M8 22h8"/>',
  back:'<path d="m15 4-8 8 8 8"/>',
  play:'<path d="m8 4 12 8-12 8Z"/>',
  pause:'<path d="M8 4v16M16 4v16"/>',
  prev:'<path d="M5 5v14M20 5 8 12l12 7Z"/>',
  next:'<path d="M19 5v14M4 5l12 7-12 7Z"/>',
  heart:'<path d="M12 21 3 12C-2 5 7-1 12 6c5-7 14-1 9 6Z"/>',
  more:'<circle cx="4" cy="12" r="1"/><circle cx="12" cy="12" r="1"/><circle cx="20" cy="12" r="1"/>',
  history:'<circle cx="12" cy="12" r="9"/><path d="M12 6v6l4 3"/>',
  list:'<path d="M7 6h15M7 12h15M7 18h15M2 6h1M2 12h1M2 18h1"/>',
  lock:'<rect x="5" y="10" width="14" height="12" rx="2"/><path d="M8 10V6a4 4 0 0 1 8 0v4"/>',
  check:'<path d="m4 12 5 5L20 6"/>',
  arrow:'<path d="M3 12h18m-6-6 6 6-6 6"/>'
};
function icon(parent,name,x,y,size=22,color=C.ink){
  const n=figma.createNodeFromSvg(`<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="${color}" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round">${paths[name]||paths.more}</svg>`);
  parent.appendChild(n);n.name="图标 · "+name;n.fills=[];n.resize(size,size);n.x=x;n.y=y;return n;
}
function btn(p,label,x,y,w=342,kind="secondary",h=50){
  box(p,x,y,w,h,kind==="primary"?C.ink:C.paper,kind==="primary"?C.ink:C.line,10,"按钮 · "+label);
  tx(p,label,x+8,y+(h-24)/2,w-16,16,true,kind==="primary"?C.paper:C.ink,"CENTER");
}
function chip(p,label,x,y,w,selected=false){box(p,x,y,w,34,selected?C.active:C.paper,selected?C.active:C.line,8,label);tx(p,label,x+4,y+6,w-8,14,selected,C.ink,"CENTER");}
function placeholder(p,x,y,w,h,label="照片占位"){box(p,x,y,w,h,C.muted,null,10,label);icon(p,"photo",x+w/2-16,y+h/2-24,32,C.gray);tx(p,label,x+8,y+h/2+14,w-16,13,false,C.gray,"CENTER");}
function voice(p,x,y,w=342,label="原始语音 · 示例"){box(p,x,y,w,54,C.fill,null,10,"语音条");icon(p,"play",x+15,y+16,22);tx(p,label,x+51,y+15,w-70,14);}
function tabs(p,labels,active,y=113){const w=342/labels.length;labels.forEach((s,i)=>{tx(p,s,24+i*w,y,w,15,i===active,i===active?C.ink:C.gray,"CENTER");if(i===active)box(p,24+i*w+18,y+32,w-36,2,C.ink,null,1);});}
function nav(p,active){
  box(p,0,754,390,90,"#FAFAFA",null,0,"底部导航");rule(p,0,754,390);
  ["音乐","记录","小桐相册","陪伴"].forEach((s,i)=>{const x=i*97.5;if(i===active)box(p,x+24,763,49,29,C.active,null,12);icon(p,["music","note","photo","chat"][i],x+38,766,21,i===active?C.ink:C.gray);tx(p,s,x+3,797,91,12,i===active,i===active?C.ink:C.gray,"CENTER");});
  box(p,143,833,104,3,C.gray,null,2,"系统手势条");
}
function mini(p){box(p,16,682,358,60,C.fill,C.line,10,"小播放条");box(p,25,691,42,42,C.muted,null,6);icon(p,"music",35,701,22,C.gray);tx(p,"曲目示例 · 我记得",78,690,226,14,true);tx(p,"点开完整播放器",78,712,222,12,false,C.gray);icon(p,"pause",331,703,20);}
function header(p,title,back=false,action="search"){
  tx(p,"9:41",24,13,70,12,true);tx(p,"5G  ▰",300,13,67,12,false,C.gray,"RIGHT");
  if(back){icon(p,"back",22,65,22);tx(p,title,58,58,257,23,true);}else tx(p,title,24,58,280,26,true);
  if(back)icon(p,action,340,64,22);else{icon(p,action,298,64,22);icon(p,"user",340,64,22);}
}
let screens=[];
function phone(board,col,row,num,label,title,opts={}){
  const x=60+col*444,y=170+row*1020;
  tx(board,`${String(num).padStart(2,"0")}  ${label}`,x,y-42,390,18,true);
  const p=frame(board,x,y,390,844,`screen-${String(num).padStart(2,"0")} · ${label}`,C.paper,24);p.strokes=paint("#B9BFC5");p.strokeWeight=1;
  header(p,title,!!opts.back,opts.action||"search");if(opts.nav!==undefined)nav(p,opts.nav);
  screens.push({number:num,name:label,id:p.id});return p;
}
function board(page,title,sub,w,h){
  const b=frame(page,0,0,w,h,title,C.canvas);tx(b,title,60,35,w-120,34,true);tx(b,sub,60,91,w-120,16,false,C.gray);return b;
}
function note(b,col,row,str){tx(b,str,60+col*444,170+row*1020+862,390,14,false,C.gray);}
function simpleCard(p,y,title,body,h=124){box(p,24,y,342,h,C.paper,C.line,12);tx(p,title,40,y+15,310,16,true);tx(p,body,40,y+46,308,14,false,C.gray);}
const b1=board(pages[0],"天籁之声 · 四个首页","低保真布局评审  /  灰色区域为媒体占位，所有记录与状态均为示例",1842,1125);
{
const p=phone(b1,0,0,1,"音乐首页","音乐",{nav:0});
tx(p,"继续听",24,124,300,18,true);box(p,24,164,342,145,C.fill,null,12);box(p,43,183,104,104,C.muted,null,10);icon(p,"music",78,219,34,C.gray);
tx(p,"我记得",165,194,180,21,true);tx(p,"赵雷 · 曲目示例",165,231,180,14,false,C.gray);btn(p,"继续播放",165,258,174,"secondary",36);
tx(p,"我的音乐",24,338,300,18,true);["收藏","歌单","专辑"].forEach((s,i)=>{box(p,24+i*118,379,106,70,C.paper,C.line,10);tx(p,s,24+i*118,400,106,16,true,C.ink,"CENTER");});
tx(p,"本地与来源",24,477,300,18,true);tx(p,"本地音乐   /   已连接的来源",24,520,335,15,false,C.gray);
btn(p,"导入音乐",24,561,165);btn(p,"获取与下载",201,561,165);tx(p,"＋ 记录",280,638,86,15,true);mini(p);note(b1,0,0,"先听歌，也可以直接记录；曲库为空时突出导入。");
}
{
const p=phone(b1,1,0,2,"记录首页","记录",{nav:1});chip(p,"时间线",24,122,90,true);chip(p,"日历",125,122,72);chip(p,"筛选",208,122,72);tx(p,"草稿",317,128,50,14);
tx(p,"最近的记录",24,181,300,18,true);simpleCard(p,223,"一条生活记录（示例）","正文、原音与后来补充的内容，\n一起留在同一张卡片里。",132);tx(p,"原音  ·  关联歌曲  ·  2 条补充",40,321,307,12,false,C.gray);
simpleCard(p,374,"照片与链接记录（示例）","可以放见闻、思考、照片、视频和链接。",174);placeholder(p,40,452,95,75,"照片");box(p,148,452,201,75,C.fill,null,6);tx(p,"链接预览占位",163,477,175,13,false,C.gray);
btn(p,"＋ 新建记录",24,605,342,"primary");mini(p);note(b1,1,0,"随时新建；打开卡片后，才进入这张卡片的追加区。");
}
{
const p=phone(b1,2,0,3,"小桐相册首页","小桐相册",{nav:2,action:"plus"});tx(p,"按年龄，慢慢回看",24,124,320,16,false,C.gray);
placeholder(p,24,167,165,163,"一岁 · 封面占位");placeholder(p,201,167,165,163,"两岁 · 封面占位");placeholder(p,24,342,165,163,"三岁 · 封面占位");placeholder(p,201,342,165,163,"其他年龄");
chip(p,"重要时刻",24,527,103);chip(p,"成长册",138,527,96);chip(p,"待整理",245,527,120);tx(p,"未确定日期的照片先保留，稍后整理。",24,587,342,14,false,C.gray);tx(p,"＋ 记录",280,638,86,15,true);mini(p);note(b1,2,0,"按已确认生日与拍摄日期分组；不猜未知年龄。");
}
{
const p=phone(b1,3,0,4,"陪伴首页","陪伴",{nav:3,action:"history"});tx(p,"接着上次的话题",24,124,340,20,true);simpleCard(p,169,"还有一段想继续聊的话（示例）","从已有记录继续，记得上次聊到哪里。",136);btn(p,"继续聊",40,259,310,"secondary",34);
tx(p,"正在做的事",24,334,320,18,true);box(p,24,376,342,82,C.fill,null,10);tx(p,"整理选中的照片（任务示例）",39,390,310,15,true);tx(p,"查看进度与结果",39,422,310,13,false,C.gray);
["记忆","任务","来源","声音"].forEach((s,i)=>chip(p,s,24+i*88,484,78));btn(p,"开始交流",24,551,342,"primary");tx(p,"＋ 记录",280,630,86,15,true);mini(p);note(b1,3,0,"了解你、接着聊、完成任务；熟悉的声音从这里进入。");
}
const b2=board(pages[1],"天籁之声 · 听歌到记录","上排：右滑看记录，圆盘左滑看歌词。下排：锁定录音 → 草稿与润色 → 保存并继续补充。",1398,2150);
function playerBase(p,active){tabs(p,["歌曲记录","播放圆盘","歌词"],active,112);}
function transport(p,y){icon(p,"prev",100,y+10,26);box(p,166,y,58,58,C.ink,null,29);icon(p,"pause",183,y+17,24,C.paper);icon(p,"next",263,y+10,26);}
{
const p=phone(b2,0,0,5,"歌曲关联记录","正在播放",{back:true,action:"more"});playerBase(p,0);tx(p,"我记得 · 赵雷",24,178,330,21,true);tx(p,"曲目示例",24,216,330,13,false,C.gray);chip(p,"当前这首",24,263,157,true);chip(p,"全部记录",193,263,173);
simpleCard(p,320,"这首歌关联的记录（示例）","点开之后，可以继续补充原来的故事。",130);tx(p,"查看原音与补充",40,411,300,13,false,C.gray);transport(p,612);btn(p,"按住记录 · 新建一条",24,706,342,"primary");tx(p,"打开历史卡片后，才能向原卡片追加。",24,779,342,13,false,C.gray,"CENTER");note(b2,0,0,"圆盘右滑到这里；当前歌曲与全部记录可以切换。");
}
{
const p=phone(b2,1,0,6,"播放圆盘","正在播放",{back:true,action:"more"});playerBase(p,1);
const e=figma.createEllipse();p.appendChild(e);e.name="唱片圆盘";e.x=63;e.y=188;e.resize(264,264);e.fills=paint(C.muted);e.strokes=paint("#C3C9CF");e.strokeWeight=1;
const e2=figma.createEllipse();p.appendChild(e2);e2.x=153;e2.y=278;e2.resize(84,84);e2.fills=paint(C.paper);e2.strokes=paint(C.line);icon(p,"music",177,302,36,C.gray);
tx(p,"我记得",24,483,342,24,true,C.ink,"CENTER");tx(p,"赵雷 · 曲目示例",24,523,342,14,false,C.gray,"CENTER");box(p,32,578,326,3,C.muted,null,1);box(p,32,578,118,3,C.gray,null,1);tx(p,"播放进度示意",24,591,342,12,false,C.gray,"CENTER");transport(p,625);btn(p,"按住记录",24,711,342,"primary");tx(p,"右滑：记录     左滑：歌词",24,780,342,13,false,C.gray,"CENTER");note(b2,1,0,"圆盘是中心；随手记录不需要退出播放器。");
}
{
const p=phone(b2,2,0,7,"歌词视图","正在播放",{back:true,action:"more"});playerBase(p,2);tx(p,"我记得 · 赵雷",24,179,342,20,true);tx(p,"歌词使用占位内容",24,217,342,13,false,C.gray);
tx(p,"上一段歌词（占位）",34,298,322,18,false,C.gray,"CENTER");tx(p,"上一行歌词（占位）",34,347,322,20,false,C.gray,"CENTER");tx(p,"当前歌词行（占位）",24,407,342,25,true,C.ink,"CENTER");tx(p,"下一行歌词（占位）",34,475,322,20,false,C.gray,"CENTER");tx(p,"后续歌词（占位）",34,524,322,18,false,C.gray,"CENTER");transport(p,625);btn(p,"按住记录",24,711,342,"primary");tx(p,"点行定位  ·  歌词偏移与手动匹配",24,780,342,13,false,C.gray,"CENTER");note(b2,2,0,"圆盘左滑到这里；歌词滚动与页面横滑分开。");
}
{
const p=phone(b2,0,1,8,"锁定长录音","正在录音",{back:true,action:"lock"});box(p,24,127,342,84,C.fill,null,10);tx(p,"保存目标：新建记录",40,140,310,16,true);tx(p,"关联开始录音时的歌曲",40,173,310,14,false,C.gray);
tx(p,"已锁定，可以松手继续说",24,251,342,18,true,C.ink,"CENTER");tx(p,"03:26",24,303,342,53,true,C.ink,"CENTER");tx(p,"录音时长示例",24,382,342,13,false,C.gray,"CENTER");
[12,20,35,18,44,28,53,39,23,48,32,17,40,25,52,36,20,29,42,17,33,22,37,14].forEach((h,i)=>box(p,42+i*13,472-h/2,5,h,C.gray,null,2));
btn(p,"暂停",101,554,188);btn(p,"结束并查看草稿",24,650,342,"primary");tx(p,"取消并丢弃",24,732,342,15,false,C.gray,"CENTER");tx(p,"上滑只锁定，丢弃需要明确确认。",24,783,342,13,false,C.gray,"CENTER");note(b2,0,1,"新建、追加和对话共用录音方式，但保存目标始终可见。");
}
{
const p=phone(b2,1,1,9,"草稿与润色对照","记录草稿",{back:true,action:"more"});tx(p,"原音已存本机 · 尚未保存为正式记录",24,125,342,14,false,C.gray);voice(p,24,168,342,"原始语音 · 示例时长");tabs(p,["转写原文","润色预览"],1,245);
tx(p,"转写原文",24,307,342,15,true);box(p,24,341,342,100,C.fill,null,10);tx(p,"这里呈现刚才讲述的原话。\n可以纠正识别错误，原始结果保留。",40,357,310,15);
tx(p,"润色建议",24,468,342,15,true);box(p,24,502,342,126,C.paper,C.line,10);tx(p,"整理段落与语句，保持本人的表达。\n不补写没有讲过的经历或想法。",40,519,310,15);tx(p,"仅为对照排版示例",40,589,310,12,false,C.gray);
btn(p,"保存原文",24,696,134,"secondary",54);btn(p,"采用润色并保存",170,696,196,"primary",54);tx(p,"两种保存都会保留原音与转写原文。",24,782,342,13,false,C.gray,"CENTER");note(b2,1,1,"可以先保存原音，稍后转写；润色由本人确认。");
}
{
const p=phone(b2,2,1,10,"记录详情与追加","记录详情",{back:true,action:"more"});tx(p,"示例记录",24,127,342,24,true);tx(p,"记录时间  /  发生时间（可补记）",24,169,342,13,false,C.gray);tx(p,"这里是最初保存的生活记录。\n正文可以很短，也可以是一段长讲述。",24,215,342,17);voice(p,24,294);chip(p,"关联曲目",24,366,111);chip(p,"和助手聊聊",148,366,150);
rule(p,24,426,342);tx(p,"后来补充",24,452,342,18,true);box(p,24,495,342,108,C.fill,null,10);tx(p,"追加时间 · 与原记录分别保留",40,509,310,13,false,C.gray);tx(p,"补充说明、照片或新的讲述。",40,545,310,15);
box(p,16,653,358,145,"#FAFAFA",C.line,12);tx(p,"补充这条记录",32,670,310,16,true);tx(p,"文字  /  照片  /  视频  /  链接",32,707,310,13,false,C.gray);btn(p,"按住说话 · 追加内容",32,740,326,"secondary",42);note(b2,2,1,"追加留在原卡片，各有日期；另记一条用独立入口。");
}
const b3=board(pages[2],"天籁之声 · 相册与陪伴","真实原件、后补说明与 AI 生成内容分清来源；这一组展示关键详情与操作位置。",1398,2150);
{
const p=phone(b3,0,0,11,"照片详情与留声","照片详情",{back:true,action:"more"});placeholder(p,24,124,342,321,"小桐照片占位");tx(p,"拍摄日期 · 年龄（由确认信息计算）",24,467,342,13,false,C.gray);tx(p,"照片下留下的话",24,510,342,18,true);tx(p,"这里是后来补充的说明（示例）。",24,548,342,15);voice(p,24,589,342,"照片原音 · 示例");
chip(p,"制作分享图",24,664,152);chip(p,"聊聊这张照片",188,664,178);btn(p,"按住说话 · 给照片留声",24,725,342,"primary");note(b3,0,0,"拍摄日期与说明日期分开；照片补充不自动复制为日记。");
}
{
const p=phone(b3,1,0,12,"照片与金句分享","制作分享图",{back:true,action:"more"});box(p,47,126,296,395,C.paper,C.line,0,"分享图预览");placeholder(p,47,126,296,284,"照片占位");tx(p,"在这里放入选定的一句话",63,441,264,17,true,C.ink,"CENTER");tx(p,"可选署名与日期",63,479,264,12,false,C.gray,"CENTER");
tx(p,"模板",24,552,342,15,true);chip(p,"留白题字",24,590,108,true);chip(p,"全幅照片",142,590,108);chip(p,"分栏故事",260,590,106);tx(p,"字体：黑体 / 宋体    ·    比例：3:4",24,656,342,14,false,C.gray);btn(p,"保存图片",24,724,164,"primary");btn(p,"分享",200,724,166);note(b3,1,0,"仅小桐相册提供模板；导出成图不改写原照片。");
}
{
const p=phone(b3,2,0,13,"围绕记录继续交流","记录助手",{back:true,action:"more"});tx(p,"AI 助手 · 合成语音",58,93,270,12,false,C.gray);box(p,24,132,342,62,C.fill,null,9);tx(p,"当前上下文：选中的记录（示例）",38,150,314,14,true);
box(p,94,232,272,86,C.active,null,12);tx(p,"这段话，我还想再补充一点。",109,250,240,16);box(p,24,355,305,133,C.paper,C.line,12);tx(p,"你希望先从哪一部分继续说？",39,373,272,16);tx(p,"引用：当前记录",39,421,272,12,false,C.gray);icon(p,"play",40,454,18,C.gray);tx(p,"播放合成语音",68,452,230,12,false,C.gray);
btn(p,"选择内容，保存到记录",24,533,342);tx(p,"对话与正式日记分开保留。",24,610,342,13,false,C.gray);box(p,16,705,358,71,C.fill,C.line,12);tx(p,"输入消息或按住说话",32,729,275,15,false,C.gray);icon(p,"mic",331,727,23);note(b3,2,0,"回复属于 AI 助手；保存选段时再确认新建或追加目标。");
}
{
const p=phone(b3,0,1,14,"可查看和修正的记忆","关于我的记忆",{back:true,action:"search"});tx(p,"每条理解都能查看来源并修正。",24,126,342,15,false,C.gray);
simpleCard(p,179,"兴趣偏好（示例）","来自一条本人记录\n更新时间与来源可以查看",167);tx(p,"编辑",40,301,90,14,true);tx(p,"停止使用",245,301,106,14,true);
simpleCard(p,370,"正在关注的话题（示例）","明确表达与模型推测分开。\n不把旧判断一直当作当前事实。",174);tx(p,"查看来源",40,500,120,14,true);tx(p,"已停用",259,500,91,14,false,C.gray);
box(p,24,599,342,93,C.fill,null,10);tx(p,"停止使用记忆，不删除原始日记。\n私人资料的范围由本人管理。",40,616,310,14,false,C.gray);note(b3,0,1,"能知道为什么记住、从哪来；不再使用的内容可撤出。");
}
{
const p=phone(b3,1,1,15,"任务执行与恢复","任务详情",{back:true,action:"more"});tx(p,"整理选中的照片",24,129,342,23,true);tx(p,"任务与进度示例",24,171,342,13,false,C.gray);chip(p,"等待本人查看",24,212,161,true);
const steps=[["选择的资料","确认本次使用的照片范围"],["生成整理草稿","结果回到同一个任务"],["查看并决定保存","不会未经确认改写正式资料"]];
steps.forEach(([a,b],i)=>{const y=286+i*100;box(p,28,y+6,24,24,i<2?C.active:C.paper,C.line,12);tx(p,String(i+1),28,y+7,24,12,true,C.ink,"CENTER");tx(p,a,68,y,290,17,true);tx(p,b,68,y+34,290,14,false,C.gray);});
btn(p,"查看整理结果",24,631,342,"primary");btn(p,"暂停或取消任务",24,699,342);tx(p,"中断后恢复原任务，不重复已完成动作。",24,785,342,13,false,C.gray,"CENTER");note(b3,1,1,"进度、等待和结果可回看；能离开会话再回来。");
}
{
const p=phone(b3,2,1,16,"留给小桐的内容预览","留给小桐",{back:true,action:"more"});tx(p,"准备预览 · 尚未分享",24,127,342,15,true);tx(p,"选择要收入这个集合的内容。",24,161,342,13,false,C.gray);
[["正文与原音",true],["选中的照片",true],["公开给她的补充",true],["私人补充",false]].forEach(([s,on],i)=>{const y=218+i*62;box(p,24,y,24,24,on?C.ink:C.paper,C.line,4);if(on)icon(p,"check",27,y+3,18,C.paper);tx(p,s,65,y-1,294,16,on);});
box(p,24,501,342,104,C.fill,null,10);tx(p,"后来的新补充，不自动加入这个版本。\n可以先预览，再决定保存或调整。",40,518,310,14,false,C.gray);btn(p,"预览她能看到的内容",24,639,342);btn(p,"保存为准备好的集合",24,707,342,"primary");note(b3,2,1,"准备好不等于已送达；可见范围仍待本人确认。");
}
figma.currentPage=pages[0];
if(figma.viewport && figma.viewport.scrollAndZoomIntoView) figma.viewport.scrollAndZoomIntoView([b1]);
return {boards:[b1,b2,b3].map((b,i)=>({id:b.id,name:pages[i].name,width:b.width,height:b.height})),screens};
