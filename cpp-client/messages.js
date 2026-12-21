(() => {
 if(window.DGChat)return;
 const delay=ms=>new Promise(resolve=>setTimeout(resolve,ms));
 const fiberValue=(element,name)=>{let key=Object.keys(element||{}).find(key=>key.startsWith('__reactFiber'));let node=key&&element[key];for(let i=0;node&&i<12;i++,node=node.return)if(node.memoizedProps&&node.memoizedProps[name])return node.memoizedProps[name];return null;};
 const conversations=()=>[...document.querySelectorAll('[data-e2e="conversation-item"]')].filter(element=>!element.closest('[class*="StrangerConversationList"]'));
 const conversationID=element=>{
  const c=fiberValue(element,'conversation');
  return String(c?.id||element.getAttribute('data-id')||(element.innerText||'').split('\n')[0]);
 };
 const conversationTitle=()=>document.querySelector(
  '#ei-conversation-header-info [class*="RightPanelHeadertitle"], [class*="RightPanelHeaderconvHeader"] [class*="RightPanelHeadertitle"]'
 )||document.getElementById('ei-conversation-header-info');
 const conversationName=row=>row.querySelector('[class*="conversationConversationItemtitle"]')?.textContent?.trim()||
   (row.innerText||'').split('\n')[0].trim();
 const activeID=()=>{
  const title=conversationTitle();
  const header=document.getElementById('ei-conversation-header-info')||document.querySelector('[class*="RightPanelHeaderconvHeader"]');
  const input=document.querySelector('[class*="messageMsgInputinputRow"] [contenteditable]');
  return fiberValue(header,'conversation')?.id??fiberValue(input,'conversation')?.id??
   fiberValue(messageList(),'conversation')?.id??fiberValue(title,'conversation')?.id??fiberValue(panel(),'conversation')?.id;
 };
 const currentConversation=(params,allowName)=>{
  const viewID=activeID();
  if(viewID!=null)return String(viewID)===params.id;
  const rows=conversations();
  const selected=rows.filter(row=>row.getAttribute('aria-selected')==='true'||/(?:isSelected|itemActive|itemSelected|isActive)/i.test(row.className));
  const displayed=conversationTitle()?.textContent?.trim();
  const name=params.name?.trim();
  if(selected.length===1){
   if(conversationID(selected[0])!==params.id)return false;
   return displayed?displayed===name:allowName&&!!(messageList()||inputRow());
  }
  if(!allowName||!name||displayed!==name)return false;
  const named=rows.filter(row=>conversationName(row)===name);
  return named.length===1&&conversationID(named[0])===params.id;
 };
 const selectConversation=async (params,request)=>{
  const find=()=>{
   const rows=conversations();
   const exact=rows.filter(row=>conversationID(row)===params.id);
   if(exact.length===1)return exact[0];
   const named=rows.filter(row=>conversationName(row)===params.name&&
    (params.id===params.name||!fiberValue(row,'conversation')?.id));
   const sameAvatar=named.filter(row=>params.avatar&&row.querySelector('img')?.src===params.avatar);
   if(sameAvatar.length===1)return sameAvatar[0];
   return named.length===1?named[0]:null;
  };
  let row=find();
  if(!row){
   const wrapper=document.querySelector('[class*="ConversationListwrapper"]');
   const scroll=wrapper&&[wrapper,...wrapper.querySelectorAll('div')].find(view=>view.scrollHeight>view.clientHeight+5);
   if(scroll){
    scroll.scrollTop=0;
    for(let page=0;page<32&&!row;page++){
     scroll.dispatchEvent(new Event('scroll',{bubbles:true}));
     await delay(140);
     if(request!==window.__dgOpenRequest)return false;
     row=find();
     if(row||scroll.scrollTop+scroll.clientHeight>=scroll.scrollHeight-2)break;
     scroll.scrollTop+=Math.max(160,scroll.clientHeight*.8);
    }
   }
  }
  if(!row||request!==window.__dgOpenRequest)return false;
  // DouDuo follows the website's mouse-down interaction when choosing a conversation.
  row.dispatchEvent(new MouseEvent('mousedown',{bubbles:true,button:0}));
  return true;
 };
 const messageRows=()=>{
  const panel=document.querySelector('[class*="messageMessageListlist"]')||document;
  const rows=[...panel.querySelectorAll('[data-e2e="message-item"]')];
  return rows.length||panel===document?rows:[...panel.querySelectorAll('[data-message-id], [class*="MessageItemwrapper"], .bubble')];
 };
 const decoded=message=>{try{return message?.parsedContent||JSON.parse(message?.content||'{}')||{};}catch(_){return {};}};
 const photo=element=>{const images=[...element.querySelectorAll('img')].filter(image=>!/avatar|emoji/i.test(String(image.className))&&image.naturalWidth>50);const image=images[0];if(!image)return '';if(/^https?:/.test(image.src)||image.src.startsWith('data:image/'))return image.src;try{const canvas=document.createElement('canvas');const scale=Math.min(1,900/Math.max(image.naturalWidth,image.naturalHeight));canvas.width=image.naturalWidth*scale;canvas.height=image.naturalHeight*scale;canvas.getContext('2d').drawImage(image,0,0,canvas.width,canvas.height);return canvas.toDataURL('image/jpeg',.8);}catch(_){return '';}};
 const messageText=message=>{
  const content=decoded(message);
  return typeof content.text==='string'?content.text:typeof message.text==='string'?message.text:'';
 };
 const ownMessage=(element,message,uid)=>{
  const sender=String(message.sender||message.senderId||message.senderUid||'');
  return message.isSelf===true||message.isMe===true||!!(uid&&sender===uid)||
   /message-item.*right|selfMessage|isSelf|messageItemSelf/i.test(element.className);
 };
 const readMessages=(uid)=>messageRows().slice(-150).map((element,index)=>{
  const message=fiberValue(element,'message')||{};
  return {id:String(message.serverId||message.clientId||message.id||element.getAttribute('data-message-id')||index),
   text:messageText(message)||element.innerText?.trim()||'',image:photo(element),mine:ownMessage(element,message,uid)};
 }).filter(item=>item.text||item.image);
 const panel=()=>document.querySelector('[class*="componentsRightPanelwrapper"]');
 const inputRow=()=>document.querySelector('[class*="messageMsgInputinputRow"]');
 const messageList=()=>document.querySelector('[class*="messageMessageListwrapper"],[class*="messageMessageListlist"]');
 let viewport,previousViewport;
 let stopWatchingOutgoing;
 const spiderText=text=>/^(?:mj|蜘蛛侠|小蜘蛛)$/i.test(text.trim());
 const confirmedID=message=>{
  const id=String(message.serverId??message.serverMessageId??message.server_id??'');
  return id && id!=='0' && !id.startsWith('-') ? id : '';
 };
 const watchOutgoing=params=>{
  let pending=[], poll=0;
  const current=()=>{
   const displayed=activeID();
   return window.__dgChatID===params.id&&(displayed==null||String(displayed)===params.id);
  };
  const recent=()=>messageRows().slice(-40).map(element=>[element,fiberValue(element,'message')||{}]);
  const check=()=>{
   pending=pending.filter(draft=>draft.expires>Date.now());
   if(pending.length&&current()){
    for(const [element,message] of recent()){
     const id=confirmedID(message),text=messageText(message).trim();
     const sender=String(message.sender||message.senderId||message.senderUid||'');
     if(!id||(sender&&params.uid&&sender!==params.uid)||
        !ownMessage(element,message,params.uid)||!spiderText(text))continue;
     const draft=pending.findIndex(item=>item.text.toLowerCase()===text.toLowerCase()&&!item.baseline.has(id));
     if(draft<0)continue;
     for(const item of pending)item.baseline.add(id);
     pending.splice(draft,1);
     window.webkit?.messageHandlers?.dgOutgoingSpider?.postMessage(text);
    }
   }
   if(!pending.length&&poll){clearInterval(poll);poll=0;}
  };
  const capture=event=>{
   if(!event.isTrusted||!current()||!event.target?.closest)return;
   const row=inputRow(),editor=row?.querySelector('[contenteditable="true"]');
   if(!editor)return;
   if(event.type==='keydown'){
    if(event.key!=='Enter'||event.shiftKey||event.isComposing||event.keyCode===229||!editor.contains(event.target))return;
   }else{
    const composer=row.closest('[class*="componentsRightPanelinputArea"]')||row;
    const button=event.target.closest('button,[role="button"],[data-e2e*="send" i],[class*="sendButton" i],[class*="sendBtn" i]');
    if(!button||!composer.contains(button)||editor.contains(button))return;
   }
   const text=(editor.innerText||editor.textContent||'').trim();
   if(!spiderText(text))return;
   const now=Date.now();
   if(pending.some(item=>item.text===text&&now-item.created<200))return;
   const baseline=new Set(recent().map(([,message])=>confirmedID(message)).filter(Boolean));
   pending.push({text,baseline,created:now,expires:now+12000});
   if(pending.length>8)pending.shift();
   if(!poll)poll=setInterval(check,220);
  };
  document.addEventListener('keydown',capture,true);
  document.addEventListener('click',capture,true);
  return ()=>{
   document.removeEventListener('keydown',capture,true);
   document.removeEventListener('click',capture,true);
   clearInterval(poll);
  };
 };
 const close=()=>{
  stopWatchingOutgoing?.();
  stopWatchingOutgoing=null;
  window.__dgOpenRequest=(window.__dgOpenRequest||0)+1;
  window.__dgChatID=null;
  document.getElementById('dg-chat-only')?.remove();
  document.querySelectorAll('.dg-chat-sibling').forEach(node=>node.classList.remove('dg-chat-sibling'));
  if(viewport){
   if(previousViewport==null)viewport.remove();
   else viewport.setAttribute('content',previousViewport);
   viewport=null;
  }
  window.dispatchEvent(new Event('resize'));
 };
 const showThread=()=>{
  // Keep the site's message list, scroll container, editor and actions in one live panel.
  const entry=document.querySelector('[class*="componentsEntrywrapper"]');
  viewport=document.querySelector('meta[name="viewport"]');
  previousViewport=viewport?.getAttribute('content');
  if(!viewport){
   viewport=document.createElement('meta');
   viewport.name='viewport';
   document.head.append(viewport);
  }
  viewport.content='width=device-width,initial-scale=1,viewport-fit=cover';
  const style=document.createElement('style');
  style.id='dg-chat-only';
  style.textContent=`
   html,body { width:100%!important; min-width:0!important; margin:0!important; height:100%!important; overflow:hidden!important; }
   .dg-chat-sibling,#douyin-temp-sidebar,[class*="componentsEntrywrapper"] > .semi-resizable-resizable {
    display:none!important;
   }
   :is(.chatLight,.chatDark),[class*="componentsEntrywrapper"] {
    position:fixed!important; inset:0!important; width:100%!important; min-width:0!important;
    height:100%!important; max-height:none!important; margin:0!important; border:0!important;
    border-radius:0!important; box-sizing:border-box!important;
   }
   [class*="componentsRightPanelwrapper"] {
    flex:1!important; width:100%!important; max-width:none!important; min-width:0!important;
    height:100%!important; min-height:0!important;
   }
   [class*="componentsRightPanelnotHeaderArea"],[class*="messageMessageListwrapper"] {
    flex:1!important; min-height:0!important; min-width:0!important;
   }
   [class*="componentsRightPanelinputArea"] { padding:6px 10px!important; box-sizing:border-box!important; }
   [class*="messageMsgInputinputRow"] { padding:4px 8px!important; min-height:44px!important; box-sizing:border-box!important; }
   [class*="messageEditorimChatEditorContainer"] { min-width:0!important; flex:1!important; }
   [class*="messageEditorinputArea"] { max-height:130px!important; min-height:28px!important; overflow-y:auto!important; }
   [class*="messageMsgInputinputAction"] { flex-shrink:0!important; }
   [contenteditable="true"] { font-size:16px!important; }
  `;
  document.head.append(style);
  for(let node=entry;node?.parentElement&&node!==document.body;node=node.parentElement){
   for(const other of node.parentElement.children){
    if(other!==node&&!['STYLE','SCRIPT','LINK','META'].includes(other.tagName))
     other.classList.add('dg-chat-sibling');
   }
  }
  window.dispatchEvent(new Event('resize'));
 };
 const readSnapshot=params=>{
  try{return readMessages(params.uid||'');}catch(_){return [];}
 };
 const openThread=async params=>{
  close();
  const request=window.__dgOpenRequest;
  for(let attempt=0;attempt<20&&!conversations().length;attempt++){
   await delay(100);
   if(request!==window.__dgOpenRequest)return {cancelled:true};
  }
  const oldList=messageList(),oldInput=inputRow(),oldTitle=conversationTitle()?.textContent?.trim();
  const oldMessage=oldList?.querySelector('[data-e2e="message-item"]');
  const selectedID=activeID();
  const alreadyOpen=!!(oldList||oldInput)&&(selectedID!=null
   ?String(selectedID)===params.id
   :window.__dgLastOpenID===params.id&&currentConversation(params,true));
  if(!alreadyOpen&&!await selectConversation(params,request))
   return {error:'找不到该会话，请刷新会话列表',reason:'row_missing'};
  for(let attempt=0;attempt<32;attempt++){
   await delay(100);
   if(request!==window.__dgOpenRequest)return {cancelled:true};
   const list=messageList(),input=inputRow(),title=conversationTitle()?.textContent?.trim();
   if(!list&&!input&&!panel())continue;
   const changed=list!==oldList||input!==oldInput||title!==oldTitle||
    oldMessage!==list?.querySelector('[data-e2e="message-item"]');
   const verified=currentConversation(params,alreadyOpen||changed||attempt>=4);
   // A rendered chat can lack a machine-readable header. Keep the official
   // header and composer visible, and cache only an identified conversation.
   const suppliedID=activeID();
   if(suppliedID!=null&&String(suppliedID)!==params.id)continue;
   if(!verified&&(!changed||!list||attempt<4))continue;
   if(!alreadyOpen&&!changed&&attempt<4)continue;
   if(!list&&!input&&attempt<10)continue;
   showThread();
   window.__dgLastOpenID=window.__dgChatID=params.id;
   await delay(100);
   if(request!==window.__dgOpenRequest)return {cancelled:true};
   const latest=activeID();
   if(latest!=null&&String(latest)!==params.id){
    close();
    return {error:'会话已切换，请重新打开',reason:'chat_changed'};
   }
   const confirmed=currentConversation(params,true);
   stopWatchingOutgoing=watchOutgoing(params);
   return {live:true,verified:confirmed,items:confirmed?readSnapshot(params):[]};
  }
  return {error:'会话未能打开，点右上角重试',reason:conversationTitle()?'identity_unconfirmed':'header_missing'};
 };
 window.DGChat={close,async request(action,params={}){
  try{
   if(!location.pathname.startsWith('/chat')||(!conversations().length&&document.querySelector('[data-e2e="login-modal"],[class*="login-mask"]')))
    return {error:'私信页面需要重新登录',requiresLogin:true};
   if(action==='list'){
    const rows=conversations();const items=rows.map(element=>{const c=fiberValue(element,'conversation')||{};const name=conversationName(element);
     const badges=[...element.querySelectorAll('[class*="unread" i],[class*="badge-count" i],.semi-badge-dot')];
     const badge=badges.find(node=>{const rect=node.getBoundingClientRect(),style=getComputedStyle(node);return rect.width>0&&rect.height>0&&style.display!=='none'&&style.visibility!=='hidden'&&node.textContent.trim()!=='0';});
     const count=[c.unreadCount,c.unread_count,c.unReadCount,c.unreadMessageCount,c.unread_message_count,badge?.textContent].map(Number).filter(Number.isFinite);
     const unreadCount=Math.max(0,...count),unread=unreadCount>0||!!badge||c.hasUnread===true||c.has_unread===true;
     const last=c.lastMessage??c.last_message??c.lastMessageInfo;
     const revision=String(last?.serverId??last?.server_id??last?.id??c.lastMessageIndex??c.last_message_index??c.lastMessageTime??'');
     return {id:conversationID(element),name,avatar:element.querySelector('img')?.src||'',preview:element.querySelector('[class*="HinttextBox"],[class*="ConversationItemDescleft"]')?.textContent?.trim()||'',badge:unreadCount?String(unreadCount):'',unreadCount,unread,revision,time:element.querySelector('[class*="timeStr"],[class*="TimeStr"]')?.textContent?.trim()||''};}).filter(row=>row.id&&row.name);return {items,ready:rows.length>0||!!document.querySelector('[class*="ConversationListwrapper"]')};
   }
   if(action==='open')return await openThread(params);
   if(action==='messages'){
    if(window.__dgChatID!==params.id)return {error:'会话已变化，请重新打开',reason:'chat_changed'};
    const verified=currentConversation(params,true);
    return {live:true,verified,items:verified?readSnapshot(params):[]};
   }
   return {error:'暂不支持此操作'};
  }catch(error){return {error:action==='list'?'私信列表读取失败，请刷新':'聊天记录读取失败，请刷新'};}
 }};
})();
