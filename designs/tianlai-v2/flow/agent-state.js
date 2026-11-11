import {data,id} from './store.js';

const KEY='tianlai-agent-prototype-v3';
const defaults=()=>({version:3,day:0,threads:{},tasks:[],memories:[
  {id:'weekend',text:'这个周末只想去附近的公园，给自己留半天空闲。',source:'weekend',kind:'最近在意',enabled:true,confirmed:true,history:[]},
  {id:'writing',text:'整理文字时，保留原来的说话方式。',source:null,kind:'表达偏好',enabled:false,confirmed:false,history:[]}
],allowed:['weekend','listening','reading'],events:[],drafts:{},followup:'available',remember:true});
let stored;
try{stored=JSON.parse(localStorage.getItem(KEY)||'null')}catch{}
export const agent=stored?.version===3&&stored.threads&&Array.isArray(stored.tasks)?stored:defaults();
export const session={context:'',voice:'idle',voiceText:'',voiceReply:'',voiceSeconds:0,voiceTimer:null,replyTimer:null,wasPlaying:false,scrollBottom:false,pendingFile:null};
export function saveAgent(){try{localStorage.setItem(KEY,JSON.stringify(agent));return true}catch{return false}}
export const allowedEntries=()=>data.entries.filter(e=>agent.allowed.includes(e.id)&&!e.aiExcluded);
export const memoryById=value=>agent.memories.find(m=>m.id===value);
export const taskById=value=>agent.tasks.find(t=>t.id===value);
export function sourceEntry(value){return allowedEntries().find(e=>e.id===value)}
export function addEvent(text){agent.events.unshift({id:id('event'),text,day:agent.day});agent.events=agent.events.slice(0,40)}
export function contextLabel(context){if(context?.startsWith('photo:'))return data.photos.find(p=>p.id===context.slice(6))?.title||'照片交流';return data.entries.find(e=>e.id===context)?.title||'和天籁的对话'}
export function thread(context=''){
  const k=context||'main';
  if(!agent.threads[k]){
    const e=context?sourceEntry(context):sourceEntry('weekend');
    const m=memoryById('weekend');
    const text=context?(e?`这次只围绕「${e.title}」聊。${e.supplements?.at(-1)?.text?'\n\n你后来补充：“'+e.supplements.at(-1).text+'”\n想接着说说这个变化吗？':'\n\n你想从哪一段接着说？'}`:context.startsWith('photo:')?'这次只围绕这张照片交流。你可以讲讲想留下的细节。':'这条记录暂不在允许范围内。可以在资料来源中调整。'):(e&&m?.enabled?`早上好。\n你后来补充：“${e.supplements?.at(-1)?.text||e.body}”\n\n要接着聊聊，还是先一起整理最近的记录？`:'从你现在想到的事说起。\n也可以把一件想做的事交给我。');
    agent.threads[k]={context,label:contextLabel(context),messages:[{id:id('msg'),role:'assistant',text,day:agent.day,source:e?.id,memory:!context&&m?.enabled?'weekend':null,seed:true}]};
    for(const old of data.chats||[])if((old.context||'')===context){agent.threads[k].messages.push({id:old.id,role:'user',text:old.text,day:0},{id:old.id+'-reply',role:'assistant',text:old.reply,day:0})}
    saveAgent();
  }
  return agent.threads[k];
}
export function message(context,role,text,extra={}){const m={id:id('msg'),role,text,day:agent.day,...extra};thread(context).messages.push(m);session.scrollBottom=true;return m}
export function latestTask(){return agent.tasks.at(-1)}
export function startTask(context=''){
  const existing=agent.tasks.find(t=>t.context===context&&!['cancelled','saved'].includes(t.status));
  if(existing)return existing;
  const entries=allowedEntries().filter(e=>!context||e.id===context);
  const t={id:id('task'),title:context?'整理这条记录':'十一月，慢慢留下来',context,status:'waiting',stage:0,style:'original',createdDay:agent.day,sourceIds:entries.map(e=>e.id),notes:'',artifact:null};
  agent.tasks.push(t);addEvent('建立了「'+t.title+'」整理任务');return t;
}
export function buildArtifact(t){
  const entries=t.sourceIds.map(sourceEntry).filter(Boolean);
  if(!entries.length){t.status='blocked';t.reason='没有可用的记录。请选择资料范围后再继续。';return}
  const section=e=>e.title+'\n\n'+e.body+(e.supplements?.length?'\n\n后来补充：\n'+e.supplements.map(s=>s.text).join('\n'):'');
  const body=t.style==='story'?[["与音乐一起留下",entries.filter(e=>e.song)],["日常的想法",entries.filter(e=>!e.song)]].filter(([,list])=>list.length).map(([title,list])=>title+'\n\n'+list.map(section).join('\n\n——\n\n')).join('\n\n\n'):entries.slice().sort((a,b)=>a.date.localeCompare(b.date)).map(section).join('\n\n——\n\n');
  t.artifact={title:t.title,body,sources:entries.map(e=>({id:e.id,title:e.title})),note:t.notes,style:t.style};
  t.status='ready';t.stage=3;addEvent('「'+t.title+'」整理稿已生成，等待查看');
  message(t.context,'assistant','整理稿已经放在这里了。原话和后来补充的内容都保留了，你可以打开修改。',{task:t.id});
}
export function settleTasks(){
  let changed=false;
  for(const t of agent.tasks)if(t.status==='running'&&Date.now()-t.startedAt>=1800){buildArtifact(t);changed=true}
  if(changed)saveAgent();return changed;
}
export function advanceDay(){
  if(agent.day>=1)return false;agent.day=1;settleTasks();
  {
    const m=memoryById('weekend');const t=latestTask();
    const intro=t?.status==='ready'?'昨天的整理稿还在这里。你补充的要求也一起保留了。':t?.status==='running'?'昨天交给我的整理还在继续。':t?.status==='paused'?'昨天暂停的整理仍保持暂停，你可以随时继续。':'我们接着昨天的聊。';
    const shouldFollow=!['stopped','snoozed'].includes(agent.followup);
    const follow=shouldFollow&&m?.enabled?`\n\n我目前记得的是：“${m.text}”\n这件事后来有什么变化？`:agent.followup==='snoozed'?'\n\n周末再聊的约定保留，今天先不追问。':'\n\n今天想从哪件事开始？';
    message('','assistant',intro+follow,{task:t?.id,memory:shouldFollow&&m?.enabled?'weekend':null});
    if(shouldFollow)agent.followup='asked';addEvent('模拟隔天回访；没有发送系统通知');
  }
  saveAgent();return true;
}
