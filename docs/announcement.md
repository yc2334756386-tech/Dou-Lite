<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>Merry Christmas · 圣诞快乐</title>
<style>
  * { margin: 0; padding: 0; box-sizing: border-box; }

  :root {
    --gold: #ffd166;
    --red: #ff4d5a;
    --ice: #cfe9ff;
  }

  html, body {
    height: 100%;
    overflow: hidden;
  }

  body {
    height: 100vh;
    height: 100dvh;
    display: flex;
    align-items: stretch;
    justify-content: center;
    padding: 16px;
    background:
      radial-gradient(ellipse 130% 90% at 50% -10%, #1e4166 0%, #0c1d31 42%, #050a10 100%);
    color: #fff;
    font-family: "PingFang SC", "Hiragino Sans GB", "Microsoft YaHei", system-ui, sans-serif;
    -webkit-font-smoothing: antialiased;
    user-select: none;
  }

  /* ---------- 雪花画布 ---------- */
  #snow {
    position: fixed;
    inset: 0;
    z-index: 1;
    pointer-events: none;
  }

  /* ---------- 主舞台 ---------- */
  .stage {
    position: relative;
    z-index: 2;
    width: 100%;
    max-width: 760px;
    min-height: 0;
    display: flex;
    flex-direction: column;
    align-items: center;
  }

  header {
    flex: 0 0 auto;
    text-align: center;
    padding-top: 4px;
  }

  /* 标题 */
  .title {
    font-family: Georgia, "Times New Roman", serif;
    font-size: clamp(1.9rem, 8vw, 4.2rem);
    font-weight: 700;
    letter-spacing: 0.02em;
    color: #ffe8a3;
    text-shadow:
      0 0 12px rgba(255, 205, 90, 0.75),
      0 0 34px rgba(255, 150, 40, 0.45),
      0 2px 0 rgba(120, 60, 0, 0.35);
    animation: titleGlow 3.6s ease-in-out infinite;
    white-space: nowrap;
  }

  .title span {
    display: inline-block;
    opacity: 0;
    animation: letterIn 0.62s cubic-bezier(0.34, 1.56, 0.64, 1) forwards;
    animation-delay: calc(0.35s + var(--i) * 0.05s);
  }

  @keyframes letterIn {
    from { opacity: 0; transform: translateY(-20px) scale(0.75) rotate(-10deg); }
    to   { opacity: 1; transform: translateY(0) scale(1) rotate(0); }
  }

  @keyframes titleGlow {
    0%, 100% { filter: brightness(1); }
    50%      { filter: brightness(1.18); }
  }

  .subtitle {
    margin-top: 8px;
    font-size: clamp(0.8rem, 2.6vw, 1.05rem);
    letter-spacing: 0.55em;
    text-indent: 0.55em;
    color: #ff8fa3;
    text-shadow: 0 0 14px rgba(255, 90, 120, 0.55);
    animation: subIn 1s ease 1.2s both;
  }

  @keyframes subIn {
    from { opacity: 0; transform: translateY(8px); }
    to   { opacity: 1; transform: translateY(0); }
  }

  /* ---------- 圣诞树 ---------- */
  .tree-wrap {
    flex: 1 1 auto;
    min-height: 0;
    width: 100%;
    display: flex;
    justify-content: center;
    align-items: center;
    padding: 6px 0;
  }

  .tree {
    width: 100%;
    height: 100%;
    overflow: visible;
    transform-origin: 50% 96%;
    animation: sway 7s ease-in-out infinite;
    filter: drop-shadow(0 14px 34px rgba(0, 0, 0, 0.55));
  }

  @keyframes sway {
    0%, 100% { transform: rotate(-0.9deg); }
    50%      { transform: rotate(0.9deg); }
  }

  .star {
    transform-box: view-box;
    transform-origin: 160px 70px;
    animation: starPulse 3s ease-in-out infinite;
  }
  @keyframes starPulse {
    0%, 100% { transform: scale(1) rotate(0deg); }
    50%      { transform: scale(1.1) rotate(5deg); }
  }

  .starHalo {
    transform-box: view-box;
    transform-origin: 160px 70px;
    animation: halo 3s ease-in-out infinite;
  }
  @keyframes halo {
    0%, 100% { opacity: 0.5; transform: scale(1); }
    50%      { opacity: 0.95; transform: scale(1.18); }
  }

  .light {
    animation: twinkle 2.1s ease-in-out infinite;
    animation-delay: var(--d);
  }
  @keyframes twinkle {
    0%, 100% { opacity: 0.28; filter: none; }
    42%, 58% { opacity: 1; filter: drop-shadow(0 0 7px var(--c)); }
  }

  /* ---------- 倒计时 ---------- */
  .countdown {
    flex: 0 0 auto;
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 10px;
    padding: 4px 0 18px;
  }

  .cd-label {
    font-size: 12px;
    letter-spacing: 0.3em;
    text-indent: 0.3em;
    color: rgba(200, 224, 255, 0.6);
  }

  .cd-grid {
    display: flex;
    gap: clamp(12px, 5vw, 30px);
  }

  .cd-item {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 2px;
    min-width: 46px;
  }

  .cd-num {
    font-family: Georgia, serif;
    font-size: clamp(1.3rem, 5.5vw, 2.1rem);
    font-variant-numeric: tabular-nums;
    color: #ffffff;
    text-shadow: 0 0 16px rgba(255, 200, 100, 0.65);
  }

  .cd-unit {
    font-size: 11px;
    letter-spacing: 0.15em;
    color: rgba(190, 214, 255, 0.55);
  }

  .cd-holiday {
    font-family: Georgia, serif;
    font-size: clamp(1.1rem, 4.5vw, 1.8rem);
    color: #ffe8a3;
    text-shadow: 0 0 20px rgba(255, 200, 90, 0.8);
    animation: titleGlow 2.4s ease-in-out infinite;
    letter-spacing: 0.1em;
  }
</style>
</head>
<body>

<canvas id="snow"></canvas>

<main class="stage">
  <header>
    <h1 class="title" id="title"></h1>
    <p class="subtitle">圣 诞 快 乐</p>
  </header>

  <div class="tree-wrap">
    <svg class="tree" viewBox="0 0 320 420" preserveAspectRatio="xMidYMid meet" aria-hidden="true">
      <defs>
        <linearGradient id="gTree" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0%"   stop-color="#46c67e"/>
          <stop offset="55%"  stop-color="#1c8449"/>
          <stop offset="100%" stop-color="#0a4d2a"/>
        </linearGradient>
        <radialGradient id="gStar">
          <stop offset="0%"   stop-color="#fffbe0" stop-opacity="1"/>
          <stop offset="42%"  stop-color="#ffd166" stop-opacity="0.55"/>
          <stop offset="100%" stop-color="#ffb703" stop-opacity="0"/>
        </radialGradient>
        <filter id="fGlow" x="-70%" y="-70%" width="240%" height="240%">
          <feGaussianBlur stdDeviation="4.5" result="b"/>
          <feMerge>
            <feMergeNode in="b"/>
            <feMergeNode in="SourceGraphic"/>
          </feMerge>
        </filter>
      </defs>

      <!-- 星星光晕 -->
      <circle class="starHalo" cx="160" cy="70" r="48" fill="url(#gStar)"/>

      <!-- 树干 -->
      <rect x="144" y="336" width="32" height="54" rx="7" fill="#6b4423"/>

      <!-- 树冠 -->
      <polygon points="160,70 232,178 88,178"  fill="url(#gTree)"/>
      <polygon points="160,140 250,272 70,272" fill="url(#gTree)"/>
      <polygon points="160,210 272,372 48,372" fill="url(#gTree)"/>

      <!-- 彩灯 -->
      <circle class="light" cx="145" cy="125" r="5.5" fill="#ff4d5a" style="--c:#ff4d5a; --d:0s"/>
      <circle class="light" cx="178" cy="148" r="4.6" fill="#ffd166" style="--c:#ffd166; --d:.3s"/>
      <circle class="light" cx="150" cy="168" r="4.6" fill="#4dd0e1" style="--c:#4dd0e1; --d:.6s"/>
      <circle class="light" cx="135" cy="205" r="5"   fill="#7bed9f" style="--c:#7bed9f; --d:.9s"/>
      <circle class="light" cx="196" cy="228" r="5"   fill="#ff7eb3" style="--c:#ff7eb3; --d:1.2s"/>
      <circle class="light" cx="112" cy="240" r="4.6" fill="#ffd166" style="--c:#ffd166; --d:.2s"/>
      <circle class="light" cx="228" cy="252" r="4.6" fill="#ff4d5a" style="--c:#ff4d5a; --d:.8s"/>
      <circle class="light" cx="95"  cy="260" r="4.2" fill="#4dd0e1" style="--c:#4dd0e1; --d:1.4s"/>
      <circle class="light" cx="124" cy="292" r="5"   fill="#ffd166" style="--c:#ffd166; --d:.5s"/>
      <circle class="light" cx="200" cy="320" r="5"   fill="#ff7eb3" style="--c:#ff7eb3; --d:1.1s"/>
      <circle class="light" cx="108" cy="346" r="4.6" fill="#7bed9f" style="--c:#7bed9f; --d:1.6s"/>
      <circle class="light" cx="244" cy="342" r="4.6" fill="#ff4d5a" style="--c:#ff4d5a; --d:.7s"/>
      <circle class="light" cx="165" cy="356" r="4.2" fill="#4dd0e1" style="--c:#4dd0e1; --d:1.9s"/>

      <!-- 积雪 -->
      <ellipse cx="160" cy="382" rx="150" ry="20" fill="#e8f2ff" opacity="0.92"/>
      <ellipse cx="160" cy="378" rx="105" ry="13" fill="#ffffff" opacity="0.85"/>

      <!-- 树顶星星 -->
      <path class="star" filter="url(#fGlow)" fill="#ffd166"
            d="M160,28 L170,56.3 L199.9,57 L176.2,75.3 L184.7,104
               L160,87 L135.3,104 L143.8,75.3 L120.1,57 L150,56.3 Z"/>
    </svg>
  </div>

  <footer class="countdown" id="countdown">
    <div class="cd-label">距 离 圣 诞 节 还 有</div>
    <div class="cd-grid">
      <div class="cd-item"><span class="cd-num" id="cd-d">00</span><span class="cd-unit">天</span></div>
      <div class="cd-item"><span class="cd-num" id="cd-h">00</span><span class="cd-unit">时</span></div>
      <div class="cd-item"><span class="cd-num" id="cd-m">00</span><span class="cd-unit">分</span></div>
      <div class="cd-item"><span class="cd-num" id="cd-s">00</span><span class="cd-unit">秒</span></div>
    </div>
  </footer>
</main>

<script>
(function () {
  'use strict';

  /* ================= 标题逐字动画 ================= */
  const TITLE_TEXT = 'Merry Christmas';
  document.getElementById('title').innerHTML = [...TITLE_TEXT]
    .map((ch, i) => `<span style="--i:${i}">${ch === ' ' ? '&nbsp;' : ch}</span>`)
    .join('');

  /* ================= 雪花 ================= */
  const canvas = document.getElementById('snow');
  const ctx = canvas.getContext('2d');
  let W = 0, H = 0;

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

  class Flake {
    constructor(x, y) {
      if (x !== undefined) {
        // 点击爆开的雪花
        this.burst = true;
        this.x = x;
        this.y = y;
        const a = Math.random() * Math.PI * 2;
        const sp = Math.random() * 3 + 1.2;
        this.vx = Math.cos(a) * sp;
        this.vy = Math.sin(a) * sp - 1.2;
        this.r = Math.random() * 2 + 1;
        this.alpha = 1;
        this.life = 1;
        this.dead = false;
      } else {
        this.burst = false;
        this.dead = false;
        this.x = Math.random() * W;
        this.y = Math.random() * H;
        this.r = Math.random() * 2.4 + 0.8;
        this.vy = Math.random() * 1.1 + 0.45;
        this.drift = (Math.random() - 0.5) * 0.55;
        this.phase = Math.random() * Math.PI * 2;
        this.alpha = Math.random() * 0.5 + 0.32;
      }
    }

    update(dt) {
      if (this.burst) {
        this.x += this.vx * dt;
        this.y += this.vy * dt;
        this.vy += 0.07 * dt;
        this.vx *= 0.985;
        this.life -= 0.014 * dt;
        if (this.life <= 0) this.dead = true;
      } else {
        this.phase += 0.013 * dt;
        this.x += (Math.sin(this.phase) * 0.55 + this.drift) * dt;
        this.y += this.vy * dt;
        if (this.y > H + 10) { this.y = -10; this.x = Math.random() * W; }
        if (this.x > W + 10) this.x = -10;
        if (this.x < -10) this.x = W + 10;
      }
    }

    draw() {
      const a = this.burst ? this.alpha * this.life : this.alpha;
      if (a <= 0) return;
      ctx.globalAlpha = a;
      ctx.beginPath();
      ctx.arc(this.x, this.y, this.r, 0, Math.PI * 2);
      ctx.fillStyle = this.burst ? '#ffe9a8' : '#ffffff';
      ctx.fill();
    }
  }

  let flakes = [];

  function initFlakes() {
    const count = Math.max(70, Math.min(210, Math.round((W * H) / 11000)));
    flakes = [];
    for (let i = 0; i < count; i++) flakes.push(new Flake());
  }

  resize();
  initFlakes();
  window.addEventListener('resize', () => { resize(); });

  let last = performance.now();
  function loop(t) {
    const dt = Math.min(3, (t - last) / 16.67);
    last = t;

    ctx.clearRect(0, 0, W, H);
    for (const f of flakes) {
      f.update(dt);
      f.draw();
    }
    ctx.globalAlpha = 1;

    if (flakes.some(f => f.dead)) flakes = flakes.filter(f => !f.dead);

    requestAnimationFrame(loop);
  }
  requestAnimationFrame(loop);

  /* ================= 点击爆开雪花 ================= */
  window.addEventListener('pointerdown', (e) => {
    if (flakes.length > 420) return;
    for (let i = 0; i < 14; i++) flakes.push(new Flake(e.clientX, e.clientY));
  });

  /* ================= 倒计时 ================= */
  const $d = document.getElementById('cd-d');
  const $h = document.getElementById('cd-h');
  const $m = document.getElementById('cd-m');
  const $s = document.getElementById('cd-s');
  const footer = document.getElementById('countdown');

  const pad = n => String(n).padStart(2, '0');

  function isChristmasDay(now) {
    return now.getMonth() === 11 && now.getDate() === 25;
  }

  function nextChristmas(now) {
    const y = now.getFullYear();
    const t = new Date(y, 11, 25, 0, 0, 0, 0);
    return now > t ? new Date(y + 1, 11, 25, 0, 0, 0, 0) : t;
  }

  let holidayShown = false;

  function tickCountdown() {
    const now = new Date();

    if (isChristmasDay(now)) {
      if (!holidayShown) {
        holidayShown = true;
        footer.innerHTML = '<div class="cd-holiday">🎄 今 天 就 是 圣 诞 节 🎄</div>';
      }
      return;
    }

    const target = nextChristmas(now);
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
