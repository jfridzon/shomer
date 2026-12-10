// The Shomer mark: a lock whose body is the Hebrew letter shin. Exact v2 optically balanced 1024x1024
// geometry from brand-assets, parametric shackle supporting both vertical lift (left leg anchored)
// and mechanical pivot around left leg, localStorage preferences, and Web Audio mechanical lock presets.

const BODY_D = 'M 319.00 489.50 L 360.00 489.50 Q 373.00 489.50 373.00 502.50 L 373.00 678.50 A 21.00 21.00 0 0 0 394.00 699.50 L 638.00 699.50 A 15.00 15.00 0 0 0 653.00 684.50 L 653.00 502.50 Q 653.00 489.50 666.00 489.50 L 713.00 489.50 Q 726.00 489.50 726.00 502.50 L 726.00 681.50 A 88.00 88.00 0 0 1 638.00 769.50 L 394.00 769.50 A 88.00 88.00 0 0 1 306.00 681.50 L 306.00 502.50 Q 306.00 489.50 319.00 489.50 Z M 370.00 632.30 C 432.13 630.13 469.49 606.04 473.76 565.38 A 47.50 47.50 0 1 1 566.18 585.03 C 551.78 629.33 465.46 666.77 370.00 670.10 Z';

const STILL_VB = '290 245 452 542';
const ANIM_VB = '290 140 452 647';
const STILL_RATIO = 452 / 542;
const ANIM_RATIO = 452 / 647;

const LIFT_OPEN = -105;
const PIVOT = [396.0, 444.50];
const PIVOT_OPEN = { pop: 10, angle: -26 };

const fmt = n => n.toFixed(2);

/**
 * Parametric shackle path in v2 1024x1024 coordinates.
 * `lift` shifts the arch and right leg vertically (0 = closed, -105 = open) while keeping
 * the left leg anchored down to y = 464.50.
 */
export function shackleD(lift = 0) {
  const ya = fmt(412.50 + lift);
  const yrc = fmt(452.50 + lift);
  const yrb = fmt(464.50 + lift);
  return `M 366.00 452.50 L 366.00 ${ya} A 150.00 150.00 0 0 1 666.00 ${ya} L 666.00 ${yrc} Q 666.00 ${yrb} 654.00 ${yrb} L 618.00 ${yrb} Q 606.00 ${yrb} 606.00 ${yrc} L 606.00 ${ya} A 90.00 90.00 0 0 0 426.00 ${ya} L 426.00 452.50 Q 426.00 464.50 414.00 464.50 L 378.00 464.50 Q 366.00 464.50 366.00 452.50 Z`;
}

export const MK = {
  vb: ANIM_VB,
  stillVb: STILL_VB,
  d: BODY_D,
  sk: shackleD(0),
  ratio: ANIM_RATIO,
  stillRatio: STILL_RATIO,
  lift: LIFT_OPEN,
  pop: PIVOT_OPEN.pop,
  angle: PIVOT_OPEN.angle,
  pivot: PIVOT,
};

export const ANIM_MODES = {
  lift: 'Vertical lift',
  pivot: 'Mechanical pivot',
};

export const SOUND_PRESETS = {
  brass: 'Brass Padlock',
  precision: 'Precision Latch',
  vault: 'Heavy Vault',
  crisp: 'Crisp Snap',
  off: 'Off',
};

const ANIM_KEY = 'shomer.animStyle';
const SOUND_KEY = 'shomer.soundStyle';
let memAnim = 'lift';
let memSound = 'brass';

function storage() {
  try {
    if (typeof window === 'undefined' && Object.getOwnPropertyDescriptor(globalThis, 'localStorage')?.get) return null;
    return globalThis.localStorage || null;
  } catch {
    return null;
  }
}

export function getAnimStyle() {
  try {
    const v = storage()?.getItem(ANIM_KEY);
    if (v && v in ANIM_MODES) return v;
  } catch {}
  return memAnim;
}

export function setAnimStyle(style) {
  const v = style in ANIM_MODES ? style : 'lift';
  memAnim = v;
  try { storage()?.setItem(ANIM_KEY, v); } catch {}
  return v;
}

export function getSoundStyle() {
  try {
    const v = storage()?.getItem(SOUND_KEY);
    if (v && v in SOUND_PRESETS) return v;
  } catch {}
  return memSound;
}

export function setSoundStyle(style) {
  const v = style in SOUND_PRESETS ? style : 'brass';
  memSound = v;
  try { storage()?.setItem(SOUND_KEY, v); } catch {}
  return v;
}

const skTransform = (pop, angle) =>
  pop || angle ? `translate(0 ${(-pop).toFixed(2)}) rotate(${angle.toFixed(2)} ${PIVOT[0]} ${PIVOT[1]})` : '';

function resolveStyle(style) {
  return style && style in ANIM_MODES ? style : getAnimStyle();
}

function applyPose(sk, path, mode, open) {
  if (mode === 'pivot') {
    path.setAttribute('d', MK.sk);
    const t = open ? skTransform(PIVOT_OPEN.pop, PIVOT_OPEN.angle) : '';
    if (t) sk.setAttribute('transform', t);
    else sk.removeAttribute('transform');
  } else {
    sk.removeAttribute('transform');
    path.setAttribute('d', open ? shackleD(LIFT_OPEN) : MK.sk);
  }
}

/** SVG for the mark. height in px. animated: headroom for the open shackle so it moves without a jump. */
export function mark(h, { open = false, animated = false, cls = '', style } = {}) {
  const mode = resolveStyle(style);
  const wide = animated || open;
  const vb = wide ? ANIM_VB : STILL_VB;
  const w = Math.round(h * (wide ? ANIM_RATIO : STILL_RATIO));
  const d = mode === 'lift' && open ? shackleD(LIFT_OPEN) : MK.sk;
  const t = mode === 'pivot' && open ? skTransform(PIVOT_OPEN.pop, PIVOT_OPEN.angle) : '';
  return `<svg class="mk ${cls} ${open ? 'open' : ''}" width="${w}" height="${h}" viewBox="${vb}" aria-hidden="true" focusable="false"><g fill="currentColor"><path class="bd" d="${BODY_D}"/><g class="sk"${t ? ` transform="${t}"` : ''}><path class="sk-p" d="${d}"/></g></g></svg>`;
}

const reduced = () => globalThis.matchMedia?.('(prefers-reduced-motion: reduce)').matches;
const wait = ms => new Promise(r => setTimeout(r, ms));
const easeOut = t => 1 - Math.pow(1 - t, 3);
const easeIn = t => t * t * t;
const settle = t => 1 - (1 + 7 * t) * Math.exp(-7 * t);

function tween(ms, f) {
  return new Promise(res => {
    const t0 = performance.now();
    const step = now => {
      const t = Math.min(1, (now - t0) / ms);
      f(t);
      if (t < 1) requestAnimationFrame(step);
      else res();
    };
    requestAnimationFrame(step);
  });
}

// ---------- Web Audio mechanical lock synthesis

function noiseBurst(ctx, out, at, dur, freq, q, gain, power = 5, type = 'bandpass') {
  const len = Math.max(1, Math.floor(ctx.sampleRate * dur));
  const buf = ctx.createBuffer(1, len, ctx.sampleRate);
  const data = buf.getChannelData(0);
  for (let i = 0; i < len; i++) data[i] = (Math.random() * 2 - 1) * Math.pow(1 - i / len, power);
  const src = ctx.createBufferSource();
  src.buffer = buf;
  const filt = ctx.createBiquadFilter();
  filt.type = type;
  filt.frequency.setValueAtTime(freq, at);
  filt.Q.setValueAtTime(q, at);
  const g = ctx.createGain();
  g.gain.setValueAtTime(gain, at);
  src.connect(filt).connect(g).connect(out);
  src.start(at);
}

function tone(ctx, out, at, f0, f1, dur, gain, type = 'sine') {
  const o = ctx.createOscillator();
  const g = ctx.createGain();
  o.type = type;
  o.frequency.setValueAtTime(f0, at);
  if (f1 !== f0) o.frequency.exponentialRampToValueAtTime(Math.max(20, f1), at + dur);
  g.gain.setValueAtTime(Math.max(0.0001, gain), at);
  g.gain.exponentialRampToValueAtTime(0.0001, at + dur);
  o.connect(g).connect(out);
  o.start(at);
  o.stop(at + dur + 0.01);
}

const SYNTH = {
  brass(ctx, out, t, unlock) {
    if (unlock) {
      noiseBurst(ctx, out, t, 0.018, 3400, 1.5, 0.48, 6);
      noiseBurst(ctx, out, t + 0.022, 0.022, 2600, 1.3, 0.34, 5);
      tone(ctx, out, t + 0.02, 1850, 1320, 0.036, 0.14, 'triangle');
      tone(ctx, out, t + 0.018, 145, 72, 0.055, 0.28, 'sine');
    } else {
      noiseBurst(ctx, out, t, 0.028, 2850, 1.4, 0.56, 6);
      tone(ctx, out, t, 1480, 1420, 0.044, 0.14, 'triangle');
      tone(ctx, out, t, 2320, 2240, 0.034, 0.09, 'sine');
      tone(ctx, out, t, 190, 68, 0.072, 0.52, 'sine');
    }
  },
  precision(ctx, out, t, unlock) {
    if (unlock) {
      noiseBurst(ctx, out, t, 0.010, 5200, 2.4, 0.35, 7);
      noiseBurst(ctx, out, t + 0.018, 0.016, 4100, 2.0, 0.52, 6);
      tone(ctx, out, t + 0.018, 3100, 2950, 0.024, 0.16, 'sine');
      tone(ctx, out, t + 0.018, 220, 110, 0.032, 0.20, 'sine');
    } else {
      noiseBurst(ctx, out, t, 0.016, 4600, 2.2, 0.62, 7);
      tone(ctx, out, t, 2950, 2840, 0.028, 0.18, 'sine');
      tone(ctx, out, t, 4400, 4250, 0.020, 0.10, 'sine');
      tone(ctx, out, t, 240, 92, 0.042, 0.38, 'sine');
    }
  },
  vault(ctx, out, t, unlock) {
    if (unlock) {
      noiseBurst(ctx, out, t, 0.034, 1150, 1.1, 0.48, 4);
      noiseBurst(ctx, out, t + 0.028, 0.026, 1900, 1.4, 0.36, 5);
      tone(ctx, out, t, 148, 54, 0.088, 0.52, 'triangle');
      tone(ctx, out, t + 0.026, 1580, 1460, 0.030, 0.10, 'sine');
    } else {
      noiseBurst(ctx, out, t, 0.046, 1450, 1.0, 0.60, 4);
      tone(ctx, out, t, 125, 42, 0.115, 0.68, 'triangle');
      tone(ctx, out, t, 96, 38, 0.105, 0.45, 'sine');
      tone(ctx, out, t, 520, 490, 0.068, 0.12, 'sine');
      tone(ctx, out, t, 880, 840, 0.052, 0.08, 'sine');
    }
  },
  crisp(ctx, out, t, unlock) {
    if (unlock) {
      noiseBurst(ctx, out, t, 0.012, 6000, 1.6, 0.46, 7, 'highpass');
      tone(ctx, out, t + 0.004, 950, 1520, 0.024, 0.14, 'sine');
      tone(ctx, out, t, 210, 120, 0.026, 0.22, 'sine');
    } else {
      noiseBurst(ctx, out, t, 0.014, 5400, 1.6, 0.58, 7);
      tone(ctx, out, t, 3800, 3550, 0.020, 0.14, 'sine');
      tone(ctx, out, t, 320, 108, 0.034, 0.42, 'sine');
    }
  },
};

/** Play a mechanical lock or unlock sound for the chosen preset. Silent when `'off'` or blocked. */
export function click(preset = getSoundStyle(), { unlock = false } = {}) {
  try {
    if (preset === false || preset === 'off') return;
    const key = preset && preset in SYNTH ? preset : getSoundStyle();
    if (key === 'off' || !(key in SYNTH)) return;
    const A = globalThis.AudioContext || globalThis.webkitAudioContext;
    if (!A) return;
    const ctx = click.ctx ||= new A();
    if (ctx.state === 'suspended') ctx.resume?.();
    const t = ctx.currentTime + 0.005;
    const out = ctx.createGain();
    out.gain.value = 0.24;
    out.connect(ctx.destination);
    SYNTH[key](ctx, out, t, unlock);
  } catch {}
}

/**
 * Animate a mark element (from mark(..., { animated: true })) between open and closed.
 * Supports both 'lift' (vertical lift with anchored left leg) and 'pivot' (pop + rotate around left leg).
 */
export async function animateMark(svg, lock, { sound = true, style, soundStyle } = {}) {
  const sk = svg?.querySelector?.('.sk');
  const path = sk?.querySelector?.('path');
  if (!sk || !path) return;

  const mode = resolveStyle(style);
  const preset = sound === false ? 'off' : (soundStyle || getSoundStyle());
  svg.classList.toggle('open', !lock);

  if (reduced()) {
    applyPose(sk, path, mode, !lock);
    return;
  }

  const gen = (svg._mk = (svg._mk || 0) + 1);
  const live = () => svg._mk === gen;

  const setLift = dy => {
    sk.removeAttribute('transform');
    path.setAttribute('d', shackleD(dy));
  };
  const setPivot = (pop, angle) => {
    path.setAttribute('d', MK.sk);
    const t = skTransform(pop, angle);
    if (t) sk.setAttribute('transform', t);
    else sk.removeAttribute('transform');
  };

  if (mode === 'lift') {
    if (lock) {
      svg.animate?.(
        [{ transform: 'none' }, { transform: 'translateY(-2.5%) scale(0.985, 1.02) rotate(1.2deg)' }],
        { duration: 90, easing: 'ease-out', fill: 'forwards' }
      );
      await tween(240, t => live() && setLift(LIFT_OPEN * (1 - easeIn(t))));
      if (!live()) return;
      setLift(0);
      if (preset !== 'off') click(preset, { unlock: false });
      svg.animate?.(
        [
          { transform: 'translateY(3.2%) scale(1.055, 0.93) rotate(-1.4deg)' },
          { transform: 'translateY(-1.1%) scale(0.988, 1.015) rotate(0.6deg)', offset: 0.48 },
          { transform: 'translateY(0.4%) scale(1.005, 0.995)', offset: 0.78 },
          { transform: 'none' },
        ],
        { duration: 420, easing: 'cubic-bezier(.22,.9,.28,1)' }
      );
      await wait(420);
    } else {
      await (svg.animate?.(
        [{ transform: 'none' }, { transform: 'translateY(2.2%) scale(1.04, 0.91)' }, { transform: 'none' }],
        { duration: 150, easing: 'cubic-bezier(.32,.72,0,1)' }
      )?.finished?.catch(() => {}) ?? wait(150));
      if (!live()) return;
      if (preset !== 'off') click(preset, { unlock: true });
      svg.animate?.(
        [
          { transform: 'translateY(-3.5%) scale(1.035, 1.02) rotate(-1.8deg)' },
          { transform: 'translateY(0.8%) scale(0.992, 1.008) rotate(0.5deg)', offset: 0.55 },
          { transform: 'none' },
        ],
        { duration: 460, easing: 'cubic-bezier(.22,1,.36,1)' }
      );
      await tween(460, t => live() && setLift(LIFT_OPEN * settle(t)));
    }
  } else {
    if (lock) {
      svg.animate?.(
        [{ transform: 'none' }, { transform: 'translateY(-2%) rotate(1.6deg)' }],
        { duration: 100, easing: 'ease-out', fill: 'forwards' }
      );
      await tween(270, t => live() && setPivot(PIVOT_OPEN.pop + 10 * easeOut(t), PIVOT_OPEN.angle * (1 - easeIn(t))));
      if (!live()) return;
      await tween(115, t => live() && setPivot((PIVOT_OPEN.pop + 10) * (1 - easeIn(t)), 0));
      if (!live()) return;
      setPivot(0, 0);
      if (preset !== 'off') click(preset, { unlock: false });
      svg.animate?.(
        [
          { transform: 'translateY(3.2%) scale(1.055, 0.93) rotate(1.8deg)' },
          { transform: 'translateY(-1.0%) scale(0.988, 1.014) rotate(-0.6deg)', offset: 0.48 },
          { transform: 'none' },
        ],
        { duration: 430, easing: 'cubic-bezier(.22,.9,.28,1)' }
      );
      await wait(430);
    } else {
      await (svg.animate?.(
        [{ transform: 'none' }, { transform: 'translateY(2.2%) scale(1.04, 0.91)' }, { transform: 'none' }],
        { duration: 150, easing: 'cubic-bezier(.32,.72,0,1)' }
      )?.finished?.catch(() => {}) ?? wait(150));
      if (!live()) return;
      if (preset !== 'off') click(preset, { unlock: true });
      svg.animate?.(
        [
          { transform: 'translateY(-3.2%) scale(1.03) rotate(-2.2deg)' },
          { transform: 'translateY(0.8%) scale(0.994, 1.008) rotate(0.6deg)', offset: 0.56 },
          { transform: 'none' },
        ],
        { duration: 520, easing: 'cubic-bezier(.22,1,.36,1)' }
      );
      await tween(125, t => live() && setPivot((PIVOT_OPEN.pop + 12) * easeOut(t), 0));
      if (!live()) return;
      await tween(540, t => live() && setPivot(PIVOT_OPEN.pop + 12 * (1 - easeOut(t)), PIVOT_OPEN.angle * settle(t)));
    }
  }

  if (live()) applyPose(sk, path, mode, !lock);
}

/**
 * Reset an existing mark SVG to its starting state and replay the lock or unlock animation.
 * Useful for previewing animation styles and sound presets in place.
 */
export async function replayMark(svg, opts = {}) {
  const sk = svg?.querySelector?.('.sk');
  const path = sk?.querySelector?.('path');
  if (!sk || !path) return;

  if (svg.getAttribute('viewBox') === STILL_VB) {
    svg.setAttribute('viewBox', ANIM_VB);
    const h = Number(svg.getAttribute('height'));
    if (h) svg.setAttribute('width', String(Math.round(h * ANIM_RATIO)));
  }

  const mode = resolveStyle(opts.style);
  const targetLock = opts.lock !== undefined ? opts.lock : !svg.classList.contains('open');
  const gen = (svg._mk = (svg._mk || 0) + 1);

  applyPose(sk, path, mode, targetLock);
  svg.classList.toggle('open', targetLock);

  const pause = reduced() ? 0 : (opts.pause ?? 90);
  if (pause > 0) await wait(pause);
  if (svg._mk !== gen) return;

  return animateMark(svg, targetLock, opts);
}

/**
 * Full-screen moment: the mark appears, locks (or unlocks) with a click, then gets out of the way.
 * Used at the end of setup ("Shomer is on") and when a commitment is turned on or off.
 */
export async function lockMoment(lock, title = '', sub = '', { hold = 650, size = 120, sound = true, style, soundStyle } = {}) {
  const el = document.createElement('div');
  el.className = 'lockfx';
  el.setAttribute('role', 'status');
  el.innerHTML = `<div class="lockfx-in">${mark(size, { open: lock, animated: true, cls: 'ac', style })}<b>${title}</b><span>${sub}</span></div>`;
  document.body.appendChild(el);
  const svg = el.querySelector('svg');
  await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)));
  el.classList.add('on');
  await wait(reduced() ? 50 : 380);
  await animateMark(svg, lock, { sound, style, soundStyle });
  el.classList.add('done');
  await wait(hold);
  el.classList.add('out');
  await wait(reduced() ? 0 : 460);
  el.remove();
}
