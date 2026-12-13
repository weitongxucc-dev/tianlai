'use strict';

const q = selector => document.querySelector(selector);
const all = selector => Array.from(document.querySelectorAll(selector));
const put = (selector, text) => { q(selector).textContent = text; };

function choice(selector, onSelect, initial = 0) {
  const items = all(selector + ' button');
  function select(index) {
    items.forEach((item, i) => item.setAttribute('aria-pressed', i === index));
    onSelect(index);
  }
  items.forEach((item, i) => item.onclick = () => select(i));
  select(initial);
  return select;
}

const periods = [
  ['早上好。', '今天有两件待办，一场约会。', '今天的安排', [
    ['08:30', '沿河走一小段', '本机待办', '出门前记得带围巾'],
    ['14:00', '和小桐去看画展', '只读日历', '市美术馆 · 南门见'],
    ['20:30', '给今天留一段声音', '本机待办', '录下小桐说的那句话']
  ]],
  ['午后好。', '还有半小时，出发去看画吧。', '接下来', [
    ['14:00', '和小桐去看画展', '只读日历', '市美术馆 · 南门见'],
    ['20:30', '给今天留一段声音', '本机待办', '录下小桐说的那句话']
  ]],
  ['晚上好。', '今天走了 8,200 步。', '今天的回顾', [
    ['08:30', '沿河走一小段', '已完成', '本机待办 · 09:12 完成'],
    ['16:10', '画展里的那片蓝', '手札', '小桐说，那是河流睡着的颜色。'],
    ['20:30', '给今天留一段声音', '本机待办', '录下小桐说的那句话']
  ]]
];
choice('#period', i => {
  paint(q('#sun'), i);
  const [greeting, note, title, events] = periods[i];
  put('.greet', greeting);
  put('#day small', note);
  put('#today h3', title);
  const rows = events.map(([clock, name, source, detail]) => {
    const row = document.createElement('button');
    row.className = 'event';
    const time = document.createElement('time');
    time.textContent = clock;
    const text = document.createElement('span');
    const caption = document.createElement('small');
    text.append(name, caption);
    row.append(time, text);
    row.setOpen = open => {
      row.setAttribute('aria-expanded', open);
      caption.textContent = open ? source + ' · ' + detail : source;
    };
    row.setOpen(false);
    row.onclick = () => {
      const expand = row.getAttribute('aria-expanded') !== 'true';
      rows.forEach(item => item.setOpen(item === row && expand));
    };
    return row;
  });
  q('#events').replaceChildren(...rows);
});

function timestamp(seconds) {
  const pad = n => String(n).padStart(2, '0');
  return pad(Math.floor(seconds / 60)) + ':' + pad(seconds % 60);
}
function secondsOf(button) {
  const [minutes, seconds] = (button.querySelector('time') || button).textContent.split(':');
  return Number(minutes) * 60 + Number(seconds);
}
function describeTime(input) {
  const seconds = input.valueAsNumber;
  input.setAttribute('aria-valuetext', Math.floor(seconds / 60) + ' 分 ' + seconds % 60 + ' 秒');
}
const bars = Array.from({length: 78}, (_, i) => {
  const bar = document.createElementNS('http://www.w3.org/2000/svg', 'rect');
  const height = 6 + Math.abs(Math.sin(i * .24) * Math.cos(i * .65) * 78);
  Object.entries({x:i * 5 + 1, y:47 - height / 2, width:3, height, rx:1.5})
    .forEach(([key, value]) => bar.setAttribute(key, value));
  q('#wave').append(bar);
  return bar;
});
const position = q('#wpos');
const sentences = all('.transcript button');
function locate(t) {
  position.value = t;
  describeTime(position);
  const ratio = t / Number(position.max);
  q('#needle').style.left = 'calc(' + ratio * 100 + '% - ' + ratio * 2 + 'px)';
  put('#elapsed', timestamp(t) + ' / ' + timestamp(position.max));
  bars.forEach((bar, i) => bar.setAttribute('fill', i < ratio * bars.length ? '#176bb5' : '#98bfd8'));
  const current = sentences.filter(item => secondsOf(item) <= t).pop();
  sentences.forEach(item => item.setAttribute('aria-pressed', item === current));
}
sentences.forEach(item => item.onclick = () => locate(secondsOf(item)));
position.oninput = () => locate(position.valueAsNumber);
q('#rewind').onclick = () => locate(0);
position.oninput();

const evidence = [
  ['手札 · 12 月 12 日', '风从桥的那头来', '“我最喜欢傍晚这一段沿河的路。今天沿着河，一直走到旧桥那儿。”'],
  ['原音 · 12 月 8 日', '厨房的声音', '“我习惯顺手把这些小事录下来，连锅里的咕嘟声也一起。”'],
  ['歌曲记录 · 12 月 1 日', '潮汐来信', '“每个冬天我都会选一首歌留着，今年就选这一首吧。”']
];
choice('#lines', i => {
  const [date, title, excerpt] = evidence[i];
  put('#proof small', date);
  put('#proof h3', title);
  put('#proof p', excerpt);
});

const ages = [
  ['第一次踩水花', '4 月 6 日 · 一双黄雨靴，追着小水洼跑。', '#bde7eb'],
  ['口袋里的春天', '3 月 21 日 · 带回家三朵落花，一片小叶子。', '#f8e3c9'],
  ['把海装进画纸里', '7 月 18 日 · 一整盒彩笔，蓝色最先用完。', '#bcd4fa'],
  ['第一次自己掌镜', '10 月 2 日 · 镜头里是我们俩长长的影子。', '#e0c2eb']
];
const setAge = choice('#ages', i => {
  const [title, caption, color] = ages[i];
  put('#agecopy h3', title);
  put('#agecopy p', caption);
  q('#plate').style.background = 'linear-gradient(125deg,' + color + ',#f4e1ed,#96b6e1)';
  q('#plate img').style.left = (44 + 4 * i) + '%';
}, 2);
const rail = q('#ages');
let pointer = null;
function previewAge(event) {
  const rect = rail.getBoundingClientRect();
  const count = rail.children.length;
  setAge(Math.max(0, Math.min(count - 1, Math.floor((event.clientX - rect.left) * count / rect.width))));
}
rail.onpointerdown = event => {
  if (!event.isPrimary || event.button !== 0) return;
  pointer = event.pointerId;
  rail.setPointerCapture(pointer);
};
rail.onpointermove = event => { if (event.pointerId === pointer) previewAge(event); };
rail.onpointerup = event => { if (event.pointerId === pointer) previewAge(event); };
rail.onlostpointercapture = () => { pointer = null; };

const progress = q('#spos');
progress.oninput = () => {
  describeTime(progress);
  progress.style.setProperty('--played', progress.valueAsNumber / Number(progress.max) * 100 + '%');
  put('#clock', timestamp(progress.valueAsNumber) + ' / ' + timestamp(progress.max));
};
progress.oninput();
const thoughts = ['前奏一响，像有人推开了窗。', '这一段，正好走到河边。', '最后一声浪，留给下个冬天。'];
choice('#mark', i => {
  const t = secondsOf(all('#mark button')[i]);
  put('#thought', thoughts[i]);
  q('#jump').setAttribute('aria-label', '回到这里 ' + timestamp(t));
  q('#jump').onclick = () => {
    progress.value = t;
    progress.oninput();
  };
}, 1);

const dialog = q('#tools dialog');
function showAccess(stopped) {
  put('#scope', stopped ? '已停止向陪伴提供日历内容。' : '只在本机整理今天的安排。不会修改日程，也不发送给模型。');
  put('#usage', stopped ? '示例摘录已隐藏。' : '今天 07:45 · 陪伴首页显示了“14:00 和小桐去看画展”。');
  put('#auth small', stopped ? '应用内已停用 · 系统权限不变' : '应用内已允许使用');
  put('#stop', stopped ? '重置演示' : '停止使用');
  q('#stop').classList.toggle('reset', stopped);
  q('#stop').onclick = () => {
    if (stopped) return showAccess(false);
    dialog.returnValue = '';
    dialog.showModal();
  };
}
dialog.onclose = () => { if (dialog.returnValue === 'stop') showAccess(true); };
showAccess(false);
