<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>Happy New Year · 元旦快乐</title>
<style>
  * { margin: 0; padding: 0; box-sizing: border-box; }

  html, body {
    height: 100%;
    overflow: hidden;
  }

  body {
    height: 100vh;
    height: 100dvh;
    background:
      radial-gradient(ellipse 120% 90% at 50% 0%, #1b2a4a 0%, #0a1224 45%, #03060c 100%);
    color: #fff;
    font-family: "PingFang SC", "Hiragino Sans GB", "Microsoft YaHei", system-ui, sans-serif;
    -webkit-font-smoothing: antialiased;
    user-select: none;
  }

  #fireworks {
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
    padding: 28px 16px 24px;
    pointer-events: none;
  }

  header {
    text-align: center;
    padding-top: 4px;
  }

  .year {
    font-family: Georgia, "Times New Roman", serif;
    font-size: clamp(4.5rem, 22vw, 11rem);
    font-weight: 700;
    line-height: 0.9;
    color: rgba(255, 209, 102, 0.12);
    text-shadow: 0 0 40px rgba(255, 190, 80, 0.18);
    letter-spacing: 0.04em;
    margin-bottom: -10px;
  }

  .title {
    font-family: Georgia, "Times New Roman", serif;
    font-size: clamp(1.8rem, 8vw, 4.4rem);
    font-weight: 700;
    color: #ffe8a3;
    text-shadow:
      0 0 12px rgba(255, 205, 90, 0.8),
      0 0 36px rgba(255, 140, 50, 0.45);
    white-space: nowrap;
    animation: titleGlow 3.2s ease-in-out infinite;
  }

  .title span {
    display: inline-block;
    opacity: 0;
    animation: letterIn 0.6s cubic-bezier(0.34, 1.56, 0.64, 1) forwards;
    animation-delay: calc(0.3s + var(--i) * 0.045s);
  }

  @keyframes letterIn {
    from { opacity: 0; transform: translateY(-18px) scale(0.7) rotate(-8deg); }
    to   { opacity: 1; transform: translateY(0) scale(1) rotate(0); }
  }

  @keyframes titleGlow {
    0%, 100% { filter: brightness(1); }
    50%      { filter: brightness(1.18); }
  }

  .subtitle {
    margin-top: 10px;
    font-size: clamp(0.9rem, 3.4vw, 1.2rem);
    letter-spacing: 0.6em;
    text-indent: 0.6em;
    color: #ff9bb3;
    text-shadow: 0 0 16px rgba(255, 90, 130, 0.55);
    animation: subIn 1s ease 1.1s both;
  }

  @keyframes subIn {
    from { opacity: 0; transform: translateY(8px); }
    to   { opacity: 1; transform: translateY(0); }
  }

  .countdown {
    width: 100%;
    max-width: 680px;
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 12px;
    padding-bottom: 6px;
  }

  .cd-label {
    font-size: 12px;
    letter-spacing: 0.3em;
    text-indent: 0.3em;
    color: rgba(190, 214, 255, 0.62);
  }

  .cd-grid {
    display: flex;
    gap: clamp(14px, 6vw, 36px);
  }

  .cd-item {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 3px;
    min-width: 48px;
  }

  .cd-num {
    font-family: Georgia, serif;
    font-size: clamp(1.4rem, 6vw, 2.3rem);
    font-variant-numeric: tabular-nums;
    color: #fff;
    text-shadow: 0 0 18px rgba(255, 200, 100, 0.7);
  }

  .cd-unit {
    font-size: 11px;
    letter-spacing: 0.15em;
    color: rgba(190, 214, 255, 0.55);
  }

  .holiday {
    font-family: Georgia, serif;
    font-size: clamp(1.2rem, 5vw, 2rem);
    color: #ffe8a3;
    text-shadow: 0 0 24px rgba(255, 200, 90, 0.9);
    letter-spacing: 0.12em;
    animation: titleGlow 2.2s ease-in-out infinite;
  }

  .hint {
    font-size: 11px;
    letter-spacing: 0.18em;
    color: rgba(170, 195, 230, 0.35);
  }
</style>
</head>
<body>

<canvas id="fireworks"></canvas>

<main class="stage">
  <header>
    <div class="year" id="year">2027</div>
    <h1 class="title" id="title"></h1>
    <p class="subtitle">元 旦 快 乐</p>
  </header>

  <footer class="countdown" id="countdown">
    <div class="cd-label" id="cd-label">距 离 元 旦 还 有</div>
    <div class="cd-grid">
      <div class="cd-item"><span class="cd-num" id="cd-d">00</span><span class="cd-unit">天</span></div>
      <div class="cd-item"><span class="cd-num" id="cd-h">00</span><span class="cd-unit">时</span></div>
      <div class="cd-item"><span class="cd-num" id="cd-m">00</span><span class="cd-unit">分</span></div>
      <div class="cd-item"><span class="cd-num" id="cd-s">00</span><span class="cd-unit">秒</span></div>
    </div>
    <div class="hint">点击屏幕放烟花</div>
  </footer>
</main>

<script>
(function () {
  'use strict';

  /* ================= 标题逐字动画 ================= */
  const TITLE_TEXT = 'Happy New Year';
  document.getElementById('title').innerHTML = [...TITLE_TEXT]
    .map((ch, i) => `<span style="--i:${i}">${ch === ' ' ? '&nbsp;' : ch}</span>`)
    .join('');

  /* ================= 烟花 ================= */
  const canvas = document.getElementById('fireworks');
  const ctx = canvas.getContext('2d');
  const PALETTE = ['#ffd166', '#ff4d6d', '#4dd0e1', '#7bed9f', '#c084fc', '#ffffff', '#ff9f1c', '#ff7eb3'];

  let W = 0, H = 0;
  let rockets = [];
  let particles = [];
  let autoClock = 0;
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
    constructor(x, y, color) {
      const angle = Math.random() * Math.PI * 2;
      const speed = Math.random() * 5.8 + 0.8;
      this.x = x;
      this.y = y;
      this.vx = Math.cos(angle) * speed;
      this.vy = Math.sin(angle) * speed;
      this.color = color;
      this.size = Math.random() * 1.8 + 1;
      this.life = 1;
      this.decay = Math.random() * 0.012 + 0.008;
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
      this.targetY = H * (0.12 + Math.random() * 0.34);
      this.vy = -(7.5 + Math.random() * 3.5);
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
      const count = 55 + Math.floor(Math.random() * 35);
      for (let i = 0; i < count; i++) {
        const color = Math.random() < 0.28
          ? '#ffffff'
          : PALETTE[Math.floor(Math.random() * PALETTE.length)];
        particles.push(new Particle(this.x, this.y, color));
      }
    }

    draw() {
      ctx.globalAlpha = 0.9;
      ctx.beginPath();
      ctx.arc(this.x, this.y, 2.2, 0, Math.PI * 2);
      ctx.fillStyle = '#fff6cc';
      ctx.fill();

      ctx.globalAlpha = 0.35;
      ctx.beginPath();
      ctx.moveTo(this.x, this.y);
      ctx.lineTo(this.x - this.vx * 6, this.y - this.vy * 2.4);
      ctx.strokeStyle = this.color;
      ctx.lineWidth = 1.6;
      ctx.stroke();
    }
  }

  function spawnRocket() {
    if (rockets.length < 6) rockets.push(new Rocket());
  }

  function burstAt(x, y) {
    const count = 60;
    for (let i = 0; i < count; i++) {
      const color = Math.random() < 0.3
        ? '#ffffff'
        : PALETTE[Math.floor(Math.random() * PALETTE.length)];
      particles.push(new Particle(x, y, color));
    }
  }

  function loop(t) {
    const dt = Math.min(2.2, (t - last) / 16.67);
    last = t;

    // 拖尾背景
    ctx.globalCompositeOperation = 'source-over';
    ctx.fillStyle = 'rgba(4, 8, 18, 0.22)';
    ctx.fillRect(0, 0, W, H);

    ctx.globalCompositeOperation = 'lighter';

    autoClock += dt;
    if (autoClock > 68) {
      autoClock = 0;
      spawnRocket();
    }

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

  /* 点击放烟花 */
  window.addEventListener('pointerdown', (e) => {
    if (particles.length > 1500) return;
    burstAt(e.clientX, e.clientY);
    if (Math.random() < 0.5) spawnRocket();
  });

  /* ================= 元旦倒计时 ================= */
  const $year = document.getElementById('year');
  const $label = document.getElementById('cd-label');
  const $countdown = document.getElementById('countdown');
  const $d = document.getElementById('cd-d');
  const $h = document.getElementById('cd-h');
  const $m = document.getElementById('cd-m');
  const $s = document.getElementById('cd-s');

  const pad = n => String(n).padStart(2, '0');
  let holidayShown = false;

  function isNewYearDay(now) {
    return now.getMonth() === 0 && now.getDate() === 1;
  }

  function tickCountdown() {
    const now = new Date();

    if (isNewYearDay(now)) {
      $year.textContent = now.getFullYear();
      if (!holidayShown) {
        holidayShown = true;
        $countdown.innerHTML = '<div class="holiday">🎉 元 旦 快 乐 🎉</div><div class="hint">点击屏幕放烟花</div>';
      }
      return;
    }

    // 下一个元旦：明年 1 月 1 日 00:00:00
    const target = new Date(now.getFullYear() + 1, 0, 1, 0, 0, 0, 0);
    $year.textContent = target.getFullYear();
    $label.textContent = `距 离 ${target.getFullYear()} 元 旦 还 有`;

    let diff = Math.max(0, target - now);
    const d = Math.floor(diff / 86400000); diff -= d * 86400000;
    const h = Math.floor(diff / 3600000);  diff -= h * 3600000;
    const m = Math.floor(diff / 60000);    diff -= m * 60000;
    const s = Math.floor(diff / 1000);

    $d.textContent = pad(d);
    $h.textContent = pad(h);
    $m.textContent = pad(m);
    $s.textContent = pad(s);
  }

  tickCountdown();
  setInterval(tickCountdown, 1000);
})();
</script>
</body>
</html>
