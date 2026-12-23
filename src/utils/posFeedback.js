const SOUND_MUTE_KEY = 'khair-al-sham-pos-muted';
let audioCtx = null;

function getAudioContext() {
  if (typeof window === 'undefined') return null;
  const Ctor = window.AudioContext || window.webkitAudioContext;
  if (!Ctor) return null;
  if (!audioCtx) {
    audioCtx = new Ctor();
  }
  if (audioCtx.state === 'suspended') {
    audioCtx.resume().catch(() => {});
  }
  return audioCtx;
}

export function isPosSoundMuted() {
  try {
    return localStorage.getItem(SOUND_MUTE_KEY) === '1';
  } catch {
    return false;
  }
}

export function togglePosSoundMuted() {
  const next = !isPosSoundMuted();
  try {
    localStorage.setItem(SOUND_MUTE_KEY, next ? '1' : '0');
  } catch {
    // Ignore storage errors
  }
  return next;
}

function playTone(ctx, freq, startOffset, duration, gainPeak = 0.08, type = 'sine') {
  const osc = ctx.createOscillator();
  const gain = ctx.createGain();
  osc.type = type;
  osc.frequency.setValueAtTime(freq, ctx.currentTime + startOffset);
  gain.gain.setValueAtTime(0.0001, ctx.currentTime + startOffset);
  gain.gain.exponentialRampToValueAtTime(gainPeak, ctx.currentTime + startOffset + 0.01);
  gain.gain.exponentialRampToValueAtTime(0.0001, ctx.currentTime + startOffset + duration);
  osc.connect(gain);
  gain.connect(ctx.destination);
  osc.start(ctx.currentTime + startOffset);
  osc.stop(ctx.currentTime + startOffset + duration + 0.01);
}

export function playPosFeedback(kind = 'add') {
  try {
    if (typeof navigator !== 'undefined' && typeof navigator.vibrate === 'function') {
      if (kind === 'add') navigator.vibrate(18);
      else if (kind === 'sale') navigator.vibrate([22, 35, 28]);
      else if (kind === 'error') navigator.vibrate([40, 30, 40]);
    }
  } catch {
    // Ignore vibration errors
  }

  if (isPosSoundMuted()) return;

  try {
    const ctx = getAudioContext();
    if (!ctx) return;

    if (kind === 'add') {
      playTone(ctx, 1180, 0, 0.075, 0.07, 'triangle');
    } else if (kind === 'sale') {
      playTone(ctx, 880, 0, 0.08, 0.07, 'sine');
      playTone(ctx, 1320, 0.085, 0.12, 0.08, 'sine');
    } else if (kind === 'error') {
      playTone(ctx, 260, 0, 0.14, 0.08, 'sawtooth');
    }
  } catch {
    // Ignore audio context errors
  }
}
