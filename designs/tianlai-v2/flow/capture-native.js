async page=>{
 await page.setViewportSize({width:1280,height:1050});await page.goto('http://127.0.0.1:4312/tianlai-v2/app.html#music');
 const routes=['music','records','album','agent','library','playlist/roadlist','import','player','entry/weekend','editor','age/6','photo/p1','template/p1','album-tools','chat/weekend','memories','tasks','sources'];
 const result={screens:[],assets:{}};
 for(let index=0;index<routes.length;index++){
  const route=routes[index];await page.goto('http://127.0.0.1:4312/tianlai-v2/app.html#'+route);await page.locator('#app .flow-head,#app .player-head').first().waitFor();await page.evaluate(()=>document.fonts.ready);
  const root='/Volumes/Dujiangyan-VM/雁阵音乐播放器/designs/tianlai-v2/screens/';await page.locator('#app').screenshot({path:root+route.replace('/','-')+'.png',animations:'disabled'});
  const screen=page.locator('#app');await screen.evaluate(s=>[...s.children].forEach(e=>e.style.visibility='hidden'));const bg='bg-'+index;result.assets[bg]=(await screen.screenshot({animations:'disabled'})).toString('base64');await screen.evaluate(s=>[...s.children].forEach(e=>e.style.visibility=''));
  const media=await page.evaluate(()=>{
   const clipped=el=>{let r=el.getBoundingClientRect();r={x:r.x,y:r.y,right:r.right,bottom:r.bottom};for(let p=el.parentElement;p;p=p.parentElement){const s=getComputedStyle(p);if(/hidden|auto|scroll/.test(s.overflowX+s.overflowY)){const q=p.getBoundingClientRect();r.x=Math.max(r.x,q.x);r.y=Math.max(r.y,q.y);r.right=Math.min(r.right,q.right);r.bottom=Math.min(r.bottom,q.bottom)}}return{x:r.x,y:r.y,width:r.right-r.x,height:r.bottom-r.y}};
   return [...document.querySelectorAll('#app .vinyl,#app img')].filter(el=>el.matches('.vinyl')||!el.closest('.vinyl')).map((el,i)=>{const r=clipped(el);if(r.width<1||r.height<1)return null;const key='m'+i;el.dataset.exportImage=key;return{key,clip:r}}).filter(Boolean);
  });
  for(const m of media){const loc=page.locator('[data-export-image='+m.key+']');await loc.evaluate(el=>{if(!el.matches('.vinyl'))for(const sib of el.parentElement.children)if(sib!==el){sib.dataset.wasVisibility=sib.style.visibility;sib.style.visibility='hidden'}});result.assets[index+'-'+m.key]=(await page.screenshot({clip:m.clip,animations:'disabled'})).toString('base64');await loc.evaluate(el=>{for(const sib of el.parentElement.children)if('wasVisibility'in sib.dataset){sib.style.visibility=sib.dataset.wasVisibility;delete sib.dataset.wasVisibility}});}
  const captured=await page.evaluate(({index,bg})=>{
   const screen=document.querySelector('#app'),origin=screen.getBoundingClientRect(),items=[];const color=s=>{const m=s.match(/rgba?\(([^)]+)\)/);if(!m)return null;const v=m[1].split(',').map(Number);return{r:v[0]/255,g:v[1]/255,b:v[2]/255,a:v.length>3?v[3]:1}};
   const walk=(el,opacity=1,clip={x:origin.x,y:origin.y,right:origin.right,bottom:origin.bottom})=>{
    const s=getComputedStyle(el),r=el.getBoundingClientRect();if(s.display==='none'||s.visibility==='hidden'||!r.width||!r.height||Number(s.opacity)===0)return;
    const x=Math.max(r.x,clip.x),y=Math.max(r.y,clip.y),right=Math.min(r.right,clip.right),bottom=Math.min(r.bottom,clip.bottom);if(right<=x||bottom<=y)return;const xy={x:x-origin.x,y:y-origin.y,w:right-x,h:bottom-y},o=opacity*Number(s.opacity),radius=s.borderTopLeftRadius.includes('%')?Math.min(r.width,r.height)*parseFloat(s.borderTopLeftRadius)/100:parseFloat(s.borderTopLeftRadius)||0;
    if(el.classList.contains('disc-shadow'))return;
    if(el.dataset.exportImage){items.push({type:'image',...xy,key:index+'-'+el.dataset.exportImage,radius,opacity:o,name:el.matches('.vinyl')?'唱片材质 · 位图':'摄影 · 位图'});return}
    if(el.tagName.toLowerCase()==='svg'){if(right-x<r.width-1||bottom-y<r.height-1)return;items.push({type:'svg',...xy,svg:el.outerHTML.replace('<svg ',`<svg fill="${s.fill}" stroke="${s.stroke}" stroke-width="${s.strokeWidth}" stroke-linecap="${s.strokeLinecap}" stroke-linejoin="${s.strokeLinejoin}" `).replace(/currentColor/g,s.color),opacity:o,name:el.closest('button')?.getAttribute('aria-label')||'图标'});return}
    const bgc=color(s.backgroundColor),borderSide=['Top','Right','Bottom','Left'].find(v=>parseFloat(s['border'+v+'Width'])>0);const bw=borderSide?parseFloat(s['border'+borderSide+'Width']):0;
    if(el!==screen&&((bgc&&bgc.a>0)||bw))items.push({type:'box',...xy,bg:bgc,radius,border:bw?color(s['border'+borderSide+'Color']):null,borderWidth:bw,borderSide:parseFloat(s.borderTopWidth)===parseFloat(s.borderBottomWidth)?'all':borderSide,opacity:o,name:typeof el.className==='string'?el.className:el.tagName});
    if(el.tagName==='INPUT'||el.tagName==='TEXTAREA'){
     if(el.type==='range'){items.push({type:'seek',...xy,value:Number(el.value)/Number(el.max),opacity:o});return}
     if(el.type==='checkbox')return;
     const size=parseFloat(s.fontSize);items.push({type:'text',x:r.x-origin.x+parseFloat(s.paddingLeft),y:r.y-origin.y+(el.tagName==='INPUT'?Math.max(0,(r.height-size*1.4)/2)-2:parseFloat(s.paddingTop)),w:r.width,h:r.height,text:el.value||el.placeholder,size,weight:parseFloat(s.fontWeight),color:{r:.38,g:.45,b:.55,a:1},lineHeight:parseFloat(s.lineHeight)||size*1.4,opacity:o,name:'可编辑输入内容'});return;
    }
    const nextClip=/hidden|auto|scroll/.test(s.overflowX+s.overflowY)?{x,y,right,bottom}:clip;
    for(const child of el.childNodes){if(child.nodeType===1)walk(child,o,nextClip);else if(child.nodeType===3&&child.textContent.trim()){
      const range=document.createRange(),lines=[];let at=0;for(const ch of child.textContent){const start=at;at+=ch.length;range.setStart(child,start);range.setEnd(child,at);const cr=range.getBoundingClientRect();if(!cr.width&&!cr.height)continue;if(cr.x<clip.x-1||cr.right>clip.right+1||cr.y<clip.y-2||cr.bottom>clip.bottom+2)continue;let line=lines.find(l=>Math.abs(l.y-cr.y)<2);if(!line){line={y:cr.y,x:cr.x,right:cr.right,h:cr.height,text:''};lines.push(line)}line.text+=ch;line.right=Math.max(line.right,cr.right)}for(const l of lines)if(l.text.trim())items.push({type:'text',x:l.x-origin.x,y:l.y-origin.y-2,w:l.right-l.x+3,h:l.h,text:l.text,size:parseFloat(s.fontSize),weight:parseFloat(s.fontWeight),color:color(s.color),lineHeight:parseFloat(s.lineHeight)||parseFloat(s.fontSize)*1.4,opacity:o,name:l.text.slice(0,24)});
    }}
   };walk(screen);return{name:'page-'+index,title:screen.dataset.screenLabel,background:bg,items};
  },{index,bg});result.screens.push(captured);
 }
 await page.goto('http://127.0.0.1:4312/tianlai-v2/app.html#music');return result;
}
