// Shared, seeded canvas illustrations. No dates, readings or personal data enter the drawing.
function paint(c,k){
 const W=390,H=253,z=3; c.width=W*z;c.height=H*z;
 const g=c.getContext('2d');g.scale(z,z)
 let seed=213377+k;const r=()=>((seed=Math.imul(1664525,seed)+1013904223>>>0)/4294967296);
 function grad(x,y,a,b,...colors){let l=g.createLinearGradient(x,y,a,b);colors.forEach((t,i)=>l.addColorStop(i/(colors.length-1),t));return l}
 function path(d,f,s,w=1){let p=new Path2D(d);if(f){g.fillStyle=f;g.fill(p)}if(s){g.strokeStyle=s;g.lineWidth=w;g.stroke(p)}}
 function line(x,y,a,b,s,w=1){g.strokeStyle=s;g.lineWidth=w;g.beginPath();g.moveTo(x,y);g.lineTo(a,b);g.stroke()}
 function circ(x,y,R,f){g.fillStyle=f;g.beginPath();g.arc(x,y,R,0,Math.PI*2);g.fill()}
 function rect(x,y,w,h,f){g.fillStyle=f;g.fillRect(x,y,w,h)}
 const step=k===1,dusk=k===2;
 const palette=[['#c0dff8','#e6f5fc','#fff2d9'],['#bde5f6','#e1f5fa','#fff6cd'],['#bdbde7','#eedced','#ffcdac']][k];
 rect(0,0,W,H,grad(0,0,0,168,...palette));
 let x0=dusk?289:287,y0=dusk?83:106;
 let glow=g.createRadialGradient(x0,y0,5,x0,y0,91);glow.addColorStop(0,dusk?'#fff4e5b0':'#fff9dc');glow.addColorStop(1,'#ffefc500');rect(0,0,W,H,glow)
 if(!step && !c.hasAttribute("data-orb"))circ(x0,y0,dusk?15:22,dusk?'#fff9e9':grad(0,85,0,128,'#fff2b7','#ffb36d'));
 for(let n=0;n<14;n++){let x=r()*430,y=60+r()*67;let a=25+r()*96;g.save();g.translate(x,y);g.scale(a/100,r()*.85+.3);path('M-80 1Q-55 0 -41 -3 Q-36 -4 -30 -3Q-20 -12 0 -6 Q4 -6 9 -4Q21 -6 27 -3 L75 0Q10 2 -80 1','#fffdf54b');g.restore()}
 if(dusk)for(let i=0;i<55;i++)circ(r()*390,r()*96,.25+r()*.68,'#ffffffad');
 function ridge(points,high,low,end,jag=1,tree=0){
  let h=[],d='M0 '+end;let n=0,off=0;
  for(let x=0;x<=W;x+=.5){
    while(n<points.length-2&&points[n+1][0]<x)n++;
    let [xa,ya]=points[n],[xb,yb]=points[n+1];off=off*.87+(r()-.5)*jag;
    let y=ya+(yb-ya)*(x-xa)/(xb-xa)+off;
    h.push(y);d+='L'+x+' '+y;
  }
  d+='L390 '+end+'Z';
  path(d,grad(0,Math.min(...points.map(p=>p[1])),0,end+5,high,low));
  if(tree)for(let n=0;n<h.length;n+=2){let y=h[n];if(y<end-1&&r()<.68)pine(n/2,y+.4,tree*(.04+r()**2),high)}
 }
 function pine(x,y,h,col){
  g.save();g.translate(x,y);g.scale(h/18,h/18);line(0,0,0,-17,col,.6)
  for(let a=-1;a<=1;a+=2){let d='M0 -18';for(let t=2;t<17;t+=2){let dx=a*(t*.19+r()*.89);d+='L'+dx+' '+(t-16)+'L'+dx*.37+' '+(t-17)}path(d+'L0 -1Z',col)}
  g.restore()
 }
 let a=[['#adcadb','#e9efea','#78abc4','#c9e0e6','#4488a7','#9fcbd6','#185b79','#5295aa'],['#a6c5c1','#f4eed0','#7da9b3','#dcedd8','#559384','#91c7a8','#205d5d','#62a77d'],['#bea8c1','#fee1cf','#a388ae','#ecd0d6','#836f9f','#ccbada','#504d7f','#887aaa']][k];
 ridge([[0,142],[45,141],[89,151],[161,122],[178,127],[211,110],[223,116],[243,106],[268,125],[309,136],[338,114],[375,109],[390,101]],a[0],a[1],161,1.45)
 ridge([[0,125],[42,133],[80,148],[130,136],[155,146],[184,147],[241,126],[255,129],[274,139],[300,144],[345,121],[359,121],[390,94]],a[2],a[3],165,1.2,2.1)
 ridge([[0,112],[33,139],[64,151],[92,158],[120,154],[143,155],[180,163],[234,165],[267,152],[286,154],[301,149],[335,144],[368,126],[390,122]],a[4],a[5],165,1.1,4)
 if(!step){
  rect(0,162,W,95,grad(0,162,0,240,dusk?'#f5c9bf':'#e4f4ed',dusk?'#c6b9d9':'#93c8df',dusk?'#e3deed':'#c4e5f3'));
  let l=g.createLinearGradient(177,0,355,0);l.addColorStop(0,'#ffeeca00');l.addColorStop(.65,'#ffecc698');l.addColorStop(1,'#ffecc600');rect(0,162,W,83,l);
  for(let n=0;n<1050;n++){let x=r()*W,y=163+72*r();let w=r()*(2+(y-155)*.18);line(x,y,x+w,y,r()<.5?'#fffcf442':dusk?'#96778723':'#488ea12b',.23+r()*.66)}
  for(let i=0;i<104;i++){let x=288+(r()-.5)*r()*62,y=163+r()*52;rect(x,y,r()*10,.45+r()*.6,'#ffffedd9')}
  ridge([[0,132],[23,145],[60,151],[79,161],[108,166],[140,172],[390,172]],a[6],a[7],171,.58,6)
  ridge([[0,173],[290,173],[316,167],[340,159],[372,155],[390,148]],a[6],a[7],172,.7,7)
  for(let j=0;j<26;j++){let x=r()*54;pine(x,165+r()*5,6+(1-x/67)*r()*36,a[6])}
  for(let j=0;j<15;j++)pine(369+r()*24,169,8+r()*29,a[6]);
  for(let i=0;i<240;i++){let x=r()*100,w=r()*13;rect(r()<.5?x:390-x,172+r()*(1-x/100)*18,w,.75,dusk?'#4d46784c':'#14547549')}
  // A sail and its broken reflection on the lake.
  g.save();g.translate(dusk?238:226,183);
  for(let j=0;j<27;j++){let x=r()*12-7,y=r()*14;rect(x,y,1+r()*4,.63,j%2?'#fffbf295':'#bb624451')}
  path('M-12 -3L12 -3L8 0L-8 0Z','#274456');line(1,-29,1,-3,'#63392b',.8);
  path('M0 -28Q-5 -12 -10 -5L0 -5Z',dusk?'#fffcdf':'#f17d42');path('M2 -23L10 -5H2Z','#fffef4');path('M1 -29L-6 -28L1 -26Z','#bb4c32');g.restore()
 }else{
  ridge([[0,127],[43,136],[124,159],[170,167],[229,162],[272,151],[330,135],[390,115]],'#4c8a76','#b2cf89',196,1,5)
  path('M0 142 Q35 142 118 167T390 149V253H0Z',grad(93,157,134,204,'#cede84','#669a59'))
  path('M0 192Q68 189 124 178T273 167Q333 168 390 144V253H0Z',grad(236,170,248,236,'#decd77','#85b678','#519780'))
  path('M196 166Q256 167 229 175Q143 186 179 196Q246 212 238 234H188Q198 214 159 200Q106 183 222 174Q253 168 196 166Z','#fff0bd')
  for(let n=0;n<900;n++){let x=r()*W,y=179+r()*53;if(x>125&&x<245)continue;line(x,y,x+r()*3,y-1-r()*3,r()<.27?'#ffefb9aa':'#315b452c',.7)}
  for(let n=0;n<33;n++){let x=r()*56+(n<17?0:338);pine(x,172+r()*23,9+r()*46,a[6])}
  if (!c.hasAttribute("data-orb")) {
  g.save();g.translate(284,97);line(-6,12,-3,23,'#664932',.6);line(6,12,3,23,'#664932',.6);rect(-3,22,6,4,'#9b4e32');
  path('M0 -20 C-17 -20 -23 -5 -13 7L-5 17H5L13 7C23 -5 17 -20 0 -20','#ee7048');
  path('M0 -20Q-18 -13 -4 17L-2 17Q-9 -10 0 -20 M0 -20Q18 -13 4 17L2 17Q9 -10 0 -20','#fff1c1');g.restore()
  }
 }
 for(let [x,y,s] of [[189,94,.84],[212,82,1.06],[230,88,.63]]){g.save();g.translate(x,y);g.scale(s,s);path('M-7 -3Q-2 -3 0 0Q1 -3 6 -5',null,a[6],1.05);g.restore()}
 // Fine pigment on the landscape only.
 const data=g.getImageData(0,0,c.width,c.height);
 for(let n=0;n<data.data.length;n+=4){let p=(r()-.5)*10;for(let j=0;j<3;j++)data.data[n+j]+=p}
 g.putImageData(data,0,0);
}
