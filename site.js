const theme = document.querySelector('#theme');
const choices = document.querySelectorAll('.choices button');

function setTheme(night) {
  document.documentElement.classList.toggle('night', night);
  theme.title = night ? '切换到日景' : '切换到夜景';
  theme.setAttribute('aria-label', theme.title);
  theme.querySelector('use').setAttribute('href', night ? '#sun' : '#moon');
  document.querySelector('meta[name="theme-color"]').content = night ? '#172f58' : '#e1f4ff';
  window.dispatchEvent(new Event('skychange'));
}

theme.hidden = false;
try { setTheme(localStorage.getItem('campus-theme') === 'night'); } catch { setTheme(false); }
theme.addEventListener('click', () => {
  const night = !document.documentElement.classList.contains('night');
  setTheme(night);
  try { localStorage.setItem('campus-theme', night ? 'night' : 'day'); } catch { /* Optional preference */ }
});

for (const choice of choices) {
  choice.addEventListener('click', () => {
    for (const option of choices) {
      const active = option === choice;
      option.setAttribute('aria-pressed', String(active));
      document.getElementById(option.getAttribute('aria-controls')).hidden = !active;
    }
  });
}

const filters = document.querySelectorAll('[data-filter]');
const services = [...document.querySelectorAll('[data-service]')];
const search = document.getElementById('feature-search');
const count = document.getElementById('feature-count');
let category = 'all';

function filterServices() {
  const query = search.value.trim().toLowerCase();
  const terms = query.split(/\s+/);
  document.getElementById('clear-search').hidden = !query && category === 'all';
  const exact = services.find(card => card.querySelector('h3').textContent.toLowerCase() === query);
  const grid = document.querySelector('.service-grid');
  if (exact !== grid.firstElementChild && (exact || grid.firstElementChild !== services[0])) {
    grid.append(...services);
    if (exact) grid.prepend(exact);
  }
  let shown = 0;
  for (const card of services) {
    const inGroup = category === 'all' || card.dataset.category === category;
    const matches = terms.every(term => card.textContent.toLowerCase().includes(term));
    card.hidden = !inGroup || !matches;
    if (!card.hidden) shown++;
  }
  for (const button of filters) {
    button.setAttribute('aria-pressed', String(category === button.dataset.filter));
  }
  count.textContent = shown === services.length
    ? '正在展示全部 ' + shown + ' 项功能'
    : '找到 ' + shown + ' 项功能 · 共 ' + services.length + ' 项';
  document.getElementById('no-features').hidden = shown > 0;
}

function showResults(term = '') {
  category = 'all';
  search.value = term;
  filterServices();
}

for (const button of filters) {
  button.addEventListener('click', () => {
    category = button.dataset.filter;
    filterServices();
  });
}
for (const link of document.querySelectorAll('a[href="#features"]')) {
  link.addEventListener('click', () => showResults(link.dataset.find));
}
document.getElementById('clear-search').addEventListener('click', () => showResults());
document.getElementById('reset-filters').addEventListener('click', () => {
  showResults();
  search.focus();
});
search.addEventListener('input', filterServices);
document.addEventListener('keydown', event => {
  if (event.key === '/' && !event.ctrlKey && !event.metaKey && !event.altKey &&
      !event.target.closest('input,textarea,[contenteditable]')) {
    event.preventDefault();
    search.focus();
    search.select();
  }
});
document.querySelector('.catalog-controls').hidden = false;
filterServices();

const demo = document.getElementById('grade-demo');
function updateGrade() {
  const usual = document.getElementById('usual-score').valueAsNumber;
  const weight = document.getElementById('usual-weight').valueAsNumber;
  const target = document.getElementById('target-score').valueAsNumber;
  document.getElementById('usual-value').value = usual;
  document.getElementById('weight-value').value = weight + '%';
  document.getElementById('target-value').value = target;
  // Round the minimum up to the next hundredth so it always meets the target.
  const needed = Math.ceil((target * 100 - usual * weight) * 100 / (100 - weight)) / 100;
  const result = document.getElementById('final-needed');
  const hint = document.getElementById('grade-hint');
  result.textContent = Math.max(0, needed).toFixed(2) + ' 分';
  hint.textContent = needed > 100 ? '超过满分 100，按当前权重无法达标'
    : needed <= 0 ? '平时分折算已达目标，仍需核对考试要求'
    : '按期末占比 ' + (100 - weight) + '% 计算';
}
demo.addEventListener('input', updateGrade);
updateGrade();

const topLink = document.querySelector('.to-top');
const sections = [...document.querySelectorAll('.section-nav a')];
function updateNavigation() {
  topLink.hidden = window.scrollY < window.innerHeight;
  const current = sections.filter(a => document.querySelector(a.hash).getBoundingClientRect().top <= 110).pop();
  for (const link of sections) {
    if (link === current) link.setAttribute('aria-current', 'location');
    else link.removeAttribute('aria-current');
  }
}
window.addEventListener('scroll', updateNavigation, {passive: true});
window.addEventListener('resize', updateNavigation);
updateNavigation();
