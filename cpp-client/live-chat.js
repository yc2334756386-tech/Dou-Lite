// Keep the official public chat and its composer in the room's lower panel.
(() => {
  if (location.hostname !== 'live.douyin.com') return;
  let panel;
  const style = document.createElement('style');
  style.textContent = `
    html.dg-live-chat, html.dg-live-chat body { background:transparent!important; overflow:hidden!important }
    html.dg-live-chat body * { visibility:hidden!important }
    html.dg-live-chat [data-dg-live-panel], html.dg-live-chat [data-dg-live-panel] * { visibility:visible!important }
    html.dg-live-chat [data-dg-live-panel] {
      display:flex!important; flex-direction:column!important;
      position:fixed!important; inset:0!important; width:100vw!important; height:100dvh!important;
      max-width:none!important; max-height:none!important; margin:0!important; padding:6px 12px 55px!important;
      box-sizing:border-box!important; z-index:2147483640!important; background:transparent!important; border:0!important;
    }
    html.dg-live-chat [data-dg-live-composer], html.dg-live-chat [data-dg-live-composer] * { visibility:visible!important }
    html.dg-live-chat [data-dg-live-composer] {
      position:fixed!important; left:12px!important; right:12px!important; bottom:5px!important;
      width:auto!important; min-height:41px!important; box-sizing:border-box!important;
      border-radius:20px!important; background:rgba(120,120,128,.14)!important; color:CanvasText!important;
      z-index:2147483641!important;
    }
    html.dg-live-chat [data-dg-live-panel] .hts-live-text-user { color:GrayText!important }
    html.dg-live-chat [data-dg-live-panel] input, html.dg-live-chat [data-dg-live-panel] textarea,
    html.dg-live-chat [data-dg-live-composer] input, html.dg-live-chat [data-dg-live-composer] textarea,
    html.dg-live-chat [data-dg-live-composer] [contenteditable="true"] { font-size:16px!important; color:CanvasText!important }
  `;
  (document.head || document.documentElement).appendChild(style);
  function discover() {
    const root = document.querySelector('[data-e2e="living-container"]');
    const editor = root?.querySelector('[data-e2e="live-chatting"], textarea[placeholder*="评论"], textarea[placeholder*="说点"]');
    const next = root?.querySelector('[data-e2e="live-chat-panel"], .pXlzZ0Eg') ||
      editor?.closest('aside, [role="complementary"]');
    if (next && (editor || next.children.length > 1) && next !== panel) {
      panel?.removeAttribute('data-dg-live-panel');
      panel = next;
      panel.setAttribute('data-dg-live-panel', '');
      document.documentElement.classList.add('dg-live-chat');
      window.webkit?.messageHandlers?.liveChatReady?.postMessage('ready');
    }
    const composer = editor?.closest('.pf4KC0Ep, [data-e2e="live-chatting"]') || editor || panel?.querySelector('.bWgCussm');
    if (panel && composer && !composer.hasAttribute('data-dg-live-composer')) {
      document.querySelector('[data-dg-live-composer]')?.removeAttribute('data-dg-live-composer');
      composer.setAttribute('data-dg-live-composer', '');
    }
    for (const video of document.querySelectorAll('video')) {
      video.muted = true;
      if (!video.paused) video.pause();
    }
  }
  let scheduled = false;
  const observer = new MutationObserver(() => {
    if (scheduled) return;
    scheduled = true;
    setTimeout(() => { scheduled = false; discover(); }, 200);
  });
  document.addEventListener('play', event => {
    if (event.target instanceof HTMLMediaElement) {
      event.target.muted = true;
      if (event.target instanceof HTMLVideoElement) event.target.pause();
    }
  }, true);
  observer.observe(document.body || document.documentElement, {childList:true,subtree:true});
  discover();
})();
