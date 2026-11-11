async page => {
 await page.setViewportSize({width:1440,height:1100});await page.goto('http://127.0.0.1:4311/tianlai-v2/');await page.evaluate(()=>document.fonts.ready);
 const root='/Volumes/Dujiangyan-VM/雁阵音乐播放器/designs/tianlai-v2/';
 const assets={};
 for(const name of ['music','agent','journal']){
  const screen=page.locator('[data-screen='+name+']');
  await screen.evaluate(s=>{for(const e of s.children)e.style.visibility='hidden'});
  assets['background-'+name]=(await screen.screenshot({path:root+'assets/background-'+name+'.png',animations:'disabled'})).toString('base64');
  await screen.evaluate(s=>{for(const e of s.children)e.style.visibility=''});
 }
 assets.vinyl=(await page.locator('.vinyl').screenshot({path:root+'assets/vinyl.png',animations:'disabled'})).toString('base64');
 const imgs=page.locator('.screen img');for(let i=0;i<await imgs.count();i++){
  const im=imgs.nth(i);if(await im.isVisible()&&!(await im.evaluate(el=>!!el.closest('.vinyl')))){
   await page.locator('.photo-caption,.photo-arrow').evaluateAll(es=>es.forEach(e=>e.style.visibility='hidden'));
   const key='image-'+i;await im.evaluate((e,k)=>e.dataset.exportImage=k,key);assets[key]=(await im.screenshot({path:root+'assets/'+key+'.png',animations:'disabled'})).toString('base64');
   await page.locator('.photo-caption,.photo-arrow').evaluateAll(es=>es.forEach(e=>e.style.visibility=''));
  }
 }
 const screens=await page.evaluate(()=>{
  const color=s=>{const m=s.match(/rgba?\(([^)]+)\)/);if(!m)return null;const v=m[1].split(',').map(Number);return{r:v[0]/255,g:v[1]/255,b:v[2]/255,a:v.length>3?v[3]:1}};
  return [...document.querySelectorAll('.screen')].map(screen=>{
   const origin=screen.getBoundingClientRect(),items=[];
   const walk=(el,opacity=1)=>{
    const s=getComputedStyle(el),r=el.getBoundingClientRect();if(s.display==='none'||s.visibility==='hidden'||!r.width||!r.height||Number(s.opacity)===0)return;
    const xy={x:r.x-origin.x,y:r.y-origin.y,w:r.width,h:r.height};if(xy.y>=844||xy.y+xy.h<=0)return;
    const o=opacity*Number(s.opacity),radius=s.borderTopLeftRadius.includes('%')?Math.min(r.width,r.height)*parseFloat(s.borderTopLeftRadius)/100:parseFloat(s.borderTopLeftRadius)||0;
    if(el.classList.contains('disc-shadow'))return;
    if(el.classList.contains('vinyl')){items.push({type:'image',...xy,key:'vinyl',radius:140,opacity:o,name:'唱片材质 · 位图'});return}
    if(el.tagName.toLowerCase()==='svg'){items.push({type:'svg',...xy,svg:el.outerHTML.replace('<svg ',`<svg fill="${s.fill}" stroke="${s.stroke}" stroke-width="${s.strokeWidth}" stroke-linecap="${s.strokeLinecap}" stroke-linejoin="${s.strokeLinejoin}" `).replace(/currentColor/g,s.color),opacity:o,name:el.closest('button')?.getAttribute('aria-label')||'图标'});return}
    if(el.dataset.exportImage){items.push({type:'image',...xy,key:el.dataset.exportImage,radius,opacity:o,name:'摄影 · 位图'});return}
    const bg=color(s.backgroundColor),borderSide=['Top','Right','Bottom','Left'].find(x=>parseFloat(s['border'+x+'Width'])>0);let bw=borderSide?parseFloat(s['border'+borderSide+'Width']):0;
    if(el!==screen&&((bg&&bg.a>0)||bw)){items.push({type:'box',...xy,bg,radius,border:bw?color(s['border'+borderSide+'Color']):null,borderWidth:bw,borderSide:parseFloat(s.borderTopWidth)===parseFloat(s.borderBottomWidth)?'all':borderSide,opacity:o,name:typeof el.className==='string'?el.className:el.tagName});}
    if(el.tagName==='INPUT'){
     if(el.type==='range'){items.push({type:'seek',...xy,value:Number(el.value)/Number(el.max),opacity:o});return}
     items.push({type:'text',x:xy.x+parseFloat(s.paddingLeft),y:xy.y+Math.max(0,(xy.h-parseFloat(s.fontSize)*1.4)/2)-2,w:xy.w,h:xy.h,text:el.value||el.placeholder,size:parseFloat(s.fontSize),weight:400,color:color('#000')||{r:.46,g:.53,b:.62,a:1},lineHeight:parseFloat(s.fontSize)*1.4,opacity:o,name:'输入提示'});return;
    }
    for(const child of el.childNodes){if(child.nodeType===1)walk(child,o);else if(child.nodeType===3&&child.textContent.trim()){
      const range=document.createRange(),lines=[];let at=0;
      for(const ch of child.textContent){const start=at;at+=ch.length;range.setStart(child,start);range.setEnd(child,at);const cr=range.getBoundingClientRect();if(!cr.width&&!cr.height)continue;let line=lines.find(l=>Math.abs(l.y-cr.y)<2);if(!line){line={y:cr.y,x:cr.x,right:cr.right,h:cr.height,text:''};lines.push(line)}line.text+=ch;line.right=Math.max(line.right,cr.right)}
      for(const l of lines)if(l.text.trim())items.push({type:'text',x:l.x-origin.x,y:l.y-origin.y-2,w:l.right-l.x+3,h:l.h,text:l.text,size:parseFloat(s.fontSize),weight:parseFloat(s.fontWeight),color:color(s.color),lineHeight:parseFloat(s.lineHeight)||parseFloat(s.fontSize)*1.4,opacity:o,name:l.text.slice(0,24)})
    }}
   };walk(screen);return{name:screen.dataset.screen,title:{music:'音乐 · 正在播放',agent:'陪伴 · 当下的话题',journal:'记录 · 继续记'}[screen.dataset.screen],items};
  });
 });return{screens,assets};
}
