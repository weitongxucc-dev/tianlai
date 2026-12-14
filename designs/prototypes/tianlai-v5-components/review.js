const $=s=>document.querySelector(s), phone=$('#phone')
const root='../../../apps/tianlai/assets/visuals/'
const art=(file,w=32,cls='')=>`<img class="${cls}" width="${w}" src="${root+file}" alt="">`
const cases=[
['home','陪伴首页','homes-day','接下来做什么','原来在安排之前先交代手札和空相册。保留天光与光球，把下一件事提前。相册没有照片时，只出现一次添加入口。','点开 16:30 的安排，再点「每日简报」。'],
['brief','每日简报','details-brief-1.0','五条安排，一次来源','同一天的五条记录都写「手动填写」。现在把共同来源放在日期下，时间与事情直接对齐。','收起「接下来」，再打开一个待办。'],
['life','生活首页','homes-life','一眼读完四个数','四次「手动」合并到日期下。保留每项的单位、变化与断点。时间线合并同刻读数。','点步数，查看当天的值和对照。'],
['memory','记忆管理','origins-manager-1.0','这句话，还能参考吗？','「已停止使用」和「暂停中」容易被当作两种状态。统一为暂停，单独放置删除，原话跟着记忆走。','暂停第一条，切到暂停中再恢复。也可以打开管理，试着取消删除。'],
['find','本机查找','lookup-1.0','让命中的一句话先出现','只命中一条记忆时，记录和照片各给了一次空态和清除。保留分类，只展开命中项。','试着查「海边」，再改回「散步」。'],
['chat','对话摘录','dialogue-1.0','引用会发给谁？','手机图标难以预测去向。资料入口写出「引用」，手札附件另列。已完成回复保留操作，收起常规状态。','先写几个字，再点「摘一句」。也可用「引用资料」核对一条短信。'],
['voice','原声与追加','wave-1.0','补写到哪篇手札？','原先用发送箭头补充。现在明确追加的对象，原始录音与后来补写的内容分开。','点波形切换位置，写下补充，再点「追加到这篇」。'],
['steps','历史清除','probe','清除的是哪一天？','旧图来自历史日期测试容器。面板选中 12 月 10 日，操作却写着「清除今天」。让面板、确认和结果都带上目标日期。','点清除，先取消，再确认。核对 14 日的 6,300 步是否还在。'],
['wheel','数字滚轮','misans-pressure','两列读数，一起核对','保留拨动与精确输入。把配对、单位、异常反馈放在同一视野，录入时缩短湖景。','滑动或点相邻数字。切换精确输入，试填 80 / 120，再改回来。'],
['music','音乐与随感','disc-1.0','换歌也记得这一秒','原来的省略号直接打开歌曲记录。用明确入口和可定位的书签，写随感时锁定曲名与时间。','拖进度，点羽毛写一句，再看歌曲记录。'],
['album','小桐相册','growth-1.0','先看照片，再翻年龄','把两套翻页入口合成一条有缩略图的年龄带。保留生日、照片和图注，未知日期独立放置。','从 6 岁切到 5 岁和待整理，点照片看大图。'],
['apps','连接应用','access-1.0','保留 A 版，讲清下一步','保留应用图标、日历两项和行尾动作。按次选人与持续授权分开，飞书提前说明条件。','试短信、联系人、健康数据和飞书。许可、查找和发送彼此独立。'],
['sms','短信授权','allow-1.0','允许之后，还要查找','原有范围完整但藏在段落里。按系统权限、实际查询、放入草稿三步讲清。','先暂不允许，再模拟允许。查「取件」，核对后放入草稿。'],
['service','对话与语音','services-1.0','没设置，也能继续写','先交代本机能做什么。按任务展开外部服务，让接收方、上传内容和费用一起出现。','展开语音与文字两行。样板不接受任何密钥。'],
['backup','本机副本','include-1.0','带走哪些，谁能看？','未加密的说明原先混在介绍里。将固定内容、额外选项和风险分开，决定前再看一眼。','勾选陪伴记忆与会话，查看范围并取消。不会生成文件。']
]
const paths={
back:'M20 12H4m7-7-7 7 7 7',go:'m9 5 7 7-7 7',down:'m5 9 7 7 7-7',up:'m5 15 7-7 7 7',x:'m6 6 12 12M6 18 18 6',add:'M4 12h16M12 4v16',tick:'m4 12 5 5L20 6',lens:'M17 10a7 7 0 1 1-14 0 7 7 0 1 1 14 0Zm-2 5 6 6',list:'M9 6h12M9 12h12M9 18h12M3 6h1M3 12h1M3 18h1',cal:'M3 5h18v16H3zM3 10h18M7 3v4M17 3v4',book:'M5 3h14v18l-7-4-7 4Z',bubble:'M3 4h18v13H9l-6 4zM8 10h.2m3.8 0h.2m3.8 0h.2',bell:'M5 11a7 7 0 0 1 14 0v5l2 2H3l2-2zM10 21h4',music:'M10 17V5l10-2v12M10 17a3 3 0 1 1-6 0 3 3 0 0 1 6 0M20 15a3 3 0 1 1-6 0 3 3 0 0 1 6 0',person:'M16 7a4 4 0 1 1-8 0 4 4 0 1 1 8 0M4 21v-1a8 7 0 0 1 16 0v1',file:'M5 3h10l4 4v14H5zM14 3v6h5M9 13h6M9 17h6',health:'M2 12h6l3-8 3 16 3-8h5',plane:'m2 10 20-7-7 19-4-8zm9 4 11-11',apps:'M3 3h7v7H3zM14 3h7v7h-7zM3 14h7v7H3zM14 14h7v7h-7z',mic:'M9 6a3 3 0 0 1 6 0v6a3 3 0 0 1-6 0zM5 11a7 7 0 0 0 14 0M12 18v4',play:'M6 3v18l14-9Z',pause:'M8 5v14M16 5v14',pen:'M3 21l5-1L21 7l-4-4L4 16zM14 6l4 4',feather:'M3 21 15 9M6 18l1-8 6-6a5 5 0 0 1 7 7l-3 3h-5l2 2-2 2z',lock:'M4 10h16v11H4zM8 10V7a4 4 0 1 1 8 0v3M12 14v3',quote:'M4 6h6v6l-5 6m9-12h6v6l-5 6',more:'M4 12h1m6 0h1m6 0h1',photo:'M3 4h18v16H3zM3 17l6-6 5 5 3-3 4 4M16 8h.1',send:'M12 21V3m-7 7 7-7 7 7'}
const i=(k,n=21)=>`<svg aria-hidden="true" width="${n}" height="${n}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${k==='more'?3:1.7}" stroke-linecap="round" stroke-linejoin="round"><path d="${paths[k]}"/></svg>`
const esc=t=>String(t).replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;')
const btn=(label,a='',c='link',aria='')=>`<button class="${c}" data-a="${a||'limit'}" ${aria?'aria-label="'+aria+'"':''}>${label}</button>`
const ib=(k,l,a='',c='')=>btn(i(k),a,c,l)
const bar=(title,right='',a='back')=>`<div class="bar">${ib('back','返回',a)}<h2 class="grow">${title}</h2>${right}</div>`
const topbar=(title,right)=>`<div class="bar home"><h2 class="grow">${title}</h2>${right}</div>`
const edit=(t,save)=>`<div class="bar edit">${ib('back','返回','back')}<span class="title">${t}</span>${btn('保存',save)}</div>`
const body=(head,content,foot='')=>`<div class="page">${head}<div class="scroll">${content}</div>${foot}</div>`
const small=t=>`<small>${t}</small>`,div='<div class="divider"></div>', title=t=>`<h3>${t}</h3>`
const item=(name,sub,end='',start='')=>`${start}<span class="grow"><span class="name">${name}</span>${sub?small(sub):''}</span>${end}`
const row=(name,sub,a,end=i('go',16),start='')=>btn(item(name,sub,end,start),a,'full line stack')
const nav=x=>`<div class="nav">${[['bubble','陪伴','home'],['cal','生活','life'],['music','','music'],['book','记忆','memory'],['person','我的','apps']].map(([k,l,a])=>btn(i(k,23)+l,'to:'+a,a===x?'on':l?'':'round',l||'音乐')).join('')}</div>`
const panel=(t,content,foot='',center=false)=>`<div class="shade"><section role="dialog" aria-modal="true" aria-label="${t}" class="${center?'dialog':'sheet'}">${title(t)}${content}${foot?'<div class="foot">'+foot+'</div>':''}</section></div>`
const end=(confirm,a,c='solid',cancel='取消')=>`<div class="end">${btn(cancel,'close')+btn(confirm,a,c)}</div>`
const callout=t=>`<div class="hint">${t}</div>`
const say=t=>$('#notice').textContent=t
let index=0,s={},large=false,historyStack=[],stage='',priorFocus
const code=()=>cases[index][0]
function start(n,remember=false){
 if(remember)historyStack.push([index,s,stage,$('.scroll')?.scrollTop||0])
 else historyStack=[]
 index=(n+cases.length)%cases.length
 s={steps:4250,high:120,low:80,sec:82,at:9,age:0,extras:[false,false,false],q:'散步',note:'',draft:'',phrase:'我喜欢在晚饭后沿河散步。'}
 stage=({steps:'steps',backup:'export',sms:'allow'})[code()]||''
 present()
}
function present(){
 const [key,label,src,head,why,goal]=cases[index]
 $('#original').src='current/'+src+'.png'
 $('#count').textContent=String(index+1).padStart(2,'0')+'　/　'+cases.length+'　　 '+label
 $('h1').textContent=head;$('#why').textContent=why;$('#goal').textContent=goal
 document.querySelectorAll('nav button').forEach((b,n)=>b.setAttribute('aria-current',n===index))
 $('select').value=index
 say('只演示本组任务。切换目录或重置会清空这组试填内容。')
 render(false);fit()
}
function fit(){
 const narrow=innerWidth<=660
 const scale=Math.min(1,narrow?(innerWidth-36)/390:Math.min((innerWidth-(innerWidth<=1120?52:570))/780,Math.max(.69,(innerHeight-140)/844)))
 document.querySelectorAll('.frame').forEach(f=>{f.style.width=390*scale+'px';f.style.height=844*scale+'px';f.firstElementChild.style.transform='scale('+scale+')'})
 if(narrow){$('.pair').scrollLeft=1000;$('.old .cap b').textContent='当前版 · 左滑看候选';$('.new .cap b').textContent='V5 候选 · 右滑看当前版'}
 else{$('.old .cap b').textContent='当前版';$('.new .cap b').textContent='V5 候选'}
}
const groups={0:'一眼看清今天',5:'写到正确的地方',9:'听见与看见',11:'决定谁能使用'}
$('nav').innerHTML=cases.map(([id,label],n)=>(groups[n]?'<h3>'+groups[n]+'</h3>':'')+`<button data-n="${n}"><span>${String(n+1).padStart(2,'0')}</span>${label}</button>`).join('')
$('select').innerHTML=cases.map(([id,l],n)=>`<option value="${n}">${n+1}　${l}</option>`).join('')
$('nav').onclick=e=>{let b=e.target.closest('button');if(b)start(+b.dataset.n)}
$('select').onchange=e=>start(+e.target.value)
$('#prev').onclick=()=>start(index-1);$('#next').onclick=()=>start(index+1)
$('#reset').onclick=()=>start(index)
$('#size').onclick=()=>{large=!large;$('#size').setAttribute('aria-pressed',large);$('#size').textContent=large?'常规字号':'双倍字号';render()}
window.onresize=fit
const day='12 月 14 日',ink=t=>`<span class="blue">${t}</span>`
const composer=()=>`<div class="composer">${ib('add','给手札添加附件','attach')}<textarea id="draft" aria-label="对话草稿" placeholder="想说些什么？">${esc(s.draft)}</textarea>${ib(s.draft?'send':'mic',s.draft?'发送':'录音','nosend','round')}</div>`
const hero=(file,text)=>`<div class="hero" style="background-image:url(${root+file}.webp)"><div>${text}</div></div>`
const tasks=['去花市取一束洋桔梗','给家里打电话','整理周末的照片','把书还到图书馆','选一张照片做明信片'],times=['15:00','17:00','20:00','09:00','待定']
function home(){return body(topbar('陪伴',btn('继续对话','to:chat')+ib('lens','本机查找','to:find')+ib('more','更多','homeMenu')),
 hero('companion-noon',small(day+'　星期一')+'<h2 style="font-size:calc(32 * var(--u))">中午好。</h2>'+btn('附近天气','weather')+art('orb-idle.png',90,'orb'))+
 `<div class="row clockline"><span class="time">12:41</span><svg viewBox="0 0 250 42" class="grow" aria-hidden="true"><path d="M0 27 Q125 -6 250 27" stroke="#a0c4de" fill="none" stroke-width="1.4"/><path d="M0 27 Q65 10 132 10.55" stroke="#1974bb" fill="none" stroke-width="1.8"/><circle cx="132" cy="11" r="7" fill="#f8cb7880"/><circle cx="132" cy="11" r="4" fill="#ce731e"/><circle cx="172" cy="13" r="3" fill="#24629e"/><g font-size="12" fill="#41566d"><text x="52" y="36">06</text><text x="118" y="34">12</text><text x="181" y="36">18</text></g></svg></div><div class="spread"><span class="sub">接下来</span>${btn('每日简报'+i('go',15),'todayBrief')}</div>
 ${btn('<span class="time big">16:30</span><span class="grow name">取回冲洗好的照片<small>手动填写</small></span>'+i(s.open?'up':'down',18),'todo','full stack')}
 ${s.open?'<div class="row">'+btn('查看待办','task')+'</div>':''}
 ${div}<div class="spread">${title('今天的片段')+btn(i('pen',15)+'写下今天','journal')}</div>
 ${row('河边的傍晚','今天写了 1 条手札','journal',i('go',16),art('life-path.webp',64))}
 <div class="objects gap">${[['voice-journal','整理原声','to:voice'],['health-diet','身体变化','to:life'],['growth-album','添加照片','photo']].map(([k,t,a])=>btn(art('object-'+k+'.png',72)+t,a,'')).join('')}</div>${btn('<span class="grow">今日步数　'+ink('5,276 步')+'</span><svg width="100" height="32" viewBox="0 0 100 32">'+[27,21,2,29,6,28,21].map((h,n)=>'<rect x="'+(n*14)+'" y="'+(31-h)+'" width="8" rx="4" height="'+h+'" fill="'+(n===6?'#1b76d2':'#a1cbe7')+'"/>').join('')+'</svg>'+small('近七天')+i('go',15),'to:life','full stack')}`,composer()+nav('home'))}
function brief(){return body(bar('每日简报',btn(i('add',17)+'待办','create')),hero('companion-noon',`<div class="row"><span class="daynum">13</span><div>12 月　星期日${small('5 项安排 · 均为手动填写')}</div></div>`)+
 [['接下来',[0,1,2]],['已到时间',[3]],['未定时间',[4]]].map(([t,ns],j)=>btn(`<span class="title">${t}</span><span class="grow sub">${ns.length} 项</span>`+i(s['fold'+j]?'down':'up',17),'fold'+j,'full space')+(s['fold'+j]?'':ns.map(n=>`<div class="line">${btn(`<span class="time">${times[n]}</span><span class="grow">${tasks[n]}</span>`,'task'+n,'grow full stack')+ib('more','管理'+tasks[n],'task'+n)}</div>`).join(''))).join('')+div+row('显示今日日历','按需读取标题与时间','calendar',ink('未开启')))}
const metrics=[['血压','118/76','mmHg','收缩压较上次 −2','#6740a9','4,31 27,20 M65,30 87,26 110,15 135,22'],['心率','72','次/分','较上次 +4','#a63655','4,32 26,18 M66,26 87,20 110,29 135,15'],['体重','65.4','kg','较上次 −0.2','#166abc','4,15 27,18 M65,16 87,26 110,21 135,24'],['步数','5,276','步','较上次 −1547','#167664','4,17 27,22 M65,20 87,34 110,20 135,23']]
function life(){return body(topbar('生活',ib('cal','日历')+ib('add','录入','to:wheel')+ib('more','更多')),hero('companion-noon',title('12 月 14 日　周一')+small('近七天 · 4 项均为手动记录'))+
 `<div class="metrics">${metrics.map(([k,v,u,t,c,d],n)=>btn(`<span style="color:${c}">${k}　${i('go',14)}</span><span class="big">${v} <span class="meta">${u}</span></span><svg class="plot" viewBox="0 0 140 42"><path stroke="${c}" d="M${d}" fill="none" stroke-width="1.8"/><circle cx="135" cy="${d.split(',').pop()}" r="3" fill="${c}"/></svg>${small(t)}`,'metric'+n,'')).join('')}</div><div class="spread space">${title('时间轴')+btn('记录一餐')}</div>${row('番茄鸡蛋面','一碗 · 380 千卡','meal',art('object-health-diet.png',42),ink('08:00'))+row('体重 65.4 kg','血压 118/76 mmHg','metric2','',ink('12:41'))}`,nav('life'))}
const excerpt='桥下的风正好停了一下，一声车铃从身后追上来。'
const smsText='请到青禾驿站取件'
function chat(){
 const reply=(t,n)=>`<div class="row stack">${art('orb-idle.png',22)}<span class="grow meta">陪伴　12:39</span>${btn(i('quote',15)+'摘一句','quote'+n)+ib('more','回复操作','reply')}</div><div class="gap" style="font-size:calc(16 * var(--u));line-height:1.75">${t}</div>`
 return body(bar('陪伴',btn(i('file',16)+'引用资料','sources')),
 `<div class="center meta">2026 年 12 月 14 日　·　本地模式</div><div class="chat space">想记下今天傍晚的散步，却不知道从哪儿写起。</div>
 ${reply('可以先写一个声音。比如风穿过桥洞的那一刻，你听见了什么？',0)}
 <div class="chat space">有一辆自行车经过，铃声特别清楚。</div>
 ${reply('那就从这声车铃开始吧。<div class="wash gap name">“'+excerpt+'”</div>',1)}
 ${s.draft?callout('对话草稿 · 尚未发送'):''}`,composer())}
const book='风从桥的那头来'
function voice(){return body(bar('手札',btn(i('pen',17)+'编辑','journal')),
 `<div class="row pad"><span class="daynum">13</span><span class="grow">2026 年 12 月${small('星期日　·　23 字')}</span>${art('life-path.webp',84)}</div>
 <div class="meta">留给小桐　·　允许 AI 参考</div><h2 class="space">${book}</h2>
 <div class="pad name">走到旧桥那儿，我停下来，录了一小段河边的声音。</div>${div}
 <div class="spread">${title('原始录音')+btn('第 1 / 2 段','tracks')}</div>
 <button aria-label="选择原声位置" class="full" data-a="wave"><svg viewBox="0 0 350 84" width="100%">${Array.from({length:87},(_,n)=>{let h=3+Math.abs(Math.sin(n*.125)*Math.cos(n*.83))*33;return `<path d="M${n*4+2} ${42-h}v${2*h}" stroke="${n<=s.at/24*86?'#1170c3':'#90a8bd'}" stroke-width="2.6" stroke-linecap="round"/>`}).join('')}</svg></button>
 <div class="spread stack"><span class="time" id="timeAt">00:${String(s.at).padStart(2,'0')}</span>${btn('−5 秒','rew')+ib(s.listen?'pause':'play','试听位置','listen','round')+btn('+5 秒','fwd')}<span class="sub">00:24</span></div>
 ${row('原音与转写','原音在本机 · 转写服务未设置','to:service',ink('去设置'))}
 ${s.written?'<div class="wash gap">'+small('12 月 14 日补写')+esc(s.written)+'</div>':small('发生于 12 月 13 日　·　12 月 14 日补记')}`,
 `<div class="box" style="margin:8px 14px 12px;padding-top:12px">${small('补写到《'+book+'》')}<div class="row stack"><input class="grow" aria-label="补充" id="note" value="${esc(s.note)}" placeholder="写下后来发生的事">${btn('追加到这篇','write')}</div></div>`)}
function steps(){return body(bar('步数历史'),`<div class="pad">${small('2026 年 12 月　·　手动记录')}</div>${row('12 月 14 日　今天','','today','6,300 步')+row('12 月 10 日　周四',s.cleared?'已清除':s.saved?'已保存':'','steps',ink(s.cleared?'未记录':s.steps.toLocaleString('en-US')+' 步'))}`)}
function wheel(){
 const dial=(key,l)=>`<div class="wheel center" data-wheel="${key}">${small(l)}${s.type?`<input id="${key}" class="entry big center" inputmode="numeric" value="${esc(s[key])}" aria-label="${l}">`:btn(String(+s[key]-1),key+'-','',l+'减一')+btn(String(s[key]),'precision','value',l+s[key]+'，精确输入')+btn(String(+s[key]+1),key+'+','',l+'加一')}</div>`
 return body(edit('今日生活录入','saveWheel'),hero('life-dusk',title('12 月 14 日')+small('2026 年　星期一'))+
 `<div class="spread pad">${small('体重　65.5 kg')+small('步数　6,275 步')}</div>${div}<div class="spread">${title('血压')+btn(s.type?'拨动选择':'精确输入','precision')}</div>
 <div class="row pad">${dial('high','收缩压')}<span class="title">/</span>${dial('low','舒张压')}</div>
 <div class="center">mmHg${callout(s.error?'<span class="red">'+s.error+'</span>':s.saved?'已保存到 12 月 14 日　'+s.saved:'手动记录 · 两个数一起保存')}</div>
 ${div+row('今日饮食','记下这一餐吃了什么','meal',i('pen'),art('object-health-diet.png',42))+row('健康数据','手动模式 · 查看读取范围','health')}`)}
function memory(){
 const paused=!!s.paused
 return body(bar('记忆管理',ib('add','新增')),`<div class="spread pad"><div>${title('正在参考 '+(s.removed||paused?1:2)+' 条')+small('暂停后保留原文，陪伴会跳过这句话。')}</div>${art('object-memory-envelope.png',74)}</div>
 <div class="row gap">${btn('全部 '+(s.removed?2:3),'all',s.only?'':'link tab')+btn('暂停中 '+(paused&&!s.removed?2:1),'paused',s.only?'link tab':'')}</div>
 ${s.removed||s.only&&!paused?'':`<div class="wash">${btn(item(s.phrase?esc(s.phrase):'',paused?'暂停中':'正在参考 · 本人确认',i(s.fold?'down':'up',18),i('book')),'fold','full')}
 ${s.fold?'':`${div+small('12 月 14 日　·　手札《河边的傍晚》')}<div class="gap">“今天走了另一条回家的路。”</div><div class="spread stack">${btn('看原文','origin')+btn('纠正','correct')+btn(paused?'恢复参考':'暂停使用','pauseMemory')+ib('more','管理这条记忆','manageMemory')}</div>`}</div>`}
 ${s.only?'':row('我在朝东的窗台养薄荷。','正在参考 · 12 月 12 日','mint',i('go',18),i('book'))}
 ${row('我喜欢在雨天听钢琴。','暂停中','piano',i('go',18),i('book'))}
 ${s.removed?callout('记忆已删除，手札仍保留。'):''}`)}
function result(){
 return !s.q?callout('输入关键词，在这台手机里查找。'):s.phrase.includes(s.q)&&!s.category?
 `<div class="spread pad">${title('记忆')+small('1 条命中')}</div>${row(esc(s.phrase).replace(esc(s.q),m=>ink(m)),'已确认 · 查看来源','origin',i('go',16),i('book'))}`:
 `<div class="center pad">${title('未找到相关'+(['内容','待办','记录','照片'][s.category||0]))+callout('换个词，或减少关键词。')+btn('清除关键词','clearQ')}</div>`}
function find(){return body(bar('本机查找'),`<div class="box row gap">${i('lens')}<input id="q" aria-label="查找" value="${esc(s.q)}">${ib('x','清空','clearQ')}</div><div class="row" style="flex-wrap:wrap;gap:2px">${['全部','记忆','待办','记录','照片'].map((k,n)=>btn(k,'cat'+n,(s.tab||0)===n?'link tab':'')).join('')}</div>${div}<div id="result">${result()}</div>`)}
function stamp(sec){return Math.floor(sec/60)+':'+String(sec%60).padStart(2,'0')}
function music(){return body(`<div class="bar">${ib('down','收起','back')+btn('歌曲记录','records')}</div>`,
 `<div class="center"><h2 class="space">山川之间</h2>${small(s.play?'播放中':'已暂停')}<div class="dial"><div class="${s.play?'spin':''}" style="height:100%">${art('music-vinyl-disc.png',252)+art('music-cover-neutral.png',100,'cover')}</div>${art('music-tonearm.png',42,'arm')}</div>
 ${btn('一只白鸟把河面轻轻划开 '+i('go',15),'lyrics','name')}
 <div class="spread space"><span class="sub" id="at">${stamp(s.sec)}</span>${btn(i('feather',19)+' 写随感','capture')}<span class="sub">3:44</span></div>
 <input type="range" min="0" max="224" value="${s.sec}" id="sec" aria-label="播放位置">
 <div class="spread">${[34,89,174].map((n,j)=>btn(i('book',16)+stamp(n),'mark'+n,'link')).join('')}</div>
 <div class="row pad" style="justify-content:space-evenly">${btn('−5 秒','mark'+Math.max(0,s.sec-5))+ib(s.play?'pause':'play',s.play?'暂停':'播放','play','round')+btn('+5 秒','mark'+Math.min(224,s.sec+5))}</div>${s.savedNote?btn('随感已存到 '+stamp(s.savedAt),'records'):''}</div>`)}
const photos=['life-lake','life-path','life-dusk','life-path'],ages=['6 岁','5 岁','4 岁','待整理']
const photo=()=>art(photos[s.age]+'.webp','100%')
function album(){return body(bar('小桐相册',ib('add','添加照片','photo')),`<div class="spread gap">${title('小桐的成长')+small('共 4 张')}</div>${small('2020 年 1 月 2 日出生')}<div class="pad">${btn(photo(),'zoom','full','看大图')}</div>
 ${small(['2026 年 4 月 18 日　·　6 岁','2025 年　·　5 岁','2024 年　·　4 岁','拍摄日期待确认'][s.age])}
 <div class="gap name">${s.age?'这张照片还没有图注。':'那天风很轻，小桐一直望着湖上的小船。'}</div>${div}
 <div class="spread pad">${ages.map((a,j)=>btn(art(photos[j]+'.webp',large?60:72)+a,'age'+j,s.age===j?'link':'').replace('<button','<button style="flex-direction:column;width:22%;border-bottom:2px solid '+(s.age===j?'#155fa8':'transparent')+'" aria-pressed="'+(j===s.age)+'"')).join('')}</div>`)}
const icon=(k,c)=>`<span class="icon" style="background:${c}">${i(k,24)}</span>`
function apps(){
 const app=(k,c,n,t,l,a)=>row(n,t,a,`<span class="link">${l}</span>`,icon(k,c))
 return body(bar('连接应用',ib('lens','查找应用','appSearch')),`<div class="spread">${title('已连接')+btn('管理','manage')}</div>
 <div class="box">${app('cal','#df5e54','日历','今天 2 项 · 只读','查看','calendar')}
 <div style="margin-left:54px">${small('10:30　站立锻炼　已过')}<div class="gap">13:30　站立锻炼</div></div>
 ${app('bell','#8662dc','当前通知','查找通知栏里的消息','查找','notifications')}
 ${s.allowed?app('bubble','#0aa96e','短信','允许读取 · 按需查找','查找','query'):''}</div>
 <div class="gap">${title('更多应用')}</div><div class="box">
 ${s.allowed?'':app('bubble','#0aa96e','短信',s.denied?'未允许 · 仍可手动输入':'查找取件、出行和预约信息','连接','allow')}
 ${app('person','#ee8a36','联系人','只带入这次选中的姓名','选人','contact')}
 ${app('file','#3e8ef0','文件','从本次选取的文档里摘一句','选文件','file')}
 ${app('health','#f45c76','健康数据',s.partial?'步数暂无读数 · 体重有读数 · 血压未允许':'按项目查看步数、体重和血压','查看范围','health')}
 ${app('plane','#4288e5','飞书','查工作文档和会话，需 ID 和令牌','连接','feishu')}
 ${app('apps','#328aa2','其他应用','GitHub Issues、Microsoft To Do','查看','manage')}</div>`)}
function service(){return body(bar('对话与语音'),`<div class="pad">${title('写手札、录原音')+callout('这两件事在本机就能完成。')}</div>${title('需要在线服务的功能')}<div class="box gap">
 ${['把录音转成文字','对话与文字润色'].map((t,j)=>row(t,(j?'DeepSeek':'MiniMax')+' · 未设置','srv'+j,i(s['srv'+j]?'up':'down'),i(j?'bubble':'mic'))+(s['srv'+j]?callout((j?'DeepSeek 会收到发送的文字和相关资料。':'MiniMax 会收到要转写的录音。')+'服务商可能按用量收费。'+small('需要服务密钥，样板不收集。')):'' )).join('')}</div>
 ${row('高级设置','接口地址与模型名称','advanced',i('down'))}
 ${callout('发送前可核对内容。没有设置在线服务时，仍可继续在本机记录。')}`)}
const extras=['原曲文件','音色与试听文件','陪伴记忆与会话']
const fixed='记录、相册、本机原件、歌曲资料与歌单'
function backup(){return body(bar('备份与找回记录'),title('这台手机里')+callout('文字记录与补充 0 条 · 还没有登记媒体原件')+row('本机查找','','to:find')+row('保存本机副本','选择要带走的内容','export')+callout('尚未生成副本'))}
const details={
homeMenu:['更多','本组可从目录查看生活、记忆与连接应用。'],weather:['附近天气','需要你主动选择位置。样板不会请求定位。'],journal:['手札','本组演示阅读入口。写入请试「原声与追加」。'],photo:['添加照片','只选择这次要加入相册的照片。样板不会打开真实相册。'],create:['新建待办','先写要做的事，时间可以稍后再选。'],calendar:['今日日历','只读标题和时间，不会修改系统日程。'],meal:['今日饮食','番茄鸡蛋面　一碗 · 380 千卡'],tracks:['原始录音','第 1 / 2 段 · 当前片段 00:24'],mint:['我在朝东的窗台养薄荷。','12 月 12 日 · 正在参考'],piano:['我喜欢在雨天听钢琴。','暂停中 · 陪伴会跳过这句话。'],origin:['河边的傍晚','今天走了另一条回家的路。'],today:['12 月 14 日步数','6,300 步 · 手动记录'],lyrics:['山川之间','一只白鸟把河面轻轻划开'],notifications:['查找当前通知','仅在本机查找还在通知栏中的消息。'],contact:['选一位联系人','只将你选中的姓名放入草稿，不会持续读取通讯录。'],file:['选一份文件','在本机预览和选段，核对后再放入草稿。'],feishu:['连接飞书','需要文件夹、文档或会话 ID 中的至少一项，以及用户访问令牌。读取文档还需工作区域名。样板不收集凭据。'],manage:['管理应用','查看允许范围、最近使用与停止入口。停止读取不会删除已发送的内容。'],advanced:['高级设置','接收域名和模型在这里核对。本样板不修改服务设置。'],attach:['给手札加附件','照片、录音和文件会加入手札。需要放进对话时，请用「引用资料」。'],reply:['回复详情','已完成 · 本地模式'],nosend:['仅供试写','样板不会录音或发送消息。草稿留在当前预览里。'],limit:['演示范围','这个控件保留位置。请按「试一试」体验本组重点操作。']}
function overlay(){
 if(!stage)return ''
 if(details[stage])return panel(details[stage][0],callout(details[stage][1]),btn('返回','close'))
 if(stage.startsWith('task')){const n=stage.slice(4);return panel(n?tasks[n]:'取回冲洗好的照片',callout((n?'12 月 13 日　'+times[n]:'12 月 14 日　16:30')+' · 手动填写'),btn('返回','close'))}
 if(stage.startsWith('metric')){const [k,v,u,t]=metrics[+stage.slice(-1)];return panel('12 月 14 日'+k,'<div class="big space">'+v+' '+u+'</div>'+callout(t+' · 手动记录'),btn('返回','close'))}
 switch(stage){
 case 'todayBrief':return panel('12 月 14 日 · 每日简报',row('取回冲洗好的照片','16:30 · 手动填写','task')+callout('今天接下来有 1 项安排。'),btn('返回','close'))
 case 'health':return panel('健康数据',callout('按项目查看读取范围。拒绝后仍可手动记录。')+['步数','体重','血压'].map((t,n)=>row(t,s.partial?['已允许 · 暂无读数','已允许 · 有读数','未允许'][n]:'未允许','partial','')).join(''),btn('返回','close')+btn(s.partial?'模拟撤权':'模拟部分允许','partial'))
 case 'steps':return panel('12 月 10 日步数',callout('2026 年　星期四 · 手动记录')+`<div class="row entry"><input id="amount" aria-label="步数" inputmode="numeric" class="big" value="${esc(s.amount??(s.cleared?'':s.steps))}">步</div>`+(s.error?callout('<span class="red">'+s.error+'</span>'):''),(s.cleared?'':btn('清除 12 月 10 日步数','clearSteps','red action'))+end('保存','saveSteps','link'))
 case 'clearSteps':return panel('清除 12 月 10 日步数？',callout('这一天的 '+s.steps.toLocaleString('en-US')+' 步将被清除。12 月 14 日的 6,300 步不变。'),end('清除步数','erase','red action'),true)
 case 'sources':return panel('引用到对话草稿',row('短信','先查找，再核对','allow')+row('联系人','只选一次','contact')+row('文件','从文档中摘录','file'),btn('取消','close'))
 case 'quote0':case 'quote1':return panel('摘一句到对话草稿',`<div class="wash gap">${stage==='quote1'?excerpt:'可以先写一个声音。比如风穿过桥洞的那一刻，你听见了什么？'}</div>`+callout('保留已经写好的文字，不会自动发送。'),end('放入草稿','append'))
 case 'allow':return panel('允许天籁读取短信？',`<div class="row gap">${icon('bubble','#0aa96e')}查取件、出行和预约信息</div>
 ${div}<div>系统会授予短信读取权限</div>${callout('部分设备可能限制授权。天籁不会发送短信。')}
 <div>只有你查找时才读</div>${callout('范围是最近 7 天收件箱里最新的 50 条。结果只在本机显示。')}
 <div>核对后再放入对话草稿</div>${callout('可随时在系统设置中撤回。不允许也能自己输入。')}`,end('模拟允许','grant','solid','暂不允许'))
 case 'query':return panel('查找短信',`<div class="row entry gap"><input id="query" aria-label="查找短信" placeholder="试试「取件」" value="${esc(s.query||'')}">${btn('查找','run')}</div>${s.ran?s.match?row(smsText,'12 月 11 日　12:00','verify'):callout('没有找到结果，换个词试试。'):''}`+callout('最近 7 天最新 50 条 · 仅在本机查找，过滤疑似验证码，最多显示 5 条。'),btn('取消','close'))
 case 'verify':return panel('核对短信摘录',callout('12 月 11 日　12:00')+title(smsText)+callout('只放入对话草稿，可修改或移除。发送后会保存到会话，可能交给在线模型处理并按设置同步。撤回权限不会删除已发送的内容。'),end('放入草稿','append'))
 case 'draft':return panel('对话草稿 · 未发送',`<textarea id="draft" aria-label="对话草稿">${esc(s.draft)}</textarea>`+callout('可继续修改，刚才的短信没有发送。'),btn('收起','close'))
 case 'manageMemory':return panel('管理这条记忆',callout(esc(s.phrase)),btn('取消','close')+btn('删除记忆','deleteMemory','red action'))
 case 'deleteMemory':return panel('删除这条记忆？',callout(esc(s.phrase))+'原手札仍会保留。',end('删除记忆','deleteNow','red action'),true)
 case 'correct':return panel('纠正这句话',`<textarea aria-label="纠正" id="correct">${esc(s.correct??s.phrase)}</textarea>`,end('保存','fix'))
 case 'zoom':return panel(ages[s.age],photo(),btn('关闭','close'))
 case 'capture':return panel('山川之间　'+stamp(s.locked),`<textarea id="thought" aria-label="随感" placeholder="此刻的想法">${esc(s.thought||'')}</textarea>`+callout('随感会留在打开书写时的这一秒。'),end('保存随感','keep'))
 case 'records':return panel('山川之间 · 歌曲记录',(s.savedNote?row(esc(s.savedNote),stamp(s.savedAt),'mark'+s.savedAt):'')+[34,89,174].map(n=>row(stamp(n),'回到这处标记','mark'+n)).join(''),btn('关闭','close'))
 case 'export':return panel('保存本机副本',callout('始终包含'+fixed+'。')+div+title('还要带上')+extras.map((t,n)=>btn(item(t,'',i(s.extras[n]?'tick':'add',18)),'extra'+n,'full line').replace('<button','<button aria-pressed="'+s.extras[n]+'"')).join('')+`<div class="gap red">ZIP 文件未加密</div>拿到文件的人可以查看其中的私密内容。`,end('核对范围','review'))
 case 'review':return panel('核对副本内容',callout(fixed+'。')+'额外带上'+(extras.filter((_,n)=>s.extras[n]).join('、')||' 0 项')+'。'+div+'文件未加密，请选只有你能访问的位置。',end('模拟选择位置','done','link','返回修改'),true)
 case 'done':return panel('已核对副本范围',callout('样板在选择位置前结束。没有创建文件，也没有上传任何资料。'),btn('关闭','close'))
 case 'appSearch':return panel('查找应用','<input id="appName" class="entry" aria-label="应用名" placeholder="输入应用名"><div id="matches"></div>',btn('取消','close'))
 }
 return ''
}
const views={home,brief,life,memory,find,chat,voice,steps,wheel,music,album,apps,sms:apps,service,backup}
function render(keep=true){
 const pos=keep?$('.scroll')?.scrollTop||0:0,modalPos=keep?$('.sheet')?.scrollTop||0:0
 const k=code()
 phone.className=(['apps','sms','service','backup'].includes(k)?'tool':k==='music'?'sea':'')+(large?' wide':'')
 phone.innerHTML=views[k]()+overlay()
 $('.scroll').scrollTop=pos
 if($('.shade')){
  $('.page').inert=true
  if($('.sheet'))$('.sheet').scrollTop=modalPos
  const dlg=$('[role=dialog]');dlg.tabIndex=-1;dlg.focus({preventScroll:true})
 }
 if($('#draft')?.tagName==='TEXTAREA'&&!$('.shade'))grow($('#draft'))
}
function grow(el){el.style.height='';el.style.height=Math.min(155,el.scrollHeight+2)+'px'}
phone.oninput=e=>{
 const f=e.target,k=f.id
 if(!k)return
 s[k]=f.value
 if(k==='q')$('#result').innerHTML=result()
 if(k==='draft'&&f.closest('.composer')){grow(f);f.nextElementSibling.innerHTML=i(s.draft?'send':'mic');f.nextElementSibling.ariaLabel=s.draft?'发送':'录音'}
 if(k==='high'||k==='low'){s.saved=false;const hint=$('.center>.hint');if(hint)hint.textContent='手动记录 · 两个数一起保存'}
 if(k==='sec'){$('#at').textContent=stamp(+f.value);s.sec=+f.value}
 if(k==='appName')$('#matches').innerHTML=['短信','联系人','文件','飞书','日历','健康数据'].map((n,j)=>f.value&&n.includes(f.value)?row(n,'',['allow','contact','file','feishu','calendar','health'][j]):'').join('')
 if(k==='query'&&s.ran){s.ran=false;$('.sheet .line')?.remove()}
}
function back(){
 if(stage){act('close');return}
 if(!historyStack.length){say('已在本组起点。可从目录切换任务，或重置试填内容。');return}
 let pos;[index,s,stage,pos]=historyStack.pop();present();$('.scroll').scrollTop=pos
}
const inRange=(k,n)=>Math.min(k==='high'?250:160,Math.max(k==='high'?60:40,n))
function act(a,e){
 let was=stage
 if(a.startsWith('to:'))return start(cases.findIndex(c=>c[0]===a.slice(3)),true)
 if(a==='back')return back()
 if(a==='close'){
  if(stage==='allow')s.denied=true
  if(stage==='steps'){delete s.amount;s.error=''}
  if(stage==='correct')delete s.correct
  stage=({clearSteps:'steps',verify:'query',review:'export'})[stage]||''
 }else if(/^fold|^srv/.test(a)||a==='play'||a==='listen'){s[a]=!s[a];if(['listen','play'].includes(a))say('仅模拟播放位置，没有实际音频。')}
 else if(/^cat/.test(a)){s.tab=+a.slice(3);s.category=s.tab>1?s.tab-1:0}
 else if(/^age/.test(a))s.age=+a.slice(3)
 else if(/^mark/.test(a)){s.sec=+a.slice(4);stage=''}
 else if(/^extra/.test(a)){let n=+a.slice(-1);s.extras[n]=!s.extras[n]}
 else if(/^(high|low)[+-]$/.test(a)){let k=a.slice(0,-1);s[k]=inRange(k,+s[k]+(a.endsWith('+')?1:-1));s.saved=false;s.error=''}
 else switch(a){
 case 'partial':s.partial=!s.partial;break
 case 'todo':s.open=!s.open;break
 case 'all':case 'paused':s.only=a==='paused';break
 case 'pauseMemory':s.paused=!s.paused;break
 case 'deleteNow':s.removed=true;stage='';break
 case 'fix':if(s.correct!==undefined&&!s.correct.trim())return say('先写下纠正后的句子。');s.phrase=s.correct??s.phrase;stage='';break
 case 'clearQ':s.q='';break
 case 'wave':{let r=e.target.closest('button').getBoundingClientRect();s.at=e.detail?Math.round(24*(e.clientX-r.left)/r.width):Math.min(24,s.at+1);break}
 case 'rew':case 'fwd':s.at=Math.min(24,Math.max(0,s.at+(a==='rew'?-5:5)));break
 case 'write':if(!s.note.trim())return say('请先写下补充内容。');s.written=(s.written?s.written+'　':'')+s.note;s.note='';break
 case 'erase':s.cleared=true;s.error='';delete s.amount;stage='';break
 case 'saveSteps':{let n=$('#amount').value.trim();if(!/^\d+$/.test(n)||+n>100000){s.error='请输入 0 到 100,000 之间的整数。';break}s.steps=+n;s.cleared=false;s.saved=true;s.error='';delete s.amount;stage='';break}
 case 'precision':case 'saveWheel':{
 let x=s.high,y=s.low
 s.saved=false
 s.error=![x,y].every(v=>/^\d+$/.test(v))||+x!==inRange('high',+x)||+y!==inRange('low',+y)?'请核对两项整数。收缩压 60–250，舒张压 40–160。':+x<=+y?'收缩压应高于舒张压，请核对。':''
 if(!s.error){if(a==='precision')s.type=!s.type;else s.saved=x+' / '+y+' mmHg'}break}
 case 'capture':if(!s.thought)s.locked=s.sec;stage='capture';break
 case 'keep':if(!s.thought?.trim())return say('先写一句随感。');s.savedAt=s.locked;s.savedNote=s.thought;s.thought='';stage='';break
 case 'grant':s.allowed=true;s.denied=false;stage='query';break
 case 'run':s.ran=true;s.match=s.query?.trim()&&smsText.includes(s.query.trim());break
 case 'append':s.draft=[s.draft,stage==='verify'?smsText:stage==='quote1'?excerpt:'可以先写一个声音。比如风穿过桥洞的那一刻，你听见了什么？'].filter(Boolean).join('\n');stage=code()==='chat'?'':'draft';say('已放入对话草稿，尚未发送。');break
 default:stage=a
 }
 if(!was&&stage)priorFocus=e?.target.closest('button')?.dataset.a
 render(was===stage||!was||!stage)
 if(was&&!stage&&priorFocus)phone.querySelector('[data-a="'+priorFocus+'"]')?.focus({preventScroll:true})
 if(['write','append'].includes(a))$('.scroll').scrollTop=10000
 if(a==='clearQ')$('#q').focus()
}
phone.onclick=e=>{const b=e.target.closest('[data-a]');if(b)act(b.dataset.a,e);else if(e.target.classList.contains('shade'))act('close')}
document.onkeydown=e=>{if(e.key==='Escape')back();if(e.key==='Enter'&&e.target.id==='query')act('run')}
let drag
phone.addEventListener('pointerdown',e=>{let w=e.target.closest('[data-wheel]');if(w&&!s.type)drag=[w.dataset.wheel,e.clientY]})
phone.addEventListener('pointerup',e=>{if(!drag)return;let [k,y]=drag;drag=null;if(Math.abs(y-e.clientY)>12){s[k]=inRange(k,+s[k]+Math.round((y-e.clientY)/18));s.saved=false;s.error='';render()}})
phone.addEventListener('wheel',e=>{let w=e.target.closest('[data-wheel]');if(w&&!s.type){e.preventDefault();act(w.dataset.wheel+(e.deltaY>0?'+':'-'))}},{passive:false})
setInterval(()=>{if(document.hidden)return;if(s.play&&s.sec===224){s.play=false;$('.dial>div').classList.remove('spin');phone.querySelector('[data-a=play]').innerHTML=i('play')}if(s.play&&s.sec<224){s.sec++;$('#sec').value=s.sec;$('#at').textContent=stamp(s.sec)}if(s.listen){s.at=Math.min(s.at+1,24);if(s.at===24)s.listen=false;$('#timeAt').textContent='00:'+String(s.at).padStart(2,'0');phone.querySelectorAll('[data-a=wave] path').forEach((l,n)=>l.setAttribute('stroke',n<=s.at/24*86?'#1170c3':'#90a8bd'));if(!s.listen)phone.querySelector('[data-a=listen]').innerHTML=i('play')}},1000)
start(Math.max(0,cases.findIndex(c=>c[0]===location.hash.slice(1))))
