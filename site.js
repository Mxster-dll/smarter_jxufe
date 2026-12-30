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
