<!--
在这段注释下方写公告正文，保存到 main 后，支持公告的客户端会在联网检查时读取。
可使用 Markdown 标题和列表。只保留这段注释或清空正文即可撤下公告。
正文改动后会重新提醒，保留原样则不会重复弹出。
版本号和更新日志由 GitHub Releases 的正式发行版提供。
-->
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>新年快乐 · Happy New Year</title>
<style>
  * { margin: 0; padding: 0; box-sizing: border-box; }

  html, body { height: 100%; overflow: hidden; }

  body {
    background: radial-gradient(circle at 50% 118%, #2b1055 0%, #0b032d 42%, #04010f 100%);
    font-family: "PingFang SC", "Microsoft YaHei", "Hiragino Sans GB", sans-serif;
    display: flex;
    align-items: center;
    justify-content: center;
    position: relative;
    user-select: none;
    -webkit-tap-highlight-color: transparent;
  }

  /* 星空 */
  body::before {
    content: "";
    position: fixed;
    inset: 0;
    background-image:
      radial-gradient(2px 2px at 12% 18%, rgba(255,255,255,.9), transparent),
      radial-gradient(1.5px 1.5px at 28% 62%, rgba(255,255,255,.7), transparent),
      radial-gradient(2px 2px at 46% 12%, rgba(255,255,255,.8), transparent),
      radial-gradient(1.5px 1.5px at 63% 74%, rgba(255,255,255,.6), transparent),
      radial-gradient(2px 2px at 78% 28%, rgba(255,255,255,.85), transparent),
      radial-gradient(1.5px 1.5px at 88% 58%, rgba(255,255,255,.7), transparent),
      radial-gradient(1.5px 1.5px at 8% 82%, rgba(255,255,255,.6), transparent),
      radial-gradient(2px 2px at 92% 90%, rgba(255,255,255,.75), transparent);
    animation: twinkle 4s ease-in-out infinite alternate;
  }

  @keyframes twinkle {
    from { opacity: .55; }
    to   { opacity: 1; }
  }

  /* 烟花画布 */
  #fw {
    position: fixed;
    inset: 0;
    z-index: 1;
    pointer-events: none;
  }

  /* ===== 灯笼 ===== */
  .lantern {
    position: absolute;
    top: 0;
    width: 76px;
    z-index: 2;
    pointer-events: none;
    transform-origin: 50% 0;
    animation: swing 4.6s ease-in-out infinite;
  }
  .lantern.l1 { left: 6%; animation-delay: -.6s; }
  .lantern.l2 { right: 6%; animation-delay: -2.2s; animation-duration: 5.4s; }

  .lantern .cord {
    width: 2px; height: 68px; margin: 0 auto;
    background: linear-gradient(to bottom, rgba(255,215,94,.15), #ffd75e);
  }
  .lantern .cap {
    width: 34px; height: 8px; margin: 0 auto;
    border-radius: 3px;
    background: linear-gradient(#ffe08a, #b8860b);
    box-shadow: 0 0 10px rgba(255,200,80,.6);
  }
  .lantern .body {
    position: relative;
    width: 76px; height: 62px;
    border-radius: 50%;
    background: radial-gradient(circle at 32% 28%, #ff8a80 0%, #e53935 45%, #8e0000 100%);
    box-shadow:
      0 0 34px rgba(255, 82, 82, .75),
      inset 0 -8px 18px rgba(0, 0, 0, .35),
      inset 0 6px 14px rgba(255, 200, 150, .45);
    display: flex; align-items: center; justify-content: center;
    color: #ffe082;
    font-size: 26px;
    font-weight: 700;
    font-family: "STKaiti", "KaiTi", "Songti SC", serif;
  }
  .lantern .body::before {
    content: "";
    position: absolute; inset: 0;
    border-radius: 50%;
    background: repeating-linear-gradient(90deg, rgba(0,0,0,.18) 0 1px, transparent 1px 10px);
    opacity: .55;
  }
  .lantern .tassel {
    width: 4px; height: 38px; margin: 0 auto;
    border-radius: 2px;
    background: linear-gradient(#ffd75e, #ff9d2e, rgba(255,157,46,0));
  }

  @keyframes swing {
    0%, 100% { transform: rotate(-4deg); }
    50%      { transform: rotate(4deg); }
  }

  /* ===== 主文字 ===== */
  .stage {
    position: relative;
    z-index: 3;
    text-align: center;
    padding: 0 20px;
  }

  .title {
    font-size: clamp(52px, 13vw, 168px);
    font-weight: 900;
    letter-spacing: .12em;
    text-indent: .12em;
    background: linear-gradient(180deg, #fff8dc 0%, #ffd75e 34%, #ff9d2e 62%, #e63946 100%);
    -webkit-background-clip: text;
    background-clip: text;
    color: transparent;
    animation:
      pop .9s cubic-bezier(.2, .85, .3, 1.25) both,
      glow 2.6s ease-in-out .9s infinite;
  }

  @keyframes pop {
    from { opacity: 0; transform: scale(.55) translateY(24px); }
    to   { opacity: 1; transform: scale(1) translateY(0); }
  }

  @keyframes glow {
    0%, 100% { filter: drop-shadow(0 0 14px rgba(255, 180, 60, .55)); }
    50%      { filter: drop-shadow(0 0 40px rgba(255, 140, 40, .95)); }
  }

  .sub {
    margin-top: 8px;
    font-size: clamp(13px, 2.2vw, 22px);
    letter-spacing: .35em;
    text-indent: .35em;
    color: #ffd75e;
    text-shadow: 0 0 18px rgba(255, 180, 60, .6);
    animation: fadeUp .9s .5s both;
  }

  .wish {
    margin-top: 20px;
    font-size: clamp(15px, 2.6vw, 24px);
    letter-spacing: .18em;
    text-indent: .18em;
    color: rgba(255, 255, 255, .88);
    text-shadow: 0 2px 16px rgba(0, 0, 0, .6);
    animation: fadeUp 1s .85s both;
  }

  @keyframes fadeUp {
    from { opacity: 0; transform: translateY(14px); }
    to   { opacity: 1; transform: translateY(0); }
  }

  .hint {
    position: fixed;
    left: 0; right: 0; bottom: 24px;
    z-index: 3;
    text-align: center;
    font-size: 13px;
    letter-spacing: .1em;
    color: rgba(255, 255, 255, .45);
    animation: fadeUp 1s 1.9s both;
  }

  /* 移动端适配 */
  @media (max-width: 640px) {
    .lantern { width: 54px; }
    .lantern .cord { height: 46px; }
    .lantern .cap { width: 26px; height: 6px; }
    .lantern .body { width: 54px; height: 46px; font-size: 18px; }
    .lantern .tassel { height: 28px; }
    .lantern.l1 { left: 3%; }
    .lantern.l2 { right: 3%; }
  }
</style>
</head>
<body>

  <canvas id="fw"></canvas>

  <div class="lantern l1">
    <div class="cord"></div>
    <div class="cap"></div>
    <div class="body">新</div>
    <div class="cap"></div>
    <div class="tassel"></div>
  </div>

  <div class="lantern l2">
    <div class="cord"></div>
    <div class="cap"></div>
    <div class="body">春</div>
    <div class="cap"></div>
    <div class="tassel"></div>
  </div>

  <main class="stage">
    <h1 class="title">新年快乐</h1>
    <p class="sub">HAPPY NEW YEAR · <span id="year">2026</span></p>
    <p class="wish">愿新岁胜旧年，所求皆如愿</p>
  </main>

  <div class="hint">点击屏幕任意位置，为新年放一朵烟花</div>

<script>
(function () {
  'use strict';

  var canvas = document.getElementById('fw');
  var ctx = canvas.getContext('2d');
  var dpr = Math.min(window.devicePixelRatio || 1, 2);
  var W = 0, H = 0;

  function resize() {
    W = window.innerWidth;
    H = window.innerHeight;
    canvas.width = Math.round(W * dpr);
    canvas.height = Math.round(H * dpr);
    canvas.style.width = W + 'px';
    canvas.style.height = H + 'px';
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  }
  resize();
  window.addEventListener('resize', resize);

  // 年份自动更新
  document.getElementById('year').textContent = new Date().getFullYear();

  var COLORS = ['#ff4d6d', '#ffd166', '#06d6a0', '#4cc9f0', '#f72585', '#ff9e00', '#ffffff', '#c77dff'];
  var rand = function (a, b) { return a + Math.random() * (b - a); };
  var pick = function (arr) { return arr[(Math.random() * arr.length) | 0]; };

  var particles = [];
  var rockets = [];

  // 爆炸
  function burst(x, y, count, power) {
    var main = pick(COLORS);
    for (var i = 0; i < count; i++) {
      var angle = Math.random() * Math.PI * 2;
      var speed = rand(0.6, 5.5) * power;
      var life = Math.round(rand(55, 115));
      particles.push({
        x: x, y: y,
        vx: Math.cos(angle) * speed,
        vy: Math.sin(angle) * speed,
        life: life,
        max: life,
        r: rand(1, 2.4),
        color: Math.random() < 0.3 ? pick(COLORS) : main
      });
    }
  }

  // 发射
  function launch(tx, ty) {
    rockets.push({
      sx: tx + rand(-90, 90),
      sy: H + 20,
      tx: tx,
      ty: ty,
      t: 0,
      dur: Math.round(rand(42, 66)),
      color: pick(COLORS)
    });
  }

  function frame() {
    // 用 destination-out 擦除，保留拖尾效果
    ctx.globalCompositeOperation = 'destination-out';
    ctx.fillStyle = 'rgba(0, 0, 0, 0.13)';
    ctx.fillRect(0, 0, W, H);
    ctx.globalCompositeOperation = 'lighter';

    // 上升的火箭
    for (var i = rockets.length - 1; i >= 0; i--) {
      var r = rockets[i];
      r.t++;
      var k = r.t / r.dur;
      r.x = r.sx + (r.tx - r.sx) * k;
      r.y = r.sy + (r.ty - r.sy) * k;

      ctx.globalAlpha = 1;
      ctx.beginPath();
      ctx.arc(r.x, r.y, 2.2, 0, Math.PI * 2);
      ctx.fillStyle = r.color;
      ctx.fill();

      if (r.t >= r.dur) {
        burst(r.tx, r.ty, Math.round(rand(70, 130)), rand(0.8, 1.5));
        rockets.splice(i, 1);
      }
    }

    // 爆炸粒子
    for (var j = particles.length - 1; j >= 0; j--) {
      var p = particles[j];
      p.vx *= 0.985;
      p.vy = p.vy * 0.985 + 0.045;   // 重力
      p.x += p.vx;
      p.y += p.vy;
      p.life--;

      if (p.life <= 0) {
        particles.splice(j, 1);
        continue;
      }

      var a = p.life / p.max;
      ctx.globalAlpha = a;
      ctx.fillStyle = p.color;
      ctx.beginPath();
      ctx.arc(p.x, p.y, p.r * a + 0.5, 0, Math.PI * 2);
      ctx.fill();
    }

    ctx.globalAlpha = 1;
    requestAnimationFrame(frame);
  }

  // 自动放烟花
  function auto() {
    launch(rand(W * 0.15, W * 0.85), rand(H * 0.10, H * 0.45));
    setTimeout(auto, rand(500, 1400));
  }

  // 点击放烟花
  window.addEventListener('pointerdown', function (e) {
    launch(e.clientX, e.clientY);
  });

  frame();
  auto();
})();
</script>
</body>
</html>
