import { groups, scenes, imagePath, highlight } from './tour.js';

const root = document.documentElement;
const byId = id => document.getElementById(id);
const header = document.querySelector('header');
const product = byId('product');
const sectionLinks = header.querySelectorAll('.sections a, .download');
const nav = byId('features');
const capture = byId('capture');
const marker = document.querySelector('.phone .mark');
const dialog = document.querySelector('dialog');
const detail = dialog.querySelector('img');
const themeButtons = document.querySelectorAll('button[data-theme]');
const systemTheme = matchMedia('(prefers-color-scheme: dark)');
const labels = [...document.querySelectorAll('[data-en]')].map(el =>
  [el, [el.getAttribute('aria-label'), el.dataset.en]]);
const pad = n => String(n).padStart(2, '0');
let language = 0;
let theme = systemTheme.matches ? 'dark' : 'light';
let manualTheme = false;
let current = 0;
let selected = -1;
let activeSection;
let resetCopy;
const text = pair => pair[language];

try {
  language = Number(localStorage.getItem('dsh-harmony-lang') === 'en');
  const saved = localStorage.getItem('dsh-harmony-theme');
  if (saved === 'dark' || saved === 'light') {
    theme = saved;
    manualTheme = true;
  }
} catch { /* Preferences are optional in private browsing. */ }

function save(key, value) {
  try { localStorage.setItem('dsh-harmony-' + key, value); } catch { /* Session only. */ }
}

const menu = scenes.map((scene, index) => {
  if (scene.group !== scenes[index - 1]?.group) {
    const heading = document.createElement('div');
    heading.className = 'group';
    nav.append(heading);
  }
  const button = document.createElement('button');
  const number = document.createElement('small');
  number.textContent = pad(index + 1);
  button.append(number, document.createElement('span'));
  button.onclick = () => navigate(index);
  nav.append(button);
  return button;
});

const targetButtons = scenes[0].targets.map((_, index) => {
  const button = document.createElement('button');
  button.className = 'row';
  button.setAttribute('aria-controls', 'capture hint');
  button.onclick = () => {
    select(selected === index ? -1 : index);
    if (selected >= 0) marker.scrollIntoView({ block: 'nearest' });
  };
  byId('targets').append(button);
  return button;
});

function select(index) {
  selected = index;
  const scene = scenes[current];
  targetButtons.forEach((button, i) => {
    button.setAttribute('aria-pressed', String(i === selected));
  });
  const rect = selected < 0 ? null : highlight(scene, selected, theme);
  for (const box of document.querySelectorAll('.mark')) {
    box.hidden = !rect;
    if (rect) {
      for (const [key, value] of Object.entries(rect)) box.style[key] = value * 100 + '%';
    }
  }
  byId('hint').textContent = selected < 0
    ? text(['点按截图可放大查看。', 'Select the screenshot for a closer look.'])
    : text(scene.targets[selected].note);
}

function showImage() {
  const scene = scenes[current];
  root.dataset.theme = theme;
  for (const button of themeButtons) {
    button.setAttribute('aria-pressed', String(button.dataset.theme === theme));
  }
  const path = imagePath(scene, theme);
  if (capture.getAttribute('src') !== path) capture.src = path;
  capture.alt = text(scene.title) + ' · ' + text(theme === 'dark' ? ['深色','Dark'] : ['浅色','Light']);
  if (dialog.open) {
    detail.src = capture.src;
    detail.alt = capture.alt;
  }
  select(selected);
}

function renderScene() {
  const scene = scenes[current];
  const active = menu[current];
  menu.forEach((button, i) => button.setAttribute('aria-current', String(i === current)));
  if (nav.scrollWidth > nav.clientWidth) {
    const x = active.getBoundingClientRect().left - nav.getBoundingClientRect().left;
    nav.scrollLeft += x - (nav.clientWidth - active.offsetWidth) / 2;
  }
  byId('step').textContent = pad(current + 1) + ' / ' + scenes.length + '　' + text(groups[scene.group]);
  byId('title').textContent = text(scene.title);
  byId('description').textContent = text(scene.description);
  targetButtons.forEach((button, i) => { button.textContent = text(scene.targets[i].name); });
  byId('prev').disabled = current === 0;
  byId('next-label').textContent = current === scenes.length - 1
    ? text(['回到开头', 'Start over']) : text(['下一页', 'Next']);
  showImage();
}

function navigate(index) {
  current = index;
  selected = -1;
  renderScene();
  const top = byId('title').getBoundingClientRect().top;
  if (top < header.offsetHeight || top > window.innerHeight / 2) {
    menu[current].focus({ preventScroll: true });
    product.scrollIntoView({ block: 'start' });
  }
}

function visibleSection() {
  const edge = header.offsetHeight + 2;
  const atEnd = window.scrollY > 0 && window.scrollY + window.innerHeight >= root.scrollHeight - 1;
  if (atEnd || byId('start').getBoundingClientRect().top <= edge) return '#start';
  return product.getBoundingClientRect().top <= edge ? '#product' : '#top';
}

function updateSection() {
  const section = visibleSection();
  if (section === activeSection) return;
  activeSection = section;
  for (const link of sectionLinks) {
    if (link.hash === section) link.setAttribute('aria-current', 'location');
    else link.removeAttribute('aria-current');
  }
}

function translate() {
  root.dataset.lang = language ? 'en' : 'zh';
  root.lang = language ? 'en' : 'zh-CN';
  document.title = 'DSH Harmony · ' + document.querySelector('.tagline .' + root.dataset.lang).textContent;
  byId('language').setAttribute('aria-label', text(['English', '简体中文']));
  for (const [el, names] of labels) el.setAttribute('aria-label', text(names));
  nav.querySelectorAll('.group').forEach((el, i) => { el.textContent = text(groups[i]); });
  menu.forEach((button, i) => { button.lastChild.textContent = text(scenes[i].title); });
  resetCopyLabel();
  renderScene();
  updateSection();
}

byId('language').onclick = () => {
  language = 1 - language;
  translate();
  save('lang', root.dataset.lang);
};
for (const button of themeButtons) {
  button.onclick = () => {
    manualTheme = true;
    theme = button.dataset.theme;
    save('theme', theme);
    showImage();
  };
}
systemTheme.onchange = event => {
  if (manualTheme) return;
  theme = event.matches ? 'dark' : 'light';
  showImage();
};

const zoom = document.querySelector('.zoom');
zoom.onclick = () => {
  detail.src = capture.src;
  detail.alt = capture.alt;
  dialog.showModal();
  if (selected >= 0) dialog.querySelector('.mark').scrollIntoView({ block: 'center' });
  else dialog.querySelector('.image-scroll').scrollTop = 0;
};
document.querySelector('.phone').onclick = () => zoom.click();
document.querySelector('.close').onclick = () => dialog.close();
dialog.onclick = event => { if (event.target === dialog) dialog.close(); };

byId('prev').onclick = () => navigate(current - 1);
byId('next').onclick = () => navigate((current + 1) % scenes.length);
document.addEventListener('keydown', event => {
  if (dialog.open || event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;
  if (!['Escape', 'ArrowLeft', 'ArrowRight'].includes(event.key)) return;
  if (visibleSection() !== '#product') {
    const focused = document.activeElement;
    if (focused === product || !product.contains(focused)) return;
    const rect = focused.getBoundingClientRect();
    if (rect.bottom <= header.offsetHeight || rect.top >= window.innerHeight) return;
  }
  if (event.key === 'Escape') return select(-1);
  event.preventDefault();
  const focusMenu = nav.contains(document.activeElement);
  const index = current + (event.key === 'ArrowRight' ? 1 : -1);
  if (index < 0 || index >= scenes.length) return;
  navigate(index);
  if (focusMenu) menu[index].focus({ preventScroll: true });
});

function resetCopyLabel() {
  clearTimeout(resetCopy);
  byId('copy').textContent = text(['复制', 'Copy']);
}
byId('copy').onclick = async () => {
  const code = document.querySelector('.command code');
  try {
    await navigator.clipboard.writeText(code.textContent);
    byId('copy').textContent = text(['已复制', 'Copied']);
  } catch {
    const range = document.createRange();
    range.selectNodeContents(code);
    const selection = window.getSelection();
    selection.removeAllRanges();
    selection.addRange(range);
    byId('copy').textContent = text(['请手动复制', 'Copy manually']);
  }
  clearTimeout(resetCopy);
  resetCopy = setTimeout(resetCopyLabel, 2400);
};

root.classList.add('ready');
translate();
window.addEventListener('scroll', updateSection, { passive: true });
window.addEventListener('resize', updateSection);
