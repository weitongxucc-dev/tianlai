import {icon} from './icons.js';
export {icon};
export const esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
export const action=(name,label,ic,cls='',attrs='')=>`<button type="button" class="${cls||'icon-button'}" data-action="${name}" aria-label="${esc(label)}" ${attrs}>${ic?icon(ic):''}${cls.includes('text')?esc(label):''}</button>`;
export const round=(name,label,ic,attrs='')=>`<button type="button" class="round-action" data-action="${name}" ${attrs}><span>${icon(ic)}</span><span>${esc(label)}</span></button>`;
export const time=n=>`${String(Math.floor(n/60)).padStart(2,'0')}:${String(Math.floor(n%60)).padStart(2,'0')}`;
export const date=s=>new Date(s).toLocaleDateString('zh-CN',{month:'long',day:'numeric'});
export const status=()=>`<div class="status"><span>9:41</span><span class="camera"></span><div>${icon('signal')}${icon('wifi')}${icon('battery')}</div></div>`;
export function header(title,right='',back=true){return `<header class="flow-head ${back?'compact':''}">${back?action('back','返回','back'):''}<h1>${esc(title)}</h1><div>${right}</div></header>`}
export const heading=(title,control='')=>`<div class="section-heading"><h2>${esc(title)}</h2>${control}</div>`;
export const empty=(title,body,control='')=>`<div class="empty-view">${icon('journal')}<h2>${esc(title)}</h2><p>${esc(body)}</p>${control}</div>`;
export const row=(name,title,sub,ic='right',attrs='',cover='')=>`<button class="flow-row" data-action="${name}" ${attrs}>${cover?`<span class="row-cover">${cover}</span>`:''}<span><strong>${esc(title)}</strong>${sub?`<small>${esc(sub)}</small>`:''}</span>${icon(ic)}</button>`;
export const tag=text=>`<span class="soft-tag">${esc(text)}</span>`;
export const waveform=()=>`<div class="waveform static">${Array.from({length:21},(_,i)=>`<span style="height:${5+(i*17+11)%25}px"></span>`).join('')}</div>`;
