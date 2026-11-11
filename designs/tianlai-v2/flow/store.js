const KEY = 'tianlai-flow-demo-v1';
export const songs = [
 {id:'remember', title:'我记得', artist:'赵雷', album:'署前街少年', duration:329, cover:'assets/lake.jpg'},
 {id:'blue', title:'蓝莲花', artist:'许巍', album:'时光·漫步', duration:270, cover:'assets/lake.jpg'},
 {id:'chengdu', title:'成都', artist:'赵雷', album:'无法长大', duration:328, cover:'assets/lake.jpg'},
 {id:'ideal', title:'理想', artist:'赵雷', album:'吉姆餐厅', duration:211, cover:'assets/lake.jpg'},
 {id:'road', title:'曾经的你', artist:'许巍', album:'每一刻都是崭新的', duration:261, cover:'assets/lake.jpg'}
];
export const original = '最近总在想，等忙完了再出去。但“忙完”好像一直没有到来。这个周末，想给自己留半天。带着相机，找一条没走过的路。';
export const initial = {
 entries:[{id:'weekend',title:'给周末留半天',body:'最近总在想，等忙完了再出去。\n但“忙完”好像一直没有到来。\n\n这个周末，想给自己留半天。带着相机，找一条没走过的路。',original,date:'2026-11-10T21:36:00',song:'remember',photo:'assets/lake.jpg',audioDemo:true,supplements:[{id:'s1',text:'想了想，不用去太远。附近的公园也很好。',date:'2026-11-11T08:42:00',kind:'text'}],revisions:[]},
 {id:'listening',title:'把听到的，也留下来',body:'有时候，一首歌会把已经忘记的念头带回来。想试着把这些瞬间记下来，不着急整理。',original:null,date:'2026-11-09T19:20:00',song:'blue',supplements:[],revisions:[]},
 {id:'reading',title:'读到的一句话',body:'“把目光放近一点。”\n今天先把手边的事情做好。',original:null,date:'2026-11-07T12:10:00',song:null,supplements:[],revisions:[]}],
 photos:[{id:'p1',src:'assets/lake.jpg',title:'把这一刻留下',age:6,date:'示例照片',demo:true,supplements:[{id:'ps1',text:'照片之外，也留一点当时的声音。',date:'2026-11-10T18:00:00',kind:'text'}]},
 {id:'p2',src:'assets/lake.jpg',title:'又一个春天',age:5,date:'示例照片',demo:true,supplements:[]},
 {id:'p3',src:'assets/lake.jpg',title:'慢慢长大',age:4,date:'示例照片',demo:true,supplements:[]}],
 birthday:'',favorites:['remember'],playlists:[{id:'roadlist',title:'路上听',songs:['remember','blue','chengdu']},{id:'quiet',title:'安静的时候',songs:['ideal','road']}],
 memory:[{id:'taste',title:'喜欢听赵雷、李志和许巍',body:'音乐偏好',source:'本人提供的偏好',status:'confirmed',enabled:true},{id:'weekend-memory',title:'想给周末留一点空闲',body:'当前关注',source:'给周末留半天',entry:'weekend',status:'pending',enabled:false}],
 tasks:[{id:'weekly',title:'整理这一周的记录',subtitle:'等你确认保存',status:'review'},{id:'followup',title:'周末，聊聊出门走走',subtitle:'周六 10:00 · 提醒演示',status:'paused'}],
 proactive:false,topic:'open',draft:null,chats:[],queue:songs.map(s=>s.id),polishStyle:'保持口吻'
};
let saved;
try { saved=JSON.parse(localStorage.getItem(KEY)||'null'); } catch { saved=null; }
export const data = saved && Array.isArray(saved.entries) && Array.isArray(saved.photos) && Array.isArray(saved.playlists) ? saved : structuredClone(initial);
export const runtime = {imports:[],photoURLs:new Set(),selected:'remember',playing:false,progress:84,mode:'顺序播放',audio:null,playerPane:'disc',filter:'all',query:'',lyrics:{},recording:null};
export function save(){try{localStorage.setItem(KEY,JSON.stringify({...data,queue:data.queue.filter(sid=>songs.some(s=>s.id===sid)),photos:data.photos.filter(p=>!p.temporary)},(key,value)=>key==='src'&&typeof value==='string'&&value.startsWith('blob:')?null:value));return true}catch{return false}}
export function id(prefix='item'){return prefix+'-'+Date.now().toString(36)+'-'+Math.random().toString(36).slice(2,6)}
export function songById(value){return [...songs,...runtime.imports].find(s=>s.id===value)||songs[0]}
export function entryById(value){return data.entries.find(e=>e.id===value)}
export function photoById(value){return data.photos.find(p=>p.id===value)}
export function ageAt(date,birth=data.birthday){if(!birth||!date)return null;const d=new Date(date+'T12:00:00'),b=new Date(birth+'T12:00:00');if(Number.isNaN(+d)||d<b)return null;return d.getFullYear()-b.getFullYear()-(d.getMonth()<b.getMonth()||(d.getMonth()===b.getMonth()&&d.getDate()<b.getDate())?1:0)}
