<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>除夕快乐 · Happy Chinese New Year's Eve</title>
<style>
  * { margin: 0; padding: 0; box-sizing: border-box; }

  html, body { height: 100%; overflow: hidden; }

  body {
    height: 100vh;
    height: 100dvh;
    background: #0a0305;
    color: #fff;
    font-family: "PingFang SC", "Hiragino Sans GB", "Microsoft YaHei", system-ui, sans-serif;
    -webkit-font-smoothing: antialiased;
    user-select: none;
  }

  /* 顶部暖光 */
  body::before {
    content: '';
    position: fixed;
    inset: 0;
    z-index: 3;
    pointer-events: none;
    mix-blend-mode: screen;
    background: radial-gradient(ellipse 95% 58% at 50% 0%, rgba(255, 72, 48, 0.14), transparent 62%);
  }

  #fx {
    position: fixed;
    inset: 0;
    z-index: 1;
    pointer-events: none;
  }

  .stage {
    position: relative;
    z-index: 2;
    width: 100%;
    height: 100%;
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: space-between;
    padding: 18px 16px 22px;
    pointer-events: none;
  }

  /* ---------- 灯笼 ---------- */
  .lanterns {
    width: 100%;
    max-width: 560px;
    display: flex;
    justify-content: space-between;
    align-items: flex-start;
    margin-bottom: -6px;
  }

  .lantern {
    width: clamp(46px, 13vw, 74px);
    height: auto;
    transform-origin: 50% 0%;
    animation: swing 4.6s ease-in-out infinite;
    filter: drop-shadow(0 0 14px rgba(255, 80, 50, 0.55));
  }
  .l1 { animation-delay: -0.7s; }
  .l2 { animation-delay: -2.4s; }

  @keyframes swing {
    0%, 100% { transform: rotate(-5deg); }
    50%      { transform: rotate(5deg); }
  }

  /* ---------- 标题 ---------- */
  header { text-align: center; }

  .title {
    font-size: clamp(2rem, 9vw, 4.6rem);
    font-weight: 800;
    letter-spacing: 0.06em;
    color: #ffe1a1;
    text-shadow:
      0 0 14px rgba(255, 190, 70, 0.85),
      0 0 42px rgba(255, 110, 40, 0.55),
      0 3px 0 rgba(120, 20, 10, 0.5);
    animation: titleGlow 3.4s ease-in-out infinite;
    white-space: nowrap;
  }

  .title span {
    display: inline-block;
    opacity: 0;
    animation: letterIn 0.62s cubic-bezier(0.34, 1.56, 0.64, 1) forwards;
    animation-delay: calc(0.28s + var(--i) * 0.07s);
  }

  @keyframes letterIn {
    from { opacity: 0; transform: translateY(-22px) scale(0.66) rotate(-10deg); }
    to   { opacity: 1; transform: translateY(0) scale(1) rotate(0); }
  }

  @keyframes titleGlow {
    0%, 100% { filter: brightness(1); }
    50%      { filter: brightness(1.2); }
  }

  .subtitle {
    margin-top: 10px;
    font-family: Georgia, serif;
    font-size: clamp(0.62rem, 2.3vw, 0.86rem);
    letter-spacing: 0.28em;
    color: #ff9d8a;
    text-shadow: 0 0 14px rgba(255, 80, 50, 0.55);
    animation: fadeUp 1s ease 1.05s both;
  }

  .lunar {
    margin-top: 12px;
    font-size: clamp(0.72rem, 2.6vw, 0.9rem);
    letter-spacing: 0.18em;
    color: rgba(255, 215, 165, 0.72);
    animation: fadeUp 1s ease 1.25s both;
  }

  @keyframes fadeUp {
    from { opacity: 0; transform: translateY(8px); }
    to   { opacity: 1; transform: translateY(0); }
  }

  /* ---------- 底部倒计时 ---------- */
  footer {
    width: 100%;
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 14px;
  }

  .cd-label {
    font-size: 12px;
    letter-spacing: 0.32em;
    text-indent: 0.32em;
    color: rgba(255, 200, 160, 0.6);
  }

  .cd-grid {
    display: flex;
    gap: clamp(14px, 6vw, 38px);
  }

  .cd-item {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 3px;
    min-width: 50px;
  }

  .cd-num {
    font-family: Georgia, serif;
    font-size: clamp(1.5rem, 6.4vw, 2.4rem);
    font-variant-numeric: tabular-nums;
    color: #fff4d6;
    text-shadow: 0 0 20px rgba(255, 170, 60, 0.75);
  }

  .cd-unit {
    font-size: 11px;
    letter-spacing: 0.16em;
    color: rgba(255, 190, 150, 0.5);
  }

  .holiday {
    font-size: clamp(1.25rem, 5.4vw, 2.1rem);
    font-weight: 700;
    color: #ffe1a1;
    letter-spacing: 0.14em;
    text-shadow: 0 0 26px rgba(255, 180, 60, 0.9);
    animation: titleGlow 2.2s ease-in-out infinite;
  }

  .sound-btn {
    pointer-events: auto;
    padding: 9px 22px;
    border-radius: 999px;
    border: 1px solid rgba(255, 190, 110, 0.4);
    background: rgba(255, 160, 60, 0.08);
    color: #ffdca8;
    font-size: 13px;
    letter-spacing: 0.1em;
    font-family: inherit;
    cursor: pointer;
    backdrop-filter: blur(6px);
    -webkit-backdrop-filter: blur(6px);
    transition: background 0.25s, box-shadow 0.25s, border-color 0.25s;
  }

  .sound-btn:hover { background: rgba(255, 160, 60, 0.18); }

  .sound-btn.on {
    border-color: rgba(255, 200, 110, 0.75);
    box-shadow: 0 0 20px rgba(255, 150, 40, 0.35);
  }

  .hint {
    font-size: 11px;
    letter-spacing: 0.2em;
    color: rgba(255, 190, 160, 0.32);
  }
</style>
</head>
<body>

<canvas id="fx"></canvas>

<main class="stage">
  <header>
    <div class="lanterns" aria-hidden="true">
      <!-- 左灯笼 -->
      <svg class="lantern l1" viewBox="0 0 120 190">
        <defs>
          <radialGradient id="lgA" cx="42%" cy="34%" r="68%">
            <stop offset="0%"   stop-color="#ff7a68"/>
            <stop offset="52%"  stop-color="#d92b2b"/>
            <stop offset="100%" stop-color="#7d0b11"/>
          </radialGradient>
        </defs>
        <line x1="60" y1="0" x2="60" y2="26" stroke="#c9a227" stroke-width="2.5"/>
        <rect x="40" y="24" width="40" height="10" rx="4" fill="#e5b93c"/>
        <ellipse cx="60" cy="82" rx="38" ry="46" fill="url(#lgA)"/>
        <path d="M60 36 v92" stroke="#8c0f14" stroke-width="2" opacity="0.32"/>
        <path d="M22 82 q38 15 76 0" stroke="#8c0f14" stroke-width="2" fill="none" opacity="0.3"/>
        <path d="M26 60 q34 12 68 0" stroke="#ff9d8a" stroke-width="1.6" fill="none" opacity="0.35"/>
        <rect x="40" y="126" width="40" height="10" rx="4" fill="#e5b93c"/>
        <line x1="60" y1="136" x2="60" y2="156" stroke="#e5b93c" stroke-width="2"/>
        <path d="M60 156 l-7 22 M60 156 l0 26 M60 156 l7 22"
              stroke="#d92b2b" stroke-width="2.6" fill="none" stroke-linecap="round"/>
      </svg>

      <!-- 右灯笼 -->
      <svg class="lantern l2" viewBox="0 0 120 190">
        <defs>
          <radialGradient id="lgB" cx="42%" cy="34%" r="68%">
            <stop offset="0%"   stop-color="#ff7a68"/>
            <stop offset="52%"  stop-color="#d92b2b"/>
            <stop offset="100%" stop-color="#7d0b11"/>
          </radialGradient>
        </defs>
        <line x1="60" y1="0" x2="60" y2="26" stroke="#c9a227" stroke-width="2.5"/>
        <rect x="40" y="24" width="40" height="10" rx="4" fill="#e5b93c"/>
        <ellipse cx="60" cy="82" rx="38" ry="46" fill="url(#lgB)"/>
        <path d="M60 36 v92" stroke="#8c0f14" stroke-width="2" opacity="0.32"/>
        <path d="M22 82 q38 15 76 0" stroke="#8c0f14" stroke-width="2" fill="none" opacity="0.3"/>
        <path d="M26 60 q34 12 68 0" stroke="#ff9d8a" stroke-width="1.6" fill="none" opacity="0.35"/>
        <rect x="40" y="126" width="40" height="10" rx="4" fill="#e5b93c"/>
        <line x1="60" y1="136" x2="60" y2="156" stroke="#e5b93c" stroke-width="2"/>
        <path d="M60 156 l-7 22 M60 156 l0 26 M60 156 l7 22"
              stroke="#d92b2b" stroke-width="2.6" fill="none" stroke-linecap="round"/>
      </svg>
    </div>

    <h1 class="title" id="title"></h1>
    <p class="subtitle">HAPPY CHINESE NEW YEAR'S EVE</p>
    <p class="lunar" id="lunar"></p>
  </header>

  <footer>
    <div class="cd-label" id="cd-label">距 离 除 夕 还 有</div>

    <div class="cd-grid" id="cd-grid">
      <div class="cd-item"><span class="cd-num" id="cd-d">00</span><span class="cd-unit">天</span></div>
      <div class="cd-item"><span class="cd-num" id="cd-h">00</span><span class="cd-unit">时</span></div>
      <div class="cd-item"><span class="cd-num" id="cd-m">00</span><span class="cd-unit">分</span></div>
      <div class="cd-item"><span class="cd-num" id="cd-s">00</span><span class="cd-unit">秒</span></div>
    </div>

    <button class="sound-btn on" id="soundBtn" type="button">🔊 音效：开</button>
    <div class="hint">点击屏幕 放烟花 · 听爆竹</div>
  </footer>
</main>

<script>
(function () {
  'use strict';

  /* ================= 标题逐字动画 ================= */
  const TITLE_TEXT = '除夕快乐';
  document.getElementById('title').innerHTML = [...TITLE_TEXT]
    .map((ch, i) => `<span style="--i:${i}">${ch}</span>`)
    .join('');

  /* ================= 音效引擎（Web Audio 合成） ================= */
  let audioCtx = null;
  let noiseBuf = null;
  let soundOn = true;

  function ensureAudio() {
    if (!audioCtx) {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (!AC) return null;
      try { audioCtx = new AC(); } catch (e) { return null; }
    }
    if (audioCtx.state === 'suspended') {
      audioCtx.resume().catch(() => {});
    }
    return audioCtx;
  }

  function canPlay() {
    return soundOn && audioCtx && audioCtx.state === 'running';
  }

  function withAudio(fn) {
    if (!soundOn) return;
    const ctx = ensureAudio();
    if (!ctx) return;
    if (ctx.state === 'running') { fn(); return; }
    ctx.resume().then(() => {
      if (ctx.state === 'running') fn();
    }).catch(() => {});
  }

  function getNoise() {
    if (!noiseBuf) {
      const len = Math.floor(audioCtx.sampleRate * 1.6);
      noiseBuf = audioCtx.createBuffer(1, len, audioCtx.sampleRate);
      const data = noiseBuf.getChannelData(0);
      for (let i = 0; i < len; i++) data[i] = Math.random() * 2 - 1;
    }
    return noiseBuf;
  }

  /* 单个爆竹"啪" */
  function playCrack(delay, vol) {
    const t = audioCtx.currentTime + delay;
    const src = audioCtx.createBufferSource();
    src.buffer = getNoise();
    src.playbackRate.value = 1.5 + Math.random() * 0.9;

    const bp = audioCtx.createBiquadFilter();
    bp.type = 'bandpass';
    bp.frequency.value = 1300 + Math.random() * 1600;
    bp.Q.value = 0.85;

    const g = audioCtx.createGain();
    g.gain.setValueAtTime(0.0001, t);
    g.gain.linearRampToValueAtTime(vol, t + 0.004);
    g.gain.exponentialRampToValueAtTime(0.0001, t + 0.12 + Math.random() * 0.1);

    src.connect(bp).connect(g).connect(audioCtx.destination);
    src.start(t);
    src.stop(t + 0.36);
  }

  /* 一串鞭炮 */
  function playFirecrackerString(scale) {
    if (!canPlay()) return;
    const n = 11 + Math.floor(Math.random() * 9);
    let t = 0;
    const base = 0.16 * (scale || 1);
    for (let i = 0; i < n; i++) {
      playCrack(t, base + Math.random() * base * 0.9);
      t += 0.045 + Math.random() * 0.075;
    }
  }

  /* 烟花升空的"咻" */
  function playWhistle() {
    const t = audioCtx.currentTime;
    const osc = audioCtx.createOscillator();
    osc.type = 'sawtooth';
    osc.frequency.setValueAtTime(220, t);
    osc.frequency.exponentialRampToValueAtTime(1500, t + 0.55);

    const bp = audioCtx.createBiquadFilter();
    bp.type = 'bandpass';
    bp.frequency.setValueAtTime(900, t);
    bp.frequency.exponentialRampToValueAtTime(2600, t + 0.55);
    bp.Q.value = 1.4;

    const g = audioCtx.createGain();
    g.gain.setValueAtTime(0.0001, t);
    g.gain.linearRampToValueAtTime(0.07, t + 0.08);
    g.gain.exponentialRampToValueAtTime(0.0001, t + 0.6);

    osc.connect(bp).connect(g).connect(audioCtx.destination);
    osc.start(t);
    osc.stop(t + 0.66);
  }

  /* 烟花爆炸 */
  function playBoom(vol) {
    if (!canPlay()) return;
    const t = audioCtx.currentTime;
    const v = vol || 0.5;

    const src = audioCtx.createBufferSource();
    src.buffer = getNoise();
    src.playbackRate.value = 0.45 + Math.random() * 0.35;

    const lp = audioCtx.createBiquadFilter();
    lp.type = 'lowpass';
    lp.frequency.setValueAtTime(1800, t);
    lp.frequency.exponentialRampToValueAtTime(150, t + 0.5);

    const g = audioCtx.createGain();
    g.gain.setValueAtTime(0.0001, t);
    g.gain.linearRampToValueAtTime(v, t + 0.012);
    g.gain.exponentialRampToValueAtTime(0.0001, t + 0.72);

    src.connect(lp).connect(g).connect(audioCtx.destination);
    src.start(t);
    src.stop(t + 0.95);

    // 低频"轰"
    const osc = audioCtx.createOscillator();
    osc.type = 'sine';
    osc.frequency.setValueAtTime(125, t);
    osc.frequency.exponentialRampToValueAtTime(36, t + 0.45);

    const og = audioCtx.createGain();
    og.gain.setValueAtTime(0.0001, t);
    og.gain.linearRampToValueAtTime(v * 0.85, t + 0.02);
    og.gain.exponentialRampToValueAtTime(0.0001, t + 0.58);

    osc.connect(og).connect(audioCtx.destination);
    osc.start(t);
    osc.stop(t + 0.7);
  }

  /* 除夕钟声 */
  function playBell(freq, dur, vol) {
    if (!canPlay()) return;
    const t = audioCtx.currentTime;
    const f = freq || 196;
    const d = dur || 3.6;
    const v = vol || 0.32;
    const partials = [1, 2.01, 2.98, 4.13, 5.42];
    const gains = [1, 0.55, 0.34, 0.2, 0.12];

    partials.forEach((p, i) => {
      const osc = audioCtx.createOscillator();
      osc.type = 'sine';
      osc.frequency.value = f * p;

      const g = audioCtx.createGain();
      g.gain.setValueAtTime(0.0001, t);
      g.gain.linearRampToValueAtTime(v * gains[i], t + 0.01);
      g.gain.exponentialRampToValueAtTime(0.0001, t + d * (1 - i * 0.14));

      osc.connect(g).connect(audioCtx.destination);
      osc.start(t);
      osc.stop(t + d + 0.1);
    });
  }

  /* 音效开关按钮 */
  const soundBtn = document.getElementById('soundBtn');
  soundBtn.addEventListener('click', (e) => {
    e.stopPropagation();
    soundOn = !soundOn;
    soundBtn.classList.toggle('on', soundOn);
    soundBtn.textContent = soundOn ? '🔊 音效：开' : '🔇 音效：关';
    if (soundOn) {
      ensureAudio();
      withAudio(() => playBell(523, 1.2, 0.18));
    }
  });

  /* ================= 烟花 / 爆竹 粒子 ================= */
  const canvas = document.getElementById('fx');
  const ctx = canvas.getContext('2d');
  const PALETTE = ['#ffd166', '#ff4d5a', '#ff9f1c', '#c084fc', '#4dd0e1', '#ffffff', '#ff7eb3', '#ffe066'];

  let W = 0, H = 0;
  let rockets = [];
  let particles = [];
  let autoTimer = 0;
  let envTimer = 0;
  let last = performance.now();

  function resize() {
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    W = window.innerWidth;
    H = window.innerHeight;
    canvas.width = Math.round(W * dpr);
    canvas.height = Math.round(H * dpr);
    canvas.style.width = W + 'px';
    canvas.style.height = H + 'px';
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  }

  class Particle {
    constructor(x, y, color, power) {
      const angle = Math.random() * Math.PI * 2;
      const speed = Math.random() * (power || 5.8) + 0.7;
      this.x = x;
      this.y = y;
      this.vx = Math.cos(angle) * speed;
      this.vy = Math.sin(angle) * speed;
      this.color = color;
      this.size = Math.random() * 1.9 + 0.9;
      this.life = 1;
      this.decay = Math.random() * 0.013 + 0.007;
      this.gravity = 0.045;
      this.dead = false;
    }

    update(dt) {
      this.vx *= 0.985;
      this.vy = this.vy * 0.985 + this.gravity * dt;
      this.x += this.vx * dt;
      this.y += this.vy * dt;
      this.life -= this.decay * dt;
      if (this.life <= 0) this.dead = true;
    }

    draw() {
      ctx.globalAlpha = Math.max(0, this.life);
      ctx.beginPath();
      ctx.arc(this.x, this.y, this.size, 0, Math.PI * 2);
      ctx.fillStyle = this.color;
      ctx.fill();
    }
  }

  class Rocket {
    constructor() {
      this.x = W * (0.18 + Math.random() * 0.64);
      this.y = H + 8;
      this.targetY = H * (0.1 + Math.random() * 0.34);
      this.vy = -(7.6 + Math.random() * 3.4);
      this.vx = (Math.random() - 0.5) * 1.2;
      this.color = PALETTE[Math.floor(Math.random() * PALETTE.length)];
      this.dead = false;
    }

    update(dt) {
      this.x += this.vx * dt;
      this.y += this.vy * dt;
      this.vy *= 0.992;
      if (this.y <= this.targetY) {
        this.explode();
        this.dead = true;
      }
    }

    explode() {
      const count = 58 + Math.floor(Math.random() * 34);
      for (let i = 0; i < count; i++) {
        const color = Math.random() < 0.24
          ? '#ffffff'
          : PALETTE[Math.floor(Math.random() * PALETTE.length)];
        particles.push(new Particle(this.x, this.y, color));
      }
      // 爆开时的音效
      if (canPlay()) playBoom(0.22 + Math.random() * 0.16);
    }

    draw() {
      ctx.globalAlpha = 0.92;
      ctx.beginPath();
      ctx.arc(this.x, this.y, 2.3, 0, Math.PI * 2);
      ctx.fillStyle = '#fff6cc';
      ctx.fill();

      ctx.globalAlpha = 0.32;
      ctx.beginPath();
      ctx.moveTo(this.x, this.y);
      ctx.lineTo(this.x - this.vx * 6, this.y - this.vy * 2.5);
      ctx.strokeStyle = this.color;
      ctx.lineWidth = 1.7;
      ctx.stroke();
    }
  }

  function spawnRocket() {
    if (rockets.length < 6) rockets.push(new Rocket());
  }

  /* 点击处爆开一团爆竹 */
  function burstFirecracker(x, y) {
    const count = 42;
    for (let i = 0; i < count; i++) {
      const color = Math.random() < 0.5
        ? '#ff4d5a'
        : (Math.random() < 0.5 ? '#ffd166' : '#ff9f1c');
      particles.push(new Particle(x, y, color, 7.5));
    }
  }

  /* 自动生成烟花 + 环境音 */
  function autoTick(dt) {
    autoTimer += dt;
    if (autoTimer > 58 + Math.random() * 50) {
      autoTimer = 0;
      spawnRocket();
    }

    envTimer += dt;
    if (envTimer > 150 + Math.random() * 190) {
      envTimer = 0;
      if (canPlay()) {
        if (Math.random() < 0.62) playFirecrackerString(0.55);
        else playBoom(0.26);
      }
    }
  }

  function loop(t) {
    const dt = Math.min(2.2, (t - last) / 16.67);
    last = t;

    // 拖尾
    ctx.globalCompositeOperation = 'source-over';
    ctx.fillStyle = 'rgba(12, 4, 6, 0.18)';
    ctx.fillRect(0, 0, W, H);

    ctx.globalCompositeOperation = 'lighter';

    autoTick(dt);

    for (const r of rockets) {
      r.update(dt);
      r.draw();
    }
    rockets = rockets.filter(r => !r.dead);

    for (const p of particles) {
      p.update(dt);
      p.draw();
    }
    particles = particles.filter(p => !p.dead);

    ctx.globalAlpha = 1;
    requestAnimationFrame(loop);
  }

  resize();
  window.addEventListener('resize', resize);
  requestAnimationFrame(loop);

  /* ================= 点击交互 ================= */
  window.addEventListener('pointerdown', (e) => {
    if (e.target && e.target.closest && e.target.closest('.sound-btn')) return;

    // 激活音频（首次点击）
    ensureAudio();

    // 视觉
    if (particles.length < 1600) {
      burstFirecracker(e.clientX, e.clientY);
      if (Math.random() < 0.45) spawnRocket();
    }

    // 音效
    withAudio(() => {
      if (Math.random() < 0.55) playFirecrackerString(1);
      else playBoom(0.45 + Math.random() * 0.2);
    });
  });

  /* ================= 农历除夕日期表 ================= */
  // [月, 日] —— 公历日期
  const CHUXI = {
    2025: [1, 28], 2026: [2, 16], 2027: [2, 5],  2028: [1, 25],
    2029: [2, 12], 2030: [2, 2],  2031: [1, 22], 2032: [2, 10],
    2033: [1, 30], 2034: [2, 18], 2035: [2, 7],  2036: [1, 27],
    2037: [2, 14]
  };

  const GAN = '甲乙丙丁戊己庚辛壬癸';
  const ZHI = '子丑寅卯辰巳午未申酉戌亥';
  const SHENG = '鼠牛虎兔龙蛇马羊猴鸡狗猪';

  function ganzhi(gregorianYear) {
    const g = GAN[(gregorianYear - 4) % 10];
    const z = ZHI[(gregorianYear - 4) % 12];
    const s = SHENG[(gregorianYear - 4) % 12];
    return `${g}${z}${s}年`;
  }

  const $lunar = document.getElementById('lunar');
  const $label = document.getElementById('cd-label');
  const $grid = document.getElementById('cd-grid');
  const $d = document.getElementById('cd-d');
  const $h = document.getElementById('cd-h');
  const $m = document.getElementById('cd-m');
  const $s = document.getElementById('cd-s');

  const pad = n => String(n).padStart(2, '0');

  function sameDay(a, b) {
    return a.getFullYear() === b.getFullYear()
        && a.getMonth() === b.getMonth()
        && a.getDate() === b.getDate();
  }

  function findNextChuxi(now) {
    const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
    const startYear = now.getFullYear();

    for (let y = startYear; y <= startYear + 12; y++) {
      const pair = CHUXI[y];
      if (!pair) continue;
      const target = new Date(y, pair[0] - 1, pair[1], 0, 0, 0, 0);
      if (target >= today) return target;
    }
    return null;
  }

  let holidayShown = false;

  function tickCountdown() {
    const now = new Date();
    const target = findNextChuxi(now);

    if (!target) return;

    // 农历年份 = 除夕所在公历年份 - 1
    const lunarYear = target.getFullYear() - 1;
    $lunar.textContent = `农历 ${ganzhi(lunarYear)} · ${target.getMonth() + 1}月${target.getDate()}日`;

    if (sameDay(now, target)) {
      $label.textContent = '';
      if (!holidayShown) {
        holidayShown = true;
        $grid.innerHTML = '<div class="holiday">🎊 今 天 就 是 除 夕 🎊</div>';
        // 庆祝：连放烟花 + 敲钟
        let k = 0;
        const timer = setInterval(() => {
          spawnRocket();
          if (k % 4 === 0) withAudio(() => playBoom(0.42));
          k++;
          if (k > 24) clearInterval(timer);
        }, 420);
        setTimeout(() => withAudio(() => {
          playBell(196, 4.0, 0.34);
          setTimeout(() => playBell(262, 3.2, 0.26), 900);
        }), 600);
      }
      return;
    }

    let diff = Math.max(0, target - now);
    const d = Math.floor(diff / 86400000); diff -= d * 86400000;
    const h = Math.floor(diff / 3600000);  diff -= h * 3600000;
    const m = Math.floor(diff / 60000);    diff -= m * 60000;
    const s = Math.floor(diff / 1000);

    $d.textContent = pad(d);
    $h.textContent = pad(h);
    $m.textContent = pad(m);
    $s.textContent = pad(s);
    $label.textContent = `距 离 ${target.getFullYear()} 年 除 夕 还 有`;
  }

  tickCountdown();
  setInterval(tickCountdown, 1000);
})();
</script>
</body>
</html>
