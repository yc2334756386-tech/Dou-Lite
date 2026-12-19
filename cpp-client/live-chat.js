// Observe the public rows rendered by Douyin. Keep its own composer for sending.
(() => {
  if (location.hostname !== 'live.douyin.com') return;
  const bridge = window.webkit?.messageHandlers?.liveChatReady;
  if (!bridge) return;

  const selectors = {
    panel: '[data-e2e="live-chat-panel"], .pXlzZ0Eg',
    composer: '[data-e2e="live-chatting"], textarea[placeholder*="评论"], textarea[placeholder*="说点"]',
    name: '.hts-live-text-user, [data-e2e="live-chat-user"], [data-e2e="chat-user"]',
    row: '[data-message-id], [data-msg-id], [data-e2e="live-chat-message"], [role="listitem"]'
  };
  const state = new WeakMap();
  const sentIDs = new Set();
  let sequence = 0, previous = '', previousPanel, previousComposer, scheduled = false;

  const style = document.createElement('style');
  style.textContent = `
    html.dg-live-chat, html.dg-live-chat body { background:transparent!important; overflow:hidden!important }
    html.dg-live-chat body * { visibility:hidden!important }
    html.dg-live-chat [data-dg-live-composer], html.dg-live-chat [data-dg-live-composer] * { visibility:visible!important }
    html.dg-live-chat [data-dg-live-composer] {
      position:fixed!important; left:0!important; right:0!important; bottom:0!important;
      width:auto!important; min-height:41px!important; margin:0!important; box-sizing:border-box!important;
      border-radius:20px!important; background:rgba(120,120,128,.14)!important; color:CanvasText!important;
      z-index:2147483641!important;
    }
    html.dg-live-chat [data-dg-live-composer] input, html.dg-live-chat [data-dg-live-composer] textarea,
    html.dg-live-chat [data-dg-live-composer] [contenteditable="true"] { font-size:16px!important }
  `;
  (document.head || document.documentElement).appendChild(style);
  document.documentElement.classList.add('dg-live-chat');

  const clean = value => String(value || '').replace(/\s+/g, ' ').trim();
  function chatRow(name, panel) {
    const identified = name.closest(selectors.row);
    if (identified && panel.contains(identified) && identified.querySelectorAll(selectors.name).length === 1) return identified;
    let node = name.parentElement;
    for (let depth = 0; node && node !== panel && depth < 5; ++depth, node = node.parentElement) {
      if (node.querySelectorAll(selectors.name).length !== 1) break;
      const text = clean(node.textContent), author = clean(name.textContent);
      if (text.startsWith(author) && text.slice(author.length).replace(/^[\s:：]+/, '').length) return node;
    }
    return null;
  }

  function readRow(row, name) {
    if (!row || row.closest('[data-dg-live-composer]')) return null;
    const bodyNode = row.querySelector('[data-e2e="chat-content"], [data-e2e="live-chat-content"]') || row;
    const pieces = [];
    const walker = document.createTreeWalker(bodyNode, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT);
    for (let node = walker.nextNode(); node && pieces.length < 100; node = walker.nextNode()) {
      if (name && (node === name || name.contains(node))) continue;
      if (node.nodeType === Node.TEXT_NODE) pieces.push(node.nodeValue);
      else if (node instanceof HTMLImageElement) pieces.push(node.alt || '');
    }
    let author = clean(name?.textContent).replace(/[\s:：]+$/, ''), text = clean(pieces.join('')).replace(/^[\s:：]+/, '');
    if (!author) {
      const split = text.match(/^([^：:]{1,35})[：:]\s*(.+)$/);
      if (!split) return null;
      author = clean(split[1]);
      text = clean(split[2]);
    }
    if (!author || !text || text.length > 400 || author.length > 50) return null;
    const key = author + '\n' + text;
    if (state.get(row) === key) return null;
    state.set(row, key);
    const id = row.dataset.messageId || row.dataset.msgId;
    if (id && sentIDs.has(id)) return null;
    if (id) {
      sentIDs.add(id);
      if (sentIDs.size > 600) sentIDs.delete(sentIDs.values().next().value);
    }
    return {id: id || 'dom-' + (++sequence), author, text};
  }

  function scan() {
    const root = document.querySelector('[data-e2e="living-container"]');
    const editor = root?.querySelector(selectors.composer);
    const panel = root?.querySelector(selectors.panel) || editor?.closest('aside, [role="complementary"]');
    const composer = editor?.closest('.pf4KC0Ep, [data-e2e="live-chatting"]') || editor || panel?.querySelector('.bWgCussm');
    if (composer !== previousComposer) {
      previousComposer?.removeAttribute('data-dg-live-composer');
      composer?.setAttribute('data-dg-live-composer', '');
      previousComposer = composer;
    }
    const availability = (panel ? 'read:' : 'waiting:') + (composer ? 'write' : 'unavailable');
    if (availability !== previous || panel !== previousPanel) {
      bridge.postMessage({kind:'state', ready:!!panel, composer:!!composer});
      previous = availability; previousPanel = panel;
    }
    if (!panel) return;
    const batches = [], rows = new Set();
    for (const name of Array.from(panel.querySelectorAll(selectors.name)).slice(-100)) {
      const row = chatRow(name, panel);
      if (row) rows.add(row);
      const item = readRow(row, name);
      if (item) batches.push(item);
    }
    for (const row of Array.from(panel.querySelectorAll(selectors.row)).slice(-70)) {
      if (rows.has(row)) continue;
      const item = readRow(row, row.querySelector(selectors.name));
      if (item) batches.push(item);
    }
    if (batches.length) bridge.postMessage({kind:'rows', rows:batches.slice(-45)});
  }

  const observer = new MutationObserver(() => {
    if (scheduled) return;
    scheduled = true;
    setTimeout(() => { scheduled = false; scan(); }, 160);
  });
  document.addEventListener('play', event => {
    if (event.target instanceof HTMLMediaElement) {
      event.target.muted = true;
      if (event.target instanceof HTMLVideoElement) event.target.pause();
    }
  }, true);
  observer.observe(document.body || document.documentElement, {childList:true,characterData:true,subtree:true});
  scan();
})();
