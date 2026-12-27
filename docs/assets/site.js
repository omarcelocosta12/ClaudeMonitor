// The page spends itself like a limit: each section starts at the level in data-from, and the install section resets it.
const root = document.documentElement, out = document.querySelector('[data-left]');
const stops = [...document.querySelectorAll('[data-from]')];
let queued = false;
function update() {
  queued = false;
  const line = innerHeight * 0.5;
  let i = 0;
  stops.forEach((s, n) => { if (s.getBoundingClientRect().top <= line) i = n; });
  const box = stops[i].getBoundingClientRect(), from = +stops[i].dataset.from, next = stops[i + 1];
  const start = i === 0 ? innerHeight * 0.5 : line;
  const p = Math.min(1, Math.max(0, (start - box.top - (i === 0 ? start : 0)) / (box.height - (i === 0 ? start : 0))));
  // The last stretch before the reset runs to zero.
  const to = !next ? from : +next.dataset.from > from ? 0 : +next.dataset.from;
  const left = Math.round(from + (to - from) * p);
  root.style.setProperty('--left', left);
  out.textContent = left + '%';
}
addEventListener('scroll', () => { if (!queued) { queued = true; requestAnimationFrame(update); } }, { passive: true });
addEventListener('resize', update);
update();

const copy = document.querySelector('[data-copy]');
if (navigator.clipboard) {
  copy.hidden = false;
  copy.addEventListener('click', async () => {
    try { await navigator.clipboard.writeText(document.getElementById(copy.dataset.copy).textContent); copy.textContent = 'Copied'; }
    catch { copy.textContent = 'Select and copy'; }
    setTimeout(() => { copy.textContent = 'Copy'; }, 2000);
  });
}
