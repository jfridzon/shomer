import { mark, animateMark } from './shared/logo.js';

document.getElementById('brandmark').innerHTML = mark(22);

// the mark starts open and closes once, quietly
const hero = document.getElementById('heromark');
hero.innerHTML = mark(84, { open: true, animated: true });
setTimeout(() => animateMark(hero.querySelector('svg'), true, { sound: false }), 700);

// on a phone, the demo to try is the phone app
if (matchMedia('(max-width: 640px)').matches) document.querySelector('.cta a[href="app/?demo"]')?.setAttribute('href', 'phone/?demo');

// sections arrive as they scroll in
const io = new IntersectionObserver(es => es.forEach(e => { if (e.isIntersecting) { e.target.classList.add('in'); io.unobserve(e.target); } }), { rootMargin: '0px 0px -8% 0px' });
document.querySelectorAll('.reveal').forEach(el => io.observe(el));

// copy buttons on the install commands
document.querySelectorAll('pre').forEach(pre => {
  const b = document.createElement('button');
  b.className = 'copy-btn'; b.type = 'button'; b.textContent = 'Copy';
  b.onclick = async () => {
    try { await navigator.clipboard.writeText(pre.querySelector('code').textContent); b.textContent = 'Copied'; }
    catch { b.textContent = 'Select and copy'; }
    setTimeout(() => (b.textContent = 'Copy'), 1600);
  };
  pre.appendChild(b);
});
