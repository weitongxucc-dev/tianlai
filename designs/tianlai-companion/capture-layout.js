async page => {
 await page.setViewportSize({width:1440,height:1150}); await page.reload();
 const data=await page.evaluate(()=>{
  const color=s=>{let m=s.match(/rgba?\(([^)]+)\)/);if(!m)return null;let v=m[1].split(',').map(Number);return {r:v[0]/255,g:v[1]/255,b:v[2]/255,a:v.length>3?v[3]:1}};
  const screens=[...document.querySelectorAll('.device')].map((device,i)=>{
   const origin=device.getBoundingClientRect(),items=[];
   const walk=(el,opacity=1)=>{const s=getComputedStyle(el),r=el.getBoundingClientRect();if(s.display==='none'||s.visibility==='hidden'||r.width===0||r.height===0)return;
    const o=opacity*Number(s.opacity);const xy={x:r.x-origin.x,y:r.y-origin.y,w:r.width,h:r.height};
    if(el.tagName.toLowerCase()==='svg'){let svg=el.outerHTML.replace(/currentColor/g,s.color);items.push({type:'svg',...xy,svg,opacity:o,name:el.closest('button')?.getAttribute('aria-label')||'图标'});return}
    const bg=color(s.backgroundColor),colors=[...s.backgroundImage.matchAll(/rgba?\([^)]+\)/g)].map(m=>color(m[0]));
    if((bg&&bg.a>0)||colors.length||parseFloat(s.borderTopWidth)>0){items.push({type:'box',...xy,bg,colors,radius:s.borderTopLeftRadius.includes("%")?Math.min(r.width,r.height)*parseFloat(s.borderTopLeftRadius)/100:parseFloat(s.borderTopLeftRadius)||0,border:color(s.borderTopColor),borderWidth:parseFloat(s.borderTopWidth),topOnly:parseFloat(s.borderBottomWidth)===0,opacity:o,name:el.className||el.tagName,shadow:s.boxShadow});}
    if(el.tagName==='TEXTAREA'){items.push({type:'text',...xy,text:el.value,size:parseFloat(s.fontSize),weight:parseFloat(s.fontWeight),color:color(s.color),lineHeight:parseFloat(s.lineHeight),opacity:o,name:'可编辑记录正文'});return}
    for(const child of el.childNodes){if(child.nodeType===1)walk(child,o);else if(child.nodeType===3&&child.textContent.trim()){
      const text=child.textContent,range=document.createRange(),lines=[];let at=0;
      for(const ch of text){let start=at;at+=ch.length;range.setStart(child,start);range.setEnd(child,at);const cr=range.getBoundingClientRect();if(!cr.width&&!cr.height)continue;let line=lines.find(l=>Math.abs(l.y-cr.y)<2);if(!line){line={y:cr.y,x:cr.x,right:cr.right,h:cr.height,text:''};lines.push(line)}line.text+=ch;line.right=Math.max(line.right,cr.right)}
      for(const l of lines)if(l.text.trim())items.push({type:'text',x:l.x-origin.x,y:l.y-origin.y-2,w:l.right-l.x+3,h:l.h,text:l.text,size:parseFloat(s.fontSize),weight:parseFloat(s.fontWeight),color:color(s.color),lineHeight:parseFloat(s.lineHeight)||parseFloat(s.fontSize)*1.4,opacity:o,name:l.text.slice(0,24)})
    }}
   };walk(device.querySelector('.screen'));return{title:['陪伴首页','语音交流','留下记录'][i],width:390,height:844,items};
  });return screens;
 });return data;
}
