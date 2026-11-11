import {data,runtime,id} from './store.js';
import {esc,icon,row} from './ui.js';
import {agent,session,saveAgent,thread,message,sourceEntry,allowedEntries,memoryById,taskById,startTask,addEvent,advanceDay,settleTasks} from './agent-state.js';

const timers=new Map();
const button=(name,label,attrs='')=>`<button class="a-button a-primary" data-action="a-${name}" ${attrs}>${esc(label)}</button>`;
function commit(api){if(saveAgent())return true;api.notify('演示内容未能保存，请先复制重要文字。');return false}
function returnToChat(api,context=session.context){api.navigate(context?'chat':'agent',context||'')}
function appendReply(context,text,extra={}){return message(context,'assistant',text,extra)}
export function sendAgentMessage(text,context='',api,{navigate=true}={}){
 text=text.trim();if(!text)return;
 context=context||'';session.context=context;message(context,'user',text);
 agent.drafts[context||'main']='';
 let reply;
 if(/整理|月度|故事|回顾/.test(text)){
   const t=startTask(context);reply=appendReply(context,t.sourceIds.length?`可以。先从这 ${t.sourceIds.length} 条允许使用的记录开始。\n\n你想保留原话，还是按主题整理？这次先不加入日期尚未核对的照片。`:'目前没有允许使用的记录。先选一下资料范围，我再接着整理。',{task:t.id});
 }else if(/周末|公园|散步|出去/.test(text)){
   const m=memoryById('weekend');const e=sourceEntry('weekend');
   reply=appendReply(context,m?.enabled&&(!context||context==='weekend')?`我按你确认的理解接着聊：“${m.text}”\n\n你最想给这半天留下什么？可以只是安静地走一走。`:e&&(!context||context==='weekend')?'这次先从你当前说的开始。想去哪里、待多久，都可以慢慢定。':'我会从你这次说的话开始，不再调用已经停用的理解。',{memory:m?.enabled&&(!context||context==='weekend')?'weekend':null});
 }else if(/以后别问|不再问/.test(text)){
   agent.followup='stopped';reply=appendReply(context,'好，这个话题不再主动问起。你想聊的时候，仍可以继续。');addEvent('停止了周末话题的主动跟进');
 }else if(/周末再问|晚点|现在不聊/.test(text)){
   agent.followup='snoozed';reply=appendReply(context,'好，先把这个话题放下。演示里已标记为周末再聊。');
 }else if(/记住|记忆|纠正/.test(text)){
   const value=text.replace(/^(请)?(帮我)?记住[：:，,\s]*/,'');
   if(agent.remember){const m={id:id('memory'),text:value,source:null,kind:'你明确告诉我的',enabled:false,confirmed:false,history:[]};agent.memories.push(m);reply=appendReply(context,'已经留下一条待确认的理解。打开“了解你”可以修改、确认或停止使用。')}
   else reply=appendReply(context,'你已关闭从交流建立记忆。这段话只留在对话中，不会生成新记忆。');
 }else reply=appendReply(context,'这段话已留在当前对话。\n\n这份原型可以体验“整理记录”“接着聊周末”和“记住一件事”。自由理解与回复会在接入模型后提供。');
 commit(api);if(navigate)returnToChat(api,context);return reply;
}
export function handleAgentSubmit(form,api){if(form.dataset.form!=='agent')return false;const text=form.querySelector('textarea').value;sendAgentMessage(text,form.dataset.context,api);return true}
export function handleAgentInput(el,api){
 if(el.dataset.agentInput==='message'){
  agent.drafts[el.dataset.context||'main']=el.value;commit(api);
  const form=el.closest('form'),has=!!el.value.trim();form.querySelector('[type=submit]').hidden=!has;form.querySelector('[data-action=a-voice]').hidden=has;
  el.style.height='auto';el.style.height=Math.min(el.scrollHeight,110)+'px';return true;
 }
 if(el.dataset.agentSource){
  const sid=el.dataset.agentSource;agent.allowed=agent.allowed.filter(x=>x!==sid);if(el.checked)agent.allowed.push(sid);
  for(const m of agent.memories)if(m.source===sid&&!el.checked)m.enabled=false;
  addEvent(el.checked?'允许一条记录用于后续演示':'停止使用一条记录；原日记保留');commit(api);return true;
 }
 if(el.dataset.agentTaskNote){const t=taskById(el.dataset.agentTaskNote);t.notes=el.value;if(t.artifact)t.artifact.note=el.value;commit(api);return true}
 if(el.dataset.artifactTitle||el.dataset.artifactBody){const t=taskById(el.dataset.artifactTitle||el.dataset.artifactBody);t.artifact[el.dataset.artifactTitle?'title':'body']=el.value;const ok=commit(api);const hint=document.querySelector('.a-saved-caption');if(hint)hint.textContent=ok?'改动已保存在本机演示中':'未保存，请复制正文';return true}
 return false;
}
function stopVoice(){clearInterval(session.voiceTimer);clearTimeout(session.replyTimer);session.voiceTimer=null;session.replyTimer=null}
function exitVoice(api){stopVoice();session.voice='idle';if(session.wasPlaying){runtime.playing=true;runtime.audio?.play().catch(()=>runtime.playing=false)}session.wasPlaying=false;returnToChat(api)}
function openSource(sid,api){
 const e=sourceEntry(sid);if(!e){api.sheet('资料范围',`<p>这条记录目前不在允许范围内，原记录仍然保留。</p>${row('a-route','调整资料范围','选择本次允许使用的记录','right','data-page="sources"')}`);return}
 api.sheet('这段话的来处',`<div class="a-source-sheet"><h4>${esc(e.title)}</h4><p>${esc(e.body)}</p>${e.supplements?.length?'<h4>后来补充</h4>'+e.supplements.map(s=>'<p>'+esc(s.text)+'</p>').join(''):''}${row('entry','打开原始记录','查看完整内容与补充','arrow-up-right','data-id="'+e.id+'"')}</div>`);
}
export function handleAgentAction(action,b,api){
 const aliases={'chat-history':'history','agent-manage':'settings','chat-options':'settings','memories':'memories','tasks':'tasks','sources':'sources','chat-attachment':'attach','voice-settings':'voice-settings'};
 if(action==='chat'){api.navigate('chat',b?.dataset.context||'');return true}
 if(aliases[action])action='a-'+aliases[action];
 if(!action.startsWith('a-'))return false;
 const name=action.slice(2),value=b?.dataset.id,t=taskById(value),m=memoryById(value),context=b?.dataset.context??session.context;
 switch(name){
 case'route':api.navigate(b.dataset.page);break;
 case'return':api.back();break;
 case'memories':case'tasks':case'sources':api.navigate(name);break;
 case'suggest':sendAgentMessage(b.dataset.text,session.context,api);break;
 case'start-task':sendAgentMessage('整理这个月的记录','',api);break;
 case'task':api.navigate('agent-task',value);break;
 case'artifact':api.navigate('agent-artifact',value);break;
 case'memory':api.navigate('agent-memory',value);break;
 case'source':openSource(value,api);break;
 case'task-style':if(t&&t.status==='waiting'){t.style=b.dataset.style;commit(api);api.render()}break;
 case'run-task':if(t&&['waiting','paused','blocked'].includes(t.status)){
   t.sourceIds=allowedEntries().filter(e=>!t.context||e.id===t.context).map(e=>e.id);
   if(!t.sourceIds.length){t.status='blocked';t.reason='没有允许使用的记录。请选择资料范围后再继续。';commit(api);api.render();break}
   t.status='running';t.stage=1;t.startedAt=Date.now();addEvent('开始演示整理「'+t.title+'」');commit(api);api.render();
 }break;
 case'pause-task':if(t?.status==='running'){t.status='paused';addEvent('暂停「'+t.title+'」');commit(api);api.render()}break;
 case'task-context':if(t)returnToChat(api,t.context);break;
 case'task-sources':if(t)api.sheet('本次使用的记录',t.sourceIds.map(sid=>{const e=sourceEntry(sid);return e?row('a-source',e.title,'查看原文和补充','right','data-id="'+sid+'"'):''}).join('')||'<p>当前没有可用资料。</p>');break;
 case'task-options':if(t)api.sheet('这件事',`${['running'].includes(t.status)?row('a-pause-close','暂停任务','保留已有进度','pause','data-id="'+t.id+'"'):''}${!['cancelled','saved'].includes(t.status)?row('a-cancel-task','取消后续步骤','原始记录与已有稿件保留','close','data-id="'+t.id+'"'):''}${row('a-task-context','回到原对话','继续补充要求','companion','data-id="'+t.id+'"')}`);break;
 case'pause-close':if(t){t.status='paused';commit(api);api.closeSheet();api.render()}break;
 case'cancel-task':if(t){t.status='cancelled';addEvent('取消「'+t.title+'」后续步骤');commit(api);api.closeSheet();api.render()}break;
 case'download':if(t?.artifact){
  const a=t.artifact,body='# '+a.title+'\n\n> 天籁之声 · 本机交互原型整理稿，非真实 AI 生成。原始记录独立保留。\n\n'+a.body+'\n\n## 来源\n\n'+a.sources.map(s=>'- '+s.title+'（'+s.id+'）').join('\n')+(a.note?'\n\n## 补充要求\n\n'+a.note:'');
  const url=URL.createObjectURL(new Blob([body],{type:'text/markdown;charset=utf-8'}));const link=document.createElement('a');link.href=url;link.download=(a.title.replace(/[\\/:*?"<>|]/g,'-')||'整理稿')+'.md';link.click();setTimeout(()=>URL.revokeObjectURL(url),1000);t.status='saved';addEvent('导出「'+a.title+'」Markdown 文件');commit(api);api.notify('整理稿已生成下载文件');
 }break;
 case'memory-save':if(m){const input=document.querySelector('#a-memory-edit').value.trim();if(!input){api.notify('请写下这条理解。');break}if(input!==m.text)m.history.push({text:m.text,day:agent.day});m.text=input;m.enabled=true;m.confirmed=true;addEvent('你纠正了一条理解');appendReply('','我更新了这份理解：“'+m.text+'”\n之后会按这次纠正接着聊，原始日记保持原样。',{memory:m.id});commit(api);api.navigate('memories');api.notify('已保存纠正，可以回到对话查看变化')}break;
 case'memory-toggle':if(m){if(!m.enabled&&m.source&&!sourceEntry(m.source)){api.notify('请先在资料来源中允许使用原记录。');break}m.enabled=!m.enabled;m.confirmed=true;addEvent(m.enabled?'恢复一条理解':'停止使用一条理解，原记录保留');commit(api);api.render()}break;
 case'memory-delete':if(m)api.sheet('删除这条理解',`<p>后续不再使用这条理解，原始日记与历史对话仍然保留。</p>${button('memory-delete-confirm','删除理解','data-id="'+m.id+'"')}`);break;
 case'memory-delete-confirm':agent.memories=agent.memories.filter(x=>x.id!==value);commit(api);api.navigate('memories');break;
 case'new-memory':api.sheet('告诉我一件事',`<textarea id="a-new-memory" aria-label="希望记住的内容" placeholder="你希望我记住什么…"></textarea>${button('new-memory-save','保存这条理解')}`);break;
 case'new-memory-save':{const text=document.querySelector('#a-new-memory').value.trim();if(!text){api.notify('先写一点内容。');break}agent.memories.push({id:id('memory'),text,source:null,kind:'你明确告诉我的',enabled:true,confirmed:true,history:[]});commit(api);api.closeSheet();api.render();break}
 case'next-day':if(advanceDay()){returnToChat(api,'');api.notify('已进入隔天体验，已有对话和任务仍然保留')}break;
 case'followup':api.sheet('关于这个话题',`${row('a-snooze','周末再聊','暂时放下，手动交流照常','history')}${row('a-stop-followup','以后不主动问','保留已有交流，不再主动提起','stop')}`);break;
 case'snooze':agent.followup='snoozed';addEvent('周末话题暂缓跟进');commit(api);api.closeSheet();api.render();break;
 case'stop-followup':agent.followup='stopped';addEvent('周末话题停止主动跟进');commit(api);api.closeSheet();api.render();break;
 case'activity':api.sheet('最近在做什么',`<p class="a-panel-note">本机演示动态，可以回到对应任务查看结果。</p>${agent.tasks.map(x=>row('a-task',x.title,{waiting:'等待你决定',running:'整理演示进行中',paused:'已暂停',ready:'整理稿已生成',saved:'已导出',cancelled:'已取消',blocked:'需要调整资料'}[x.status],'right','data-id="'+x.id+'"')).join('')}${agent.events.length?'<div class="a-events">'+agent.events.slice(0,8).map(e=>'<p><small>'+(e.day?'隔天':'今天')+'</small>'+esc(e.text)+'</p>').join('')+'</div>':'<p>还没有新任务。可以先从整理最近的记录开始。</p>'}`);break;
 case'settings':api.sheet('陪伴设置',`${row('a-history','话题与对话','主对话与单条记录分开','history')}${row('a-route','资料来源','选择可供这次演示使用的内容','link','data-page="sources"')}${row('a-toggle-memory',agent.remember?'从交流建立记忆：开启':'从交流建立记忆：关闭','只影响后续记忆建议','journal')}${row('a-followup','主动跟进','暂缓或停止周末话题','history')}${row('a-voice-settings','声音','声音交互演示与真实音色的边界','wave')}<p class="a-panel-note">演示状态只存在当前浏览器，不连接真实模型或手机资料。</p>`);break;
 case'toggle-memory':agent.remember=!agent.remember;commit(api);handleAgentAction('a-settings',b,api);break;
 case'history':api.sheet('一直聊着的事',Object.values(agent.threads).map(th=>row('a-open-thread',th.label,th.messages.length+' 条消息 · '+(th.context?'限定资料':'主对话'),'right','data-context="'+esc(th.context)+'"')).join(''));break;
 case'open-thread':returnToChat(api,context);break;
 case'attach':api.sheet('带进对话',`${row('a-attach-text','选择一个文本文件','本机读取，预览后再发送','file')}${row('a-attach-link','分享一个链接','只保存文字，不自动访问网页','link')}<p class="a-panel-note">照片与语音识别尚未接入，不会上传文件。</p>`);break;
 case'attach-link':api.sheet('留下一个链接',`<label class="a-field">链接<input id="a-link" type="url" placeholder="https://…"></label><textarea id="a-link-note" aria-label="链接说明" placeholder="这篇内容让你想到什么？"></textarea>${button('send-link','放进当前对话')}`);break;
 case'send-link':{const url=document.querySelector('#a-link').value.trim();let valid=false;try{valid=['https:','http:'].includes(new URL(url).protocol)}catch{}if(!valid){api.notify('请填写完整的 http 或 https 链接。');break}const note=document.querySelector('#a-link-note').value;sendAgentMessage((note?note+'\n':'')+url,session.context,api);break}
 case'attach-text':api.pickFiles('.txt,.md',false,async files=>{const f=files[0];if(!f)return;if(f.size>100000){api.notify('演示支持 100 KB 以内的文本文件。');return}try{const text=await f.text();session.pendingFile={name:f.name,text};api.sheet('发送前看看',`<p>${esc(f.name)}</p><textarea id="a-file-text" aria-label="文件内容预览">${esc(text)}</textarea>${button('send-file','发送到当前对话')}`)}catch{api.notify('文件未能读取，请重新选择。')}});break;
 case'send-file':sendAgentMessage('文件：'+session.pendingFile.name+'\n'+document.querySelector('#a-file-text').value,session.context,api);session.pendingFile=null;break;
 case'save-message':{const c=thread(context).messages.find(x=>x.id===value&&x.role==='user');if(!c)break;session.saveMessage={context,text:c.text};api.sheet('留下自己的这段话',`<textarea id="a-save-text" aria-label="保存自己的发言">${esc(c.text)}</textarea><p class="a-panel-note">只保存你的发言；助手的文字不写成你的经历。</p>${context?row('a-append-message','补充到原'+(context.startsWith('photo:')?'照片':'记录'),'保持原来的关联关系','journal'):''}${row('a-new-entry-message','新建记录草稿','先编辑，再保存','write')}`);break}
 case'append-message':{const c=session.saveMessage,text=document.querySelector('#a-save-text').value;if(api.append({target:c.context.startsWith('photo:')?'photo':'entry',id:c.context.replace(/^photo:/,'')},text)){api.closeSheet();api.notify('已追加到原对象')}break}
 case'new-entry-message':api.startEntry({body:document.querySelector('#a-save-text').value});break;
 case'unconnected':api.sheet('尚未连接','<p>这项来源需要实际设备权限与服务接入。目前不会读取任何手机、日历或外部账户内容。</p>');break;
 case'voice-settings':api.sheet('声音与交流',`<p>先体验倾听、回应、打断与继续的流程。</p>${row('a-voice','打开语音交互演示','不录音，不生成声音','wave','data-context="'+esc(session.context)+'"')}<p class="a-panel-note">熟悉音色与真实录音属于后续接入能力。助手保持自己的身份，不模拟女儿真实发来的消息。</p>`);break;
 case'voice':session.context=context;session.wasPlaying=runtime.playing;runtime.playing=false;runtime.audio?.pause();stopVoice();session.voice='idle';session.voiceSeconds=0;api.navigate('agent-voice');break;
 case'voice-start':stopVoice();session.voice='listening';session.voiceSeconds=0;session.voiceTimer=setInterval(()=>{if(session.voice==='listening'){session.voiceSeconds++;const el=document.querySelector('.a-voice-state');if(el)el.textContent='正在倾听 · '+String(Math.floor(session.voiceSeconds/60)).padStart(2,'0')+':'+String(session.voiceSeconds%60).padStart(2,'0')}},1000);api.render();break;
 case'voice-pause':session.voice=session.voice==='paused'?'listening':'paused';api.render();break;
 case'voice-finish':stopVoice();session.voice='review';session.voiceText='帮我整理这个月的记录，保留我原来的说话方式。';api.render();break;
 case'voice-send':{const text=document.querySelector('#a-voice-text').value.trim();if(!text){api.notify('先填写要发送的内容。');break}session.voiceReply=sendAgentMessage(text,session.context,api,{navigate:false})?.text||'';session.voice='thinking';api.render();session.replyTimer=setTimeout(()=>{if(session.voice==='thinking'){session.voice='speaking';api.render()}},800);break}
 case'voice-exit':exitVoice(api);break;
 }
 return true;
}
export function afterAgentRender(api){
 if(api.route.page!=='agent-voice'&&session.voice!=='idle'){stopVoice();session.voice='idle';if(session.wasPlaying){runtime.playing=true;runtime.audio?.play().catch(()=>runtime.playing=false)}session.wasPlaying=false}
 for(const t of agent.tasks)if(t.status==='running'&&!timers.has(t.id)){timers.set(t.id,setTimeout(()=>{timers.delete(t.id);if(settleTasks())api.render()},Math.max(10,1810-(Date.now()-t.startedAt))))}
 const scroll=document.querySelector('#a-messages');if(scroll&&session.scrollBottom){scroll.scrollTop=scroll.scrollHeight;session.scrollBottom=false}
 const input=document.querySelector('.a-composer textarea');if(input)input.addEventListener('keydown',e=>{if(e.key==='Enter'&&!e.shiftKey&&!e.isComposing){e.preventDefault();input.form.requestSubmit()}});
 const body=document.querySelector('.a-artifact-body');if(body){body.style.height='auto';body.style.height=Math.max(body.scrollHeight,280)+'px'}
}
