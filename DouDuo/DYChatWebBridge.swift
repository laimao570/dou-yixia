import Foundation
import WebKit

/// All mutations go through the official page's existing controls. A missing
/// control or an unconfirmed result is an error, never an optimistic success.
@MainActor
enum DYChatWebBridge {
    enum Action: String { case pin, unpin, delete, quitGroup }
    enum BridgeError: Error { case unavailable, reason(String) }

    static func snapshot(_ web: WKWebView, headerInset: CGFloat = 72) async -> DYChatChromeSnapshot? {
        guard let text = try? await web.callAsyncJavaScript(
            "document.documentElement.style.setProperty('--dd-header-inset', inset+'px'); return " + snapshotJS,
            arguments: ["inset": headerInset], contentWorld: .page) as? String,
              let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(DYChatChromeSnapshot.self, from: data)
    }

    /// 键盘弹出 / 收起时聊天网页会变矮 / 变高。浏览器默认按顶部对齐，变矮后最新几条消息就掉到输入框后面去了。
    /// 这里给消息列表挂一个尺寸监听：高度一变，就滚回「离底部同样远」的位置（停在最底就还在最底）。
    /// 只动滚动位置，不改消息内容；每个列表元素只挂一次。
    static func keepBottomAnchored(_ web: WKWebView) async {
        let status = (try? await web.callAsyncJavaScript(bottomAnchorJS, arguments: [:], contentWorld: .page)) as? String ?? "failed"
        // 真实网页的列表结构只能在真机上见到：状态变了记一笔（已挂上 / 找不到列表 / 网页自己会贴底）
        if status != "on", status != lastAnchorStatus {
            lastAnchorStatus = status
            DYLiveModel.log("DDCHATKB anchor " + status)
        }
    }
    private static var lastAnchorStatus = ""

    static let bottomAnchorJS = #"""
    const wrap = document.querySelector('[class*="messageMessageListwrapper"]');
    const list = wrap && [wrap, ...wrap.querySelectorAll('div')].find(e => /auto|scroll/.test(getComputedStyle(e).overflowY));
    if (!list) return 'no-list';
    if (list.__ddBottomAnchor) return 'on';
    // 倒序排列的列表浏览器自己就贴着底，不用管（它的滚动位置是反的，按下面的算法会算错）
    if (getComputedStyle(list).flexDirection === 'column-reverse') return 'reverse';
    list.__ddBottomAnchor = true;
    let height = list.clientHeight, gap = list.scrollHeight - list.scrollTop - height;
    list.addEventListener('scroll', () => {
      // 高度正在变的那一下（浏览器自己夹了一次滚动位置）不记，等尺寸监听处理完
      if (list.clientHeight === height) gap = list.scrollHeight - list.scrollTop - height;
    }, {passive: true});
    new ResizeObserver(() => {
      if (list.clientHeight === height) return;
      height = list.clientHeight;
      list.scrollTop = Math.max(0, list.scrollHeight - height - gap);
    }).observe(list);
    return 'installed';
    """#

    static func options(_ web: WKWebView, id: String) async throws -> [DYChatOption] {
        let text = try await web.callAsyncJavaScript(helpersJS + optionsJS, arguments: ["id": id], contentWorld: .page)
        guard let text = text as? String, let data = text.data(using: .utf8) else {
            DYLiveModel.log("DDCHATOPT none id=\(id.prefix(40))")
            throw BridgeError.unavailable
        }
        if let diag = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["diag"] as? String {
            DYLiveModel.log("DDCHATOPT fail id=\(id.prefix(40)) \(diag.prefix(1500))")
            // 大群（几百人）网页头部没有设置入口，点群头像只会去群主页：改读会话列表的右键菜单（置顶 / 免打扰等）
            let menu = try await web.callAsyncJavaScript(helpersJS + listMenuJS, arguments: ["id": id, "pick": ""], contentWorld: .page)
            guard let menu = menu as? String, let md = menu.data(using: .utf8),
                  let rows = try? JSONDecoder().decode([DYChatOption].self, from: md), !rows.isEmpty else {
                DYLiveModel.log("DDCHATOPT menu-fail id=\(id.prefix(40)) raw=\(String(describing: menu).prefix(300))")
                throw BridgeError.unavailable
            }
            DYLiveModel.log("DDCHATOPT menu ok id=\(id.prefix(40)) rows=\(rows.map { "\($0.title)=\($0.checked.map(String.init) ?? "-")" }.joined(separator: "|"))")
            return rows
        }
        let rows = try JSONDecoder().decode([DYChatOption].self, from: data)
        DYLiveModel.log("DDCHATOPT ok id=\(id.prefix(40)) rows=\(rows.map(\.title).joined(separator: "|"))")
        return rows
    }

    static func performOption(_ option: DYChatOption, web: WKWebView, id: String) async throws {
        if option.id.hasPrefix("menu:") {
            let r = try await web.callAsyncJavaScript(helpersJS + listMenuJS,
                arguments: ["id": id, "pick": String(option.id.dropFirst(5))], contentWorld: .page)
            DYLiveModel.log("DDCHATOPT menu perform \(option.title) -> \(String(describing: r))")
            guard r as? Bool == true else { throw BridgeError.unavailable }
            return
        }
        let result = try await web.callAsyncJavaScript(helpersJS + performOptionJS,
            arguments: ["id": id, "optionID": option.id, "title": option.title], contentWorld: .page)
        guard result as? Bool == true else { throw BridgeError.unavailable }
    }

    static func closeOptions(_ web: WKWebView, id: String) async {
        _ = try? await web.callAsyncJavaScript(helpersJS + """
        if (window.__ddNativeChatID === id && document.querySelector('[class*="conversationConversationInfoopen"]')) {
            invoke(infoToggle());
        }
        window.__ddChatOptions = null;
        """, arguments: ["id": id], contentWorld: .page)
    }

    /// 退出群聊第一路：进会话内的群设置面板点「退出群聊」行（官方群面板本就有这一行，
    /// 见 DYMessageFixture 对照的网页结构）。列表右键菜单在真机上触发不到（Kai 两次 menu-missing），
    /// 面板行是普通点击，可靠得多。大群网页没有设置面板时返回 panel-missing，调用方走可见官方页兜底。
    static func quitGroupInChat(_ row: DYConversationRow, web: WKWebView) async throws {
        let result = try await web.callAsyncJavaScript(helpersJS + quitInChatJS,
            arguments: ["id": row.id, "name": row.name], contentWorld: .page)
        let code = result as? String ?? "unknown"
        DYLiveModel.log("DDQUIT in-chat result=\(code.prefix(200))")
        guard code == "ok" else { throw BridgeError.reason(code) }
    }

    /// 可见官方页兜底：定位并高亮这个群的会话行，返回 found / missing
    static func highlightConversation(_ row: DYConversationRow, web: WKWebView) async -> String {
        let r = try? await web.callAsyncJavaScript(helpersJS + locateRowJS,
            arguments: ["id": row.id, "name": row.name, "highlight": true], contentWorld: .page)
        return r as? String ?? "missing"
    }

    /// 兜底页轮询：会话行还在不在（用户手动退出后行会消失）
    static func conversationPresent(_ row: DYConversationRow, web: WKWebView) async -> Bool {
        let r = try? await web.callAsyncJavaScript(helpersJS + locateRowJS,
            arguments: ["id": row.id, "name": row.name, "highlight": false], contentWorld: .page)
        return (r as? String) == "found"
    }

    static let locateRowJS = #"""
    const conversationOf = e => {
      let f=e[Object.keys(e).find(k=>k.startsWith('__reactFiber'))];
      for(let i=0;f && i<10;i++,f=f.return) if(f.memoizedProps?.conversation) return f.memoizedProps.conversation;
      return null;
    };
    const titleOf = e => (e.querySelector('[class*="conversationConversationItemtitle"],[class*="ConversationItemtitle"]')?.textContent || '').trim();
    const rows=[...document.querySelectorAll('[data-e2e="conversation-item"]')];
    let row=rows.find(e=>{const c=conversationOf(e); return c && 'conversation:'+c.id===id;})
      || (rows.filter(e=>titleOf(e)===name).length===1 ? rows.find(e=>titleOf(e)===name) : null);
    if (!row) {
      // 虚拟列表没渲染到这一行：滚一屏再找（兜底页轮询会反复调用，逐屏逼近）
      const wrap=document.querySelector('[class*="ConversationListwrapper"]');
      const scroll=wrap && [wrap,...wrap.querySelectorAll('div')].find(e=>e.scrollHeight>e.clientHeight+5);
      if (scroll && highlight) { scroll.scrollTop+=Math.max(200,scroll.clientHeight*0.8);
        scroll.dispatchEvent(new Event('scroll',{bubbles:true})); }
      return 'missing';
    }
    if (highlight) {
      row.scrollIntoView({block:'center'});
      row.style.outline='3px solid #fe2c55'; row.style.outlineOffset='-3px';
      row.style.background='rgba(254,44,85,0.12)';
    }
    return 'found';
    """#

    static let quitInChatJS = #"""
    if (window.__ddNativeChatID !== id) return 'not-in-chat';
    const quitRow = () => optionRows().find(e => /^(退出群聊|退出该群|离开群聊|解散群聊|退出并解散.*)$/.test(optionTitle(e)));
    const isOpen = () => !!document.querySelector('[class*="conversationConversationInfoopen"]') || rowsByText().length > 0;
    if (!isOpen()) {
      const toggle = infoToggle();
      if (!toggle) return 'panel-missing';
      invoke(toggle);
      for (let i=0;i<25 && !isOpen();i++) await sleep(120);
      if (!isOpen()) return 'panel-missing';
    }
    for (let i=0;i<30 && !optionRows().length;i++) await sleep(120);
    // 面板行可能要滚动才渲染（成员列表下面）：滚面板找退出行
    let target = quitRow();
    for (let i=0;i<12 && !target;i++) {
      const panel=document.querySelector('[class*="conversationConversationInfoopen"]') || optionRows()[0]?.parentElement;
      const scroller=panel && [panel,...panel.querySelectorAll('div')].find(e=>e.scrollHeight>e.clientHeight+5);
      if (!scroller) break;
      scroller.scrollTop+=Math.max(200,scroller.clientHeight*0.8);
      scroller.dispatchEvent(new Event('scroll',{bubbles:true}));
      await sleep(200); target=quitRow();
    }
    if (!target) return 'panel-no-quit:' + optionRows().map(e=>optionTitle(e)).join('|').slice(0,120);
    const targetTitle = optionTitle(target);
    const clickTarget=[target,...target.querySelectorAll('*')].find(e=>typeof props(e)?.onClick==='function') || target;
    invoke(clickTarget);
    // 官方二次确认「确认退出此群聊?」按钮文案「退出群聊」
    for (let i=0;i<40;i++) {
      await sleep(150);
      const dialogs=[...document.querySelectorAll('[role="dialog"],.semi-modal-content,.semi-modal,.semi-popconfirm')]
        .filter(e=>/退出|解散/.test(e.textContent));
      let clicked=false;
      for (const d of dialogs) {
        const btn=[...d.querySelectorAll('button,[role="button"],.semi-button')].find(e=>{
          const t=e.textContent.trim();
          return t && !/取消|关闭/.test(t) && /退出|解散|确定|确认/.test(t); });
        if (btn) { invoke(btn); clicked=true; break; }
      }
      if (clicked) {
        // 等面板关闭/会话切走作为完成信号；最长等 6 秒
        for (let j=0;j<40;j++) {
          await sleep(150);
          if (!isOpen() || window.__ddNativeChatID !== id) return 'ok';
        }
        return 'not-confirmed';
      }
      if (!isOpen()) return 'ok';
    }
    return 'confirm-missing';
    """#

    static func change(_ row: DYConversationRow, action: Action, web: WKWebView) async throws {
        let result = try await web.callAsyncJavaScript(helpersJS + conversationActionJS,
            arguments: ["id": row.id, "name": row.name, "avatar": row.avatar ?? "",
                        "stranger": row.stranger, "action": action.rawValue], contentWorld: .page)
        let code = result as? String ?? "unknown"
        DYLiveModel.log("DDCHGACT web action=\(action.rawValue) result=\(code.prefix(200))")
        guard code == "ok" else { throw BridgeError.reason(code) }
    }

    static let snapshotJS = #"""
    (() => {
      const header = document.querySelector('[class*="RightPanelHeaderconvHeader"]');
      if (!header || !window.__ddNativeChatID) return null;
      const streak = header.querySelector('[class*="commonStreakstreakContainer"]');
      const input = document.querySelector('[class*="messageMsgInputinputRow"]');
      const r = input?.getBoundingClientRect();
      if (r?.height > 0) document.documentElement.style.setProperty('--dd-composer-inset', (innerHeight-r.top+16)+'px');
      return JSON.stringify({
        id: window.__ddNativeChatID,
        streak: streak ? {text: streak.textContent.trim(), icon: streak.querySelector('img')?.src || null} : null
      });
    })()
    """#

    static let helpersJS = #"""
    const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
    const props = e => e && e[Object.keys(e).find(k => k.startsWith('__reactProps'))];
    const invoke = (e, event = 'onClick') => {
      if (!e) return false;
      const handler = props(e)?.[event];
      if (typeof handler === 'function') {
        handler({target:e,currentTarget:e,button:event === 'onContextMenu' ? 2 : 0,
          clientX:24,clientY:100,pageX:24,pageY:100,
          stopPropagation(){},preventDefault(){},nativeEvent:{stopImmediatePropagation(){},preventDefault(){}}});
        return true;
      }
      if (event === 'onClick') { e.dispatchEvent(new MouseEvent('click',{bubbles:true,cancelable:true})); return true; }
      e.dispatchEvent(new MouseEvent('contextmenu',{bubbles:true,cancelable:true,button:2,clientX:24,clientY:100}));
      return true;
    };
    // 单聊用头部「更多」图标开关设置面板；群聊头部没有这个图标，改点头部的群名区域
    const infoToggle = () => document.getElementById('ei-conversation-header-title-bar')
      || document.getElementById('ei-conversation-header-info')?.querySelector('[class*="RightPanelHeaderuser"]');
    // 群聊点群名打开的是另一种面板（class 跟单聊不同）：标准行找不到时，按「消息免打扰 / 置顶聊天」文字反推出那一列设置行
    const rowsByText = () => {
      const leaf = [...document.querySelectorAll('div,span,p')].find(e => e.children.length === 0
        && /^(消息免打扰|置顶聊天|聊天置顶|免打扰)$/.test(e.textContent.trim()) && e.getClientRects().length);
      if (!leaf) return [];
      for (let a = leaf; a && a !== document.body; a = a.parentElement) {
        const sibs = a.parentElement ? [...a.parentElement.children] : [];
        if (sibs.length >= 2 && sibs.filter(x => x.textContent.trim()).length >= 2) return sibs.filter(x => x.textContent.trim());
      }
      return [];
    };
    const optionRows = () => {
      const std = [...document.querySelectorAll('[class*="conversationConversationInfoopen"] [class*="ConversationInfoConversationInfoItemitemContainer"]')];
      return std.length ? std : rowsByText();
    };
    const optionTitle = e => (e.querySelector('[class*="ConversationInfoConversationInfoItemleftArea"]')
      || [...e.querySelectorAll('div,span,p')].find(x => x.children.length === 0 && x.textContent.trim()) || e)?.textContent?.trim() || '';
    const switchOf = e => e.querySelector('input[role="switch"], input[type="checkbox"], [role="switch"], [class*="semi-switch"]');
    const isChecked = c => c.tagName === 'INPUT' ? c.checked
      : (c.getAttribute('aria-checked') === 'true' || /checked/.test(typeof c.className === 'string' ? c.className : ''));
    """#

    static let optionsJS = #"""
    if (window.__ddNativeChatID !== id) return null;
    // 群聊头部结构跟单聊不一样，入口不止一个：按顺序挨个试，哪个点开面板就用哪个；
    // 面板开了但设置行还在加载（群聊要先拉成员）就多等一会
    const isOpen = () => !!document.querySelector('[class*="conversationConversationInfoopen"]') || rowsByText().length > 0;
    const header = document.querySelector('[class*="RightPanelHeaderconvHeader"]');
    // 只试一次官方入口（单聊「更多」/ 小群点群名）：大群网页压根没有设置入口，点群头像只会去群主页，
    // 别在这里挨个乱点浪费好几秒——直接回头让 Swift 改走会话列表菜单
    const toggle = infoToggle();
    const hasMore = !!document.getElementById('ei-conversation-header-title-bar');
    if (!isOpen()) {
      if (!toggle) return JSON.stringify({diag:'no-entry'});
      invoke(toggle);
      for (let i=0; i<(hasMore ? 15 : 6) && !isOpen(); i++) await sleep(100);
      if (!isOpen()) return JSON.stringify({diag:'no-panel more=' + hasMore});
    }
    for (let i=0; i<30 && !optionRows().length; i++) await sleep(100);
    if (window.__ddNativeChatID !== id) return null;
    if (!optionRows().length) return JSON.stringify({diag:'panel-empty'});
    const map = new Map();
    const rows = optionRows().map((e,index) => {
      const title = optionTitle(e);
      const key = index + ':' + title;
      const control = switchOf(e);
      map.set(key,e);
      return {id:key,title,checked:control ? isChecked(control) : null,
        disabled:!!(control?.disabled || control?.getAttribute('aria-disabled') === 'true')};
    }).filter(r=>r.title && r.title !== '设置管理员');
    window.__ddChatOptions = {id,rows:map};
    return JSON.stringify(rows);
    """#

    static let performOptionJS = #"""
    const state = window.__ddChatOptions;
    if (window.__ddNativeChatID !== id || state?.id !== id) return false;
    const row = state.rows.get(optionID);
    if (!row?.isConnected || optionTitle(row) !== title) return false;
    const control = switchOf(row);
    if (control) {
      if (control.disabled || control.getAttribute('aria-disabled') === 'true') return false;
      const before = isChecked(control);
      control.click();
      for (let i=0; i<20; i++) {
        await sleep(100);
        if (window.__ddNativeChatID !== id) return false;
        const row2 = optionRows().find(e=>optionTitle(e) === title);
        const current = row2 && switchOf(row2);
        if (current && isChecked(current) !== before) return true;
      }
      return false;
    }
    const target = [row,...row.querySelectorAll('*')].find(e=>typeof props(e)?.onClick === 'function');
    return target ? invoke(target) : false;
    """#

    /// 会话列表右键菜单当设置用（大群网页没有设置面板）。pick=="" 读出菜单项；否则点中菜单里文字为 pick 的那项
    static let listMenuJS = #"""
    const conversationOf = e => {
      let f=e[Object.keys(e).find(k=>k.startsWith('__reactFiber'))];
      for(let i=0;f && i<8;i++,f=f.return) if(f.memoizedProps?.conversation) return f.memoizedProps.conversation;
      return null;
    };
    const find = () => [...document.querySelectorAll('[data-e2e="conversation-item"]')]
      .find(e => { const c = conversationOf(e); return c && 'conversation:' + c.id === id; }) || null;
    const wrap = document.querySelector('[class*="ConversationListwrapper"]');
    const scroll = wrap && [wrap,...wrap.querySelectorAll('div')].find(e=>e.scrollHeight>e.clientHeight+5);
    const oldScroll = scroll?.scrollTop;
    const items = () => [...document.querySelectorAll('[class*="ConversationItemMenumenuItem"],[role="menuitem"],.semi-dropdown-item')]
      .filter(e => e.getClientRects().length && e.textContent.trim());
    const close = () => document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}));
    const openMenu = async row => {
      close(); await sleep(80);
      invoke(row,'onContextMenu');
      for (let i=0;i<12 && !items().length;i++) await sleep(100);
      return items();
    };
    // 「取消置顶 / 取消免打扰」= 开着；「置顶 / 免打扰」= 关着。删除、标为未读这类不放进设置
    const toggle = t => {
      const m = t.match(/^(取消)?(置顶聊天|置顶|消息免打扰|免打扰)$/);
      if (!m) return null;
      return {title: m[2].includes('置顶') ? '置顶聊天' : '消息免打扰', on: !!m[1]};
    };
    document.documentElement.dataset.ddRowAction = 'true';
    try {
      let row = find();
      if (!row && scroll) {
        scroll.scrollTop=0;scroll.dispatchEvent(new Event('scroll',{bubbles:true}));
        for(let i=0;i<40 && !row;i++) {
          await sleep(150); row=find();
          if(row || scroll.scrollTop+scroll.clientHeight>=scroll.scrollHeight-2) break;
          scroll.scrollTop+=Math.max(200,scroll.clientHeight*0.8);
          scroll.dispatchEvent(new Event('scroll',{bubbles:true}));
        }
      }
      if (!row) return pick ? false : JSON.stringify({diag:'row-missing'});
      const list = await openMenu(row);
      const texts = list.map(e => e.textContent.trim());
      if (!pick) {
        const seen = new Set();
        const rows = texts.map(toggle).filter(t => t && !seen.has(t.title) && seen.add(t.title))
          .map(t => ({id:'menu:' + t.title, title:t.title, checked:t.on, disabled:false}));
        return rows.length ? JSON.stringify(rows) : JSON.stringify({diag:'menu=' + texts.join('|')});
      }
      const target = list.find(e => toggle(e.textContent.trim())?.title === pick);
      if (!target) return false;
      const was = toggle(target.textContent.trim()).on;
      invoke(target);
      // 状态以菜单文字为准：重开菜单看文字有没有翻过来
      for (let i=0;i<10;i++) {
        await sleep(200);
        const again = find(); if (!again) continue;
        const now = (await openMenu(again)).map(e => toggle(e.textContent.trim())).find(t => t?.title === pick);
        close();
        if (now && now.on !== was) return true;
      }
      return false;
    } finally {
      close();
      delete document.documentElement.dataset.ddRowAction;
      if(scroll && oldScroll !== undefined) {scroll.scrollTop=oldScroll;scroll.dispatchEvent(new Event('scroll',{bubbles:true}));}
    }
    """#

    static let conversationActionJS = #"""
    const conversationOf = e => {
      let f=e[Object.keys(e).find(k=>k.startsWith('__reactFiber'))];
      for(let i=0;f && i<10;i++,f=f.return) if(f.memoizedProps?.conversation) return f.memoizedProps.conversation;
      return null;
    };
    const titleOf = e => (e.querySelector('[class*="conversationConversationItemtitle"],[class*="ConversationItemtitle"]')?.textContent || '').trim();
    const matches = e => {
      if (!!e.closest('[class*="StrangerConversationList"]') !== stranger) return false;
      const c=conversationOf(e);
      if (id.startsWith('conversation:') && c && 'conversation:'+c.id === id) return true;
      // 原生列表的 id 与网页 fiber 偶有对不上时，按群名兜底（同名多个则不猜）
      return !!name && titleOf(e) === name;
    };
    const find = () => {
      const rows=[...document.querySelectorAll('[data-e2e="conversation-item"]')].filter(matches);
      if (rows.length === 1) return rows[0];
      const byID = rows.find(e => { const c=conversationOf(e); return c && 'conversation:'+c.id === id; });
      return byID || null;
    };
    const wrap = document.querySelector(stranger ? '[class*="StrangerConversationListlistWrapper"]' : '[class*="ConversationListwrapper"]');
    const scroll = wrap && [wrap,...wrap.querySelectorAll('div')].find(e=>e.scrollHeight>e.clientHeight+5);
    const oldScroll = scroll?.scrollTop;
    const scope = window.__ddAccountScope;
    const menuItems = () => [...document.querySelectorAll('[class*="ConversationItemMenumenuItem"],[class*="ConversationItemMenu"] [class*="menuItem"],[role="menuitem"],.semi-dropdown-item,.semi-popover [class*="item"]')]
      .filter(e => e.textContent.trim());
    const wanted = action === 'pin' ? ['置顶','置顶聊天'] : action === 'unpin' ? ['取消置顶','取消置顶聊天']
      : action === 'quitGroup' ? ['退出群聊','退出该群','离开群聊','退出群'] : ['删除','删除会话','删除聊天'];
    const pickMenu = () => menuItems().find(e => wanted.some(w => e.textContent.trim() === w))
      || menuItems().find(e => wanted.some(w => e.textContent.trim().includes(w)));
    const openMenu = async row => {
      // 多种触发轮流试：React 右键 → 原生 contextmenu → 长按 → 行内更多按钮
      const tries = [
        () => invoke(row,'onContextMenu'),
        () => { const r=row.getBoundingClientRect();
          row.dispatchEvent(new MouseEvent('contextmenu',{bubbles:true,cancelable:true,button:2,clientX:r.left+40,clientY:r.top+20})); },
        () => { const r=row.getBoundingClientRect();
          for (const t of ['pointerdown','mousedown']) row.dispatchEvent(new PointerEvent(t,{bubbles:true,clientX:r.left+40,clientY:r.top+20,pointerId:1}));
        },
        () => { const b=[...row.querySelectorAll('button,[class*="more"],[class*="More"],[class*="ellipsis"]')].pop(); if (b) invoke(b); },
      ];
      for (const t of tries) {
        document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}));
        await sleep(120); t();
        for (let i=0;i<15;i++) { await sleep(100); const m=pickMenu(); if (m) return m; }
      }
      return null;
    };
    document.documentElement.dataset.ddRowAction = 'true';
    try {
      let row=find();
      if (!row && scroll) {
        scroll.scrollTop=0;scroll.dispatchEvent(new Event('scroll',{bubbles:true}));
        for(let i=0;i<80 && !row;i++) {
          await sleep(150); row=find();
          if(row || scroll.scrollTop+scroll.clientHeight>=scroll.scrollHeight-2) break;
          scroll.scrollTop+=Math.max(200,scroll.clientHeight*0.8);
          scroll.dispatchEvent(new Event('scroll',{bubbles:true}));
        }
        if (!row) { // 再从底往上扫一遍（虚拟列表回收方向不同）
          for(let i=0;i<80 && !row && scroll.scrollTop>0;i++) {
            scroll.scrollTop=Math.max(0,scroll.scrollTop-Math.max(200,scroll.clientHeight*0.8));
            scroll.dispatchEvent(new Event('scroll',{bubbles:true}));
            await sleep(120); row=find();
          }
        }
      }
      if (!row) return 'row-missing';
      if (window.__ddAccountScope !== scope) return 'account-changed';
      const pinned=String(row.className).includes('isStickOnTop');
      if(action === 'pin' && pinned || action === 'unpin' && !pinned) return 'ok';
      row.scrollIntoView({block:'center'}); await sleep(200);
      const menu = await openMenu(row);
      if (!menu) return 'menu-missing:' + menuItems().map(e=>e.textContent.trim()).join('|').slice(0,120);
      if (!row.isConnected || !matches(row) || window.__ddAccountScope !== scope) return 'row-changed';
      invoke(menu);
      if (action === 'delete' || action === 'quitGroup') {
        let confirmed=false;
        for(let i=0;i<30 && !confirmed;i++) {
          await sleep(150);
          if(!find()) { confirmed=true; break; }
          const dialogs=[...document.querySelectorAll('[role="dialog"],.semi-modal-content,.semi-modal,.semi-popconfirm,.semi-popover-content')]
            .filter(e=>action === 'quitGroup' ? /退出/.test(e.textContent) : /删除/.test(e.textContent));
          for (const dialog of dialogs) {
            const btns=[...dialog.querySelectorAll('button,[role="button"],.semi-button')];
            // 确认按钮文案可能是「退出群聊」本身，旧版只认「退出/确定」精确匹配，点不到就一直等到超时
            const confirm=btns.find(e=>{ const t=e.textContent.trim();
              return t && !/取消|关闭/.test(t) && (action === 'quitGroup' ? /退出|确定|确认/.test(t) : /删除|确定|确认/.test(t)); });
            if(confirm){ invoke(confirm); confirmed=true; break; }
          }
        }
        if (!confirmed && find()) return 'confirm-missing';
      }
      for(let i=0;i<60;i++) {
        await sleep(150);
        if(window.__ddAccountScope !== scope) return 'account-changed';
        const current=find();
        if(action === 'delete' || action === 'quitGroup' ? !current : current && String(current.className).includes('isStickOnTop') === (action === 'pin')) return 'ok';
      }
      return 'not-confirmed';
    } finally {
      document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}));
      delete document.documentElement.dataset.ddRowAction;
      if(scroll && oldScroll !== undefined) {scroll.scrollTop=oldScroll;scroll.dispatchEvent(new Event('scroll',{bubbles:true}));}
    }
    """#
}
