// 消息 / 作者作品 / 关注 / 评论点赞。全部走签名页 requestJS 的 req()/base/q()。
// 登录看 status_code（8 = 未登录），不读 cookie。写接口只在用户点按钮时发出，日志打 DDSEND。
import Foundation

struct DYNotice: Identifiable, Codable, Equatable {
    let id: String
    let type: Int
    let time: Double
    let name: String
    let avatar: String?
    let action: String
    let detail: String
    let cover: String?
    /// 作品封面候选（按优先序，含同一封面的多个镜像地址）：首条加载失败依次换下一条。
    /// 评论/@我类通知的 aweme 是精简对象，封面常只有一条且可能是 http/协议相对/已失效镜像，
    /// 只取一条就会整列灰块（第十四轮 Kai 截图）。旧缓存缺字段为空，兼容解码。
    var covers: [String]? = nil
    /// 封面候选 URL：规范化（协议相对补 https、http 升 https 防 ATS 拦截）+ 去重。
    /// 旧缓存只有 cover 一条时也走这里规范化。
    var coverURLs: [URL] {
        var seen = Set<String>()
        return (covers ?? [cover].compactMap { $0 })
            .compactMap { raw -> String? in
                var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if s.hasPrefix("//") { s = "https:" + s }
                else if s.hasPrefix("http://") { s = "https://" + s.dropFirst(7) }
                return s.hasPrefix("https://") ? s : nil
            }
            .filter { seen.insert($0).inserted }
            .compactMap(URL.init(string:))
    }
    /// 评论配图缩略图地址（仅评论类通知有），缺字段为空，兼容旧缓存
    var images: [String]? = nil
    let awemeID: String?
    let author: DYAweme.Author?
    var hasRead: Bool
    /// 评论通知：这条评论的 cid；是楼中楼时 parentCid = 一级评论 cid（回复/定位都要用）
    var cid: String? = nil
    var parentCid: String? = nil
    /// 一级评论 cid；旧缓存里一级评论的 parentCid 存成了作品 id（见 noticeJS），这里一律当成没有
    var threadParent: String? {
        guard let p = parentCid, !p.isEmpty, p != awemeID, p != cid else { return nil }
        return p
    }
    /// 被回复的那条（通常是我的评论）原文，列表里灰字引用
    var quote: String? = nil
    /// 赞通知合并的人数（「等 N 人」）；>1 时可点开看全部点赞的人
    var diggCount: Int? = nil
    var isFollowRequest: Bool { type == 98 }
    /// 列表文案：action 与 detail 相同或互相包含时只显示一遍
    /// （系统通知曾显示「赞了你推荐的作品 · 赞了你推荐的作品」重复两遍）
    var displayText: String {
        let a = action.trimmingCharacters(in: .whitespacesAndNewlines)
        let d = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        if d.isEmpty || d == a || a.contains(d) { return a }
        if d.contains(a) { return d }
        return "\(a) · \(d)"
    }

    var isComment: Bool { type == 31 && (cid?.isEmpty == false) && (awemeID?.isEmpty == false) }
    /// @我的（type 45）：评论里 @ 时带 cid，点开定位到那条评论；不给回复入口（拿不到一级评论 id，回错楼会挂空）
    var isMention: Bool { type == 45 }
    var commentFocus: DYCommentFocus? {
        guard isComment || (isMention && cid?.isEmpty == false && awemeID?.isEmpty == false), let cid, let awemeID else { return nil }
        return DYCommentFocus(awemeID: awemeID, cid: cid, parentCid: threadParent)
    }
}

/// 打开视频后要定位的评论：cid 本身；楼中楼时 parentCid 为一级评论
struct DYCommentFocus: Equatable, Hashable {
    let awemeID: String
    let cid: String
    let parentCid: String?
    /// 通知里点「回复」：定位到这条后直接进入「回复 @它」（和在评论区里点它一样，走同一套发送）
    var startReply = false
}

struct DYNoticePage: Decodable {
    let status: Int
    let code: Int?
    let items: [DYNotice]
    let maxTime: Int
    let hasMore: Bool
    let msg: String?

    private enum CodingKeys: String, CodingKey { case status, code, items, maxTime, hasMore, msg }
    /// 单条解不出来就跳过（记日志），不让一条脏数据把整页弄成「读不出来」
    private struct Lenient: Decodable {
        let value: DYNotice?
        init(from decoder: Decoder) throws {
            do { value = try DYNotice(from: decoder) } catch {
                value = nil
                DYLiveModel.log("DDNOTICE skip-item \(String(describing: error).prefix(240))")
            }
        }
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = try c.decode(Int.self, forKey: .status)
        code = try? c.decodeIfPresent(Int.self, forKey: .code)
        items = ((try? c.decode([Lenient].self, forKey: .items)) ?? []).compactMap(\.value)
        // 游标偶尔是字符串 / 小数：都按数字读
        if let i = try? c.decode(Int.self, forKey: .maxTime) { maxTime = i }
        else if let dbl = try? c.decode(Double.self, forKey: .maxTime) { maxTime = Int(dbl) }
        else if let str = try? c.decode(String.self, forKey: .maxTime) { maxTime = Int(str) ?? 0 }
        else { maxTime = 0 }
        hasMore = (try? c.decode(Bool.self, forKey: .hasMore)) ?? false
        msg = try? c.decodeIfPresent(String.self, forKey: .msg)
    }
}

struct DYNoticeCount: Decodable {
    let group: Int
    let count: Int
}

/// notice/count 的 interactive_group：网页筛选项 type（"25" 全部含推荐 / "26" 推荐…）→ 接口分组号
struct DYNoticeInteractiveGroup: Decodable {
    let type: String
    let group: Int
}

private struct DYNoticeCountPage: Decodable {
    let status: Int
    let code: Int?
    let groups: [DYNoticeCount]
    var inter: [DYNoticeInteractiveGroup]? = nil
    let msg: String?
}

private struct DYMoreList: Decodable {
    let status: Int
    let code: Int?
    let msg: String?
    let items: [DYAweme]
    let cursor: String
    let hasMore: Bool
}

private struct DYFollowRead: Decodable {
    let status: Int
    let code: Int?
    let follow: Int
    let uid: String?
    let msg: String?
    /// 我是否已拉黑对方（profile/other 的 user.is_block）。缺字段当没拉黑。
    var blocked: Bool? = nil
    /// 是否已设为特别关注（profile/other 的 user.special_follow_status）。缺字段当没设。
    var special: Bool? = nil
}

private struct DYFollowWrite: Decodable {
    let status: Int
    let statusCode: Int?
    let followStatus: Int?
    let msg: String?
}

private struct DYDetailPage: Decodable {
    let status: Int
    let code: Int?
    let item: DYAweme?
    let msg: String?
    let shape: DYDetailShape?
}

/// 作品原始形态（诊断用）：网页接口怎么给图文 / 文字帖
private struct DYDetailShape: Decodable {
    let t: Int?; let m: Int?; let dur: Double?; let wh: String?; let play: Int?; let gears: Int?
    let img: Int?; let img0: String?; let music: Bool?; let keys: String?
}

extension DouyinBridge {
    /// 私信头像昵称：同官方私信页的 im/user/info（POST 表单 sec_user_ids=JSON 数组）
    func imUserInfo(secs: [String]) async throws -> [DYIMUser] {
        let d = try await call(Self.imUserInfoJS, args: ["secs": secs.joined(separator: ",")], attempts: 1)
        struct Page: Decodable { let status: Int; let users: [DYIMUser]?; let remarks: Int?; let msg: String? }
        let p = try JSONDecoder().decode(Page.self, from: d)
        guard p.status == 200 else { throw DYError.blocked(p.msg ?? "HTTP \(p.status)") }
        DYLiveModel.log("DDNATIVEIM remark want=\(secs.count) got=\(p.users?.count ?? 0) remarked=\(p.remarks ?? 0)")
        return p.users ?? []
    }

    static let imUserInfoJS = #"""
    const ids = String(secs || '').split(',').filter(Boolean);
    const body = 'sec_user_ids=' + encodeURIComponent(JSON.stringify(ids));
    const r = await req('POST', '/aweme/v1/web/im/user/info/?' + q({ version_code: '170400' }), body,
                        { 'content-type': 'application/x-www-form-urlencoded; charset=UTF-8' });
    const d = parse(r.t) || {};
    const list = Array.isArray(d.data) ? d.data : [];
    const users = list.map(u => ({
      uid: String(u.uid || u.user_id || ''), sec: u.sec_uid || '',
      name: u.remark_name || u.nickname || '',
      remark: !!u.remark_name,
      avatar: ((u.avatar_thumb || u.avatar_small || u.avatar_medium || {}).url_list || [])[0] || '',
      follow: typeof u.follow_status === 'number' ? u.follow_status : null,
      follower: typeof u.follower_status === 'number' ? u.follower_status : null
    })).filter(u => u.uid);
    return JSON.stringify({ status: r.s, users: users.map(({ remark, ...rest }) => rest), remarks: users.filter(u => u.remark).length, msg: d.status_msg || (list.length ? null : ('keys=' + Object.keys(d).join('|'))) });
    """#

    func noticeCounts() async throws -> [DYNoticeCount] {
        let d = try await call(Self.noticeCountJS, args: [:], attempts: 1)
        let p = try JSONDecoder().decode(DYNoticeCountPage.self, from: d)
        if p.code == 8 { throw DYError.bad("抖音未登录") }
        guard p.status == 200 else { throw DYError.blocked(p.msg ?? "HTTP \(p.status)") }
        if let inter = p.inter, !inter.isEmpty {
            DYNoticeGroupMap.update(inter)
            DYLiveModel.log("DDNOTICE groups " + inter.map { "\($0.type)=\($0.group)" }.joined(separator: ","))
        }
        return p.groups
    }

    func notices(group: Int, maxTime: Int, markRead: Bool = false, minTime: Int = 0) async throws -> (items: [DYNotice], maxTime: Int, hasMore: Bool) {
        let d = try await call(Self.noticeListJS, args: ["group": String(group), "maxTime": String(maxTime), "markRead": markRead ? "1" : "0", "minTime": String(minTime)], attempts: 1)
        let p: DYNoticePage
        do { p = try JSONDecoder().decode(DYNoticePage.self, from: d) } catch {
            DYLiveModel.log("DDNOTICE decode-fail group=\(group) \(String(describing: error).prefix(300))")
            throw error
        }
        if p.code == 8 { throw DYError.bad("抖音未登录") }
        guard p.status == 200 else { throw DYError.blocked(p.msg ?? "HTTP \(p.status)") }
        DYLiveModel.log("DDNOTICE_FETCH group=\(group) markRead=\(markRead) min=\(minTime) n=\(p.items.count)\(p.msg.map { " msg=\($0)" } ?? "")")
        // 诊断：有作品却没封面候选的通知（互动列表灰块/占位图标来源），记类型便于定位字段层级
        let noCover = p.items.filter { ($0.awemeID?.isEmpty == false) && $0.coverURLs.isEmpty }
        if !noCover.isEmpty {
            DYLiveModel.log("DDNOTICE cover-missing group=\(group) n=\(noCover.count) types=\(noCover.map { String($0.type) }.joined(separator: ","))")
        }
        return (p.items, p.maxTime, p.hasMore)
    }

    /// 点消息进视频。GET，可测。
    /// 第一路（原生引擎优先）回空包/被拦时，改走签名网页再取一次（网页有完整安全 SDK 环境）。
    /// 以前兜底是重跑同一原生引擎，空包只会再空一次——群聊分享视频点开只弹「暂时打不开」。
    func awemeDetail(_ id: String) async throws -> DYAweme {
        do {
            let d = try await call(Self.detailJS, args: ["id": id], attempts: 1)
            return try parseDetail(d, id: id)
        } catch let first {
            guard !DYNative.nativeOnly else { throw first }
            do {
                let d = try await call(Self.detailJS, args: ["id": id], attempts: 2, forcePage: true)
                let item = try parseDetail(d, id: id)
                DYLiveModel.log("DDDETAIL page-fallback ok id=\(id)")
                return item
            } catch {
                DYLiveModel.log("DDDETAIL page-fallback fail id=\(id): \(error.localizedDescription)")
                throw first
            }
        }
    }

    /// 分享卡兜底（好友聊天视频仍打不开深挖）：详情单条接口被拦/空包时依次换路——
    /// ① 批量详情接口 ② 作者作品列表（卡片常只带作者 uid 没带 sec，先按昵称+uid 补 sec）
    /// ③ 按标题搜索核对作者。任一路拿到可播的同一条就开，绝不拿别的视频冒充。
    func awemeDetailShared(id: String, authorSec: String?, title: String,
                           authorName: String = "", authorUID: String? = nil) async throws -> DYAweme {
        do { return try await awemeDetail(id) } catch let first {
            // ① 批量详情
            if let d = try? await call(Self.multiDetailJS, args: ["id": id], attempts: 1),
               let item = try? parseDetail(d, id: id) {
                DYLiveModel.log("DDDETAIL multi-fallback ok id=\(id)")
                return item
            }
            let cleanTitle = title.hasPrefix("评论：") ? String(title.dropFirst(3)) : title
            func titleHit(_ desc: String) -> Bool {
                guard cleanTitle.count >= 4, !desc.isEmpty else { return false }
                return desc == cleanTitle || desc.contains(cleanTitle) || cleanTitle.contains(desc)
            }
            // ② 作者作品列表
            var sec = authorSec ?? ""
            if sec.isEmpty, let uid = authorUID, !uid.isEmpty, !authorName.isEmpty,
               let resolved = await resolveAuthorSec(.init(name: authorName, avatar: nil, secUid: nil, uid: uid)) {
                sec = resolved.secUid ?? ""
            }
            if !sec.isEmpty {
                var cursor = "0"
                for _ in 0..<4 {
                    guard let page = try? await userPosts(sec, cursor: cursor) else { break }
                    if let hit = page.items.first(where: { ($0.id == id || titleHit($0.desc)) && ($0.play != nil || !$0.images.isEmpty) }) {
                        DYLiveModel.log("DDDETAIL author-fallback ok id=\(id)")
                        return hit
                    }
                    guard page.hasMore, page.cursor != cursor else { break }
                    cursor = page.cursor
                }
            }
            // ③ 标题搜索（必须标题命中且作者对得上，或标题完全一致）
            if cleanTitle.count >= 4,
               let page = try? await searchGeneral(cleanTitle, offset: "0"),
               let hit = page.items.first(where: {
                   ($0.play != nil || !$0.images.isEmpty) && titleHit($0.desc)
                       && (authorName.isEmpty || $0.author.name == authorName || $0.desc == cleanTitle)
               }) {
                DYLiveModel.log("DDDETAIL search-fallback ok id=\(id)")
                return hit
            }
            DYLiveModel.log("DDDETAIL shared all-routes fail id=\(id) sec=\(!sec.isEmpty) title=\(cleanTitle.count)")
            throw first
        }
    }

    private func parseDetail(_ d: Data, id: String) throws -> DYAweme {
        let p = try JSONDecoder().decode(DYDetailPage.self, from: d)
        if let sh = p.shape {
            DYLiveModel.log("DDDETAILSHAPE id=\(id) type=\(sh.t.map(String.init) ?? "-") media=\(sh.m.map(String.init) ?? "-") dur=\(Int(sh.dur ?? 0))ms wh=\(sh.wh ?? "-") play=\(sh.play ?? 0) gears=\(sh.gears ?? 0) img=\(sh.img ?? 0) img0=\(sh.img0 ?? "-") music=\(sh.music == true) keys=\(sh.keys ?? "")")
        }
        if p.code == 8 { throw DYError.bad("抖音未登录") }
        guard p.status == 200, let item = p.item, item.play != nil || !item.images.isEmpty else {
            DYLiveModel.log("DDDETAIL fail id=\(id) http=\(p.status) code=\(p.code.map(String.init) ?? "-") msg=\(p.msg ?? "-") hasItem=\(p.item != nil)")
            throw DYError.bad(p.msg?.isEmpty == false ? p.msg! : "打不开这条视频")
        }
        return item
    }

    func userPosts(_ sec: String, cursor: String) async throws -> (items: [DYAweme], cursor: String, hasMore: Bool) {
        let d = try await call(Self.authorPostJS, args: ["sec": sec, "cursor": cursor], attempts: 1)
        let p = try JSONDecoder().decode(DYMoreList.self, from: d)
        if p.code == 8 { throw DYError.bad("抖音未登录") }
        guard p.status == 200 else { throw DYError.blocked(p.msg ?? "HTTP \(p.status)") }
        return (p.items, p.cursor, p.hasMore)
    }

    /// 只读关注状态，给按钮初值。不发关注。
    func followState(sec: String) async throws -> (followed: Bool, uid: String?, blocked: Bool, special: Bool) {
        let d = try await call(Self.followReadJS, args: ["sec": sec], attempts: 1)
        let p = try JSONDecoder().decode(DYFollowRead.self, from: d)
        if p.code == 8 { throw DYError.bad("抖音未登录") }
        guard p.status == 200 else { throw DYError.blocked(p.msg ?? "HTTP \(p.status)") }
        return (p.follow > 0, p.uid, p.blocked ?? false, p.special ?? false)
    }

    /// Resolve a video author and publish the same follow state to every surface.
    func followVideoAuthor(_ author: DYAweme.Author) async throws -> String? {
        var uid = author.uid
        if uid?.isEmpty != false, let sec = author.secUid {
            let state = try await followState(sec: sec)
            if state.followed {
                rememberFollow(author, followed: true)
                return nil
            }
            uid = state.uid
        }
        guard let uid, !uid.isEmpty else { return "暂时无法获取作者信息" }
        switch try await followUser(uid, follow: true) {
        case .ok:
            rememberFollow(author, followed: true)
            return nil
        case .notLoggedIn:
            return "抖音未登录，请先登录"
        case .failed(let message):
            return "关注失败：" + message
        }
    }

    /// 关注 / 取消关注。只在按钮点击时调用，测试不要打这条。
    func followUser(_ uid: String, follow: Bool) async throws -> DYActionResult {
        let args: [String: Any] = ["uid": uid, "type": follow ? "1" : "0"]
        var r = try JSONDecoder().decode(DYFollowWrite.self, from: try await call(Self.followWriteJS, args: args, attempts: 1))
        DYLiveModel.log("DDSEND follow uid=\(uid) type=\(follow ? 1 : 0) status=\(r.status) code=\(r.statusCode ?? -1) follow=\(r.followStatus ?? -1) msg=\(r.msg ?? "-")")
        // 403 = 签名页还没准备好就发了（常见于刚回前台）。关注/取关是幂等的，重新准备签名页后再发一次
        if r.status == 403, await rearmWritePage() {
            r = try JSONDecoder().decode(DYFollowWrite.self, from: try await call(Self.followWriteJS, args: args, attempts: 1))
            DYLiveModel.log("DDSEND follow retry uid=\(uid) status=\(r.status) code=\(r.statusCode ?? -1) follow=\(r.followStatus ?? -1)")
        }
        if r.status == 200, (r.statusCode ?? 0) == 0 { return .ok }
        if r.statusCode == 8 || (r.msg ?? "").contains("未登录") { return .notLoggedIn }
        return .failed(r.msg?.isEmpty == false ? r.msg! : "HTTP \(r.status) / code \(r.statusCode ?? -1)")
    }

    /// 评论赞 / 取消赞。只在按钮点击时调用，测试不要打这条。
    func diggComment(_ cid: String, awemeID: String, like: Bool) async throws -> DYActionResult {
        let d = try await call(Self.commentDiggJS, args: ["cid": cid, "id": awemeID, "type": like ? "1" : "0"], attempts: 1)
        let r = try JSONDecoder().decode(DYActionResp.self, from: d)
        DYLiveModel.log("DDSEND comment-digg cid=\(cid) aweme=\(awemeID) digg_type=\(like ? 1 : 0) status=\(r.status) code=\(r.statusCode ?? -1) msg=\(r.msg ?? "-")")
        if r.status == 200, (r.statusCode ?? 0) == 0 { return .ok }
        if r.statusCode == 8 || (r.msg ?? "").contains("未登录") { return .notLoggedIn }
        return .failed(r.msg?.isEmpty == false ? r.msg! : "HTTP \(r.status) / code \(r.statusCode ?? -1)")
    }

    private static let noticeCountJS = #"""
    const r = await req('GET', '/aweme/v1/web/notice/count/?' + q({ is_new_notice: '1', need_social_count: '1' }));
    const d = parse(r.t) || {};
    const raw = d.notice_count || d.notice_count_list || [];
    const groups = raw.map(x => ({ group: Number(x.group ?? x.notice_group ?? 0), count: Number(x.count || 0) }));
    // 网页版用它把「推荐」等筛选项映射到分组号（type 是字符串 "25"/"26"…）
    const inter = (d.interactive_group || []).map(x => ({ type: String(x.type ?? ''), group: Number(x.group || 0) })).filter(x => x.type && x.group);
    return JSON.stringify({ status: r.s, code: d.status_code ?? null, groups, inter, msg: d.status_msg || null });
    """#

    private static let noticeListJS = #"""
    const authorOf = u => {
      if (!u || (!u.nickname && !u.sec_uid)) return null;
      // follow = 我→对方 follow_status；follower = 对方→我 follower_status（头像红心 / 「粉丝」标签用）
      return { name: u.nickname || '', avatar: first(u.avatar_thumb) || first(u.avatar_larger), secUid: u.sec_uid || null, uid: u.uid ? String(u.uid) : null,
               follow: typeof u.follow_status === 'number' ? u.follow_status : null, follower: typeof u.follower_status === 'number' ? u.follower_status : null };
    };
    // 封面候选：同一封面的 url_list 全部镜像 + 各层级备用字段，依次试到能加载为止。
    // 评论/@我类通知的 aweme 是精简对象：封面可能不在 video.cover，而在 aweme 顶层
    // cover/cover_url、图文 images[0]，或 url_list 首条是 http/协议相对/失效镜像——
    // 只取首条就会整列灰块（赞通知 aweme 完整所以有图，提及通知全灰）。
    const normURL = u => {
      if (typeof u !== 'string') return null;
      u = u.trim();
      if (u.startsWith('//')) u = 'https:' + u;
      else if (u.startsWith('http://')) u = 'https://' + u.slice(7);
      return /^https:\/\//.test(u) ? u : null;
    };
    const urlsOf = o => {
      if (!o) return [];
      if (typeof o === 'string') return [normURL(o)].filter(Boolean);
      const l = [...(Array.isArray(o.url_list) ? o.url_list : []),
                 ...(Array.isArray(o.download_url_list) ? o.download_url_list : [])];
      if (typeof o.uri === 'string' && /^(https?:)?\/\//.test(o.uri)) l.push(o.uri);
      return l.map(normURL).filter(Boolean);
    };
    const coverListOf = a => {
      if (!a) return [];
      const v = a.video || {};
      const img = (Array.isArray(a.images) && a.images[0]) || null;
      return [...urlsOf(v.cover), ...urlsOf(v.origin_cover), ...urlsOf(v.dynamic_cover),
              ...urlsOf(a.cover), ...urlsOf(a.cover_url), ...urlsOf(img),
              ...urlsOf(img && img.download_url), ...urlsOf(a.thumbnail), ...urlsOf(v.thumbnail)];
    };
    const urlOf = o => urlsOf(o)[0] || null;
    const row = n => {
      const t = Number(n.type || 0);
      const gn = n.general_notice || {};
      const inn = n.interactive_notice || {};
      let name = '', avatar = null, action = gn.title || '通知', detail = gn.content || '', covers = [], awemeID = n.aweme_id ? String(n.aweme_id) : null, author = null, images = null;
      let cid = null, parentCid = null, quote = null, diggCount = 0;
      if (t === 31 && n.comment) {
        const c = n.comment.comment || {};
        const u = c.user || {};
        name = u.nickname || '';
        avatar = first(u.avatar_thumb);
        cid = c.cid ? String(c.cid) : null;
        // 楼中楼：reply_id = 一级评论 cid（网页 comment/list/reply 实测）；一级评论为 '0'
        // 通知里的 comment 没有 reply_id，楼中楼的一级评论在 n.comment.parent_id（一级评论时为 0 或等于自身）
        const pick = v => (v !== undefined && v !== null && String(v) !== '0' && String(v) !== '') ? String(v) : null;
        // ⚠️ 一级评论的通知里 parent_id 是「作品 id」不是评论 id
        // 当成楼中楼去回复 → reply_id=作品 id，抖音回 code=0 但这条挂到不存在的楼下，谁都看不到
        const awemeOf = (c.aweme_id && String(c.aweme_id)) || (n.comment.aweme && n.comment.aweme.aweme_id && String(n.comment.aweme.aweme_id)) || (n.aweme_id ? String(n.aweme_id) : '');
        const notAweme = v => { const x = pick(v); return x && x !== awemeOf ? x : null; };
        const rid = pick(c.reply_id) || pick(n.comment.level1_comment && n.comment.level1_comment.cid) || notAweme(n.comment.parent_id);
        parentCid = rid && rid !== cid ? rid : null;
        quote = (n.comment.reply_comment && n.comment.reply_comment.text) || null;
        action = parentCid ? '回复了你的评论' : '评论了你';
        detail = c.text || gn.content || '';
        covers = coverListOf(n.comment.aweme);
        // 评论配图（image_list）：缩略图优先级与评论区一致 medium > thumb > crop > origin
        images = (c.image_list || []).map(x => first(x.medium_url) || first(x.thumb_url) || first(x.crop_url) || first(x.origin_url)).filter(Boolean);
        awemeID = (c.aweme_id && String(c.aweme_id)) || (n.comment.aweme && n.comment.aweme.aweme_id && String(n.comment.aweme.aweme_id)) || awemeID;
        author = authorOf(u);
      } else if (t === 41 && n.digg) {
        const users = n.digg.from_user || [];
        const u = users[0] || {};
        diggCount = Number(n.digg.merge_count || users.length || 0);
        const extra = diggCount > 1 ? ' 等' + diggCount + '人' : '';
        name = (u.nickname || '') + extra;
        avatar = first(u.avatar_thumb);
        action = '赞了你的作品';
        detail = n.digg.content || '';
        covers = coverListOf(n.digg.aweme);
        awemeID = (n.digg.aweme && n.digg.aweme.aweme_id && String(n.digg.aweme.aweme_id)) || awemeID;
        author = authorOf(u);
      } else if ((t === 33 || t === 98) && n.follow) {
        // 98 = 关注请求（私密账号）：网页版可「通过 / 拒绝」
        const u = n.follow.from_user || {};
        name = u.nickname || '';
        avatar = first(u.avatar_thumb);
        action = t === 98 ? '请求关注你' : '关注了你';
        detail = n.follow.content || '';
        author = authorOf(u);
      } else if (t === 45 && n.at) {
        // @我的：网页版 at{user_info, sub_type 0/1 发作品时 @ / 2 评论里 @, content, aweme, schema_url 带 cid, comment_status 0=已删}
        const at = n.at;
        const u = at.user_info || {};
        name = u.remark_name || u.nickname || '';
        avatar = first(u.avatar_thumb);
        action = Number(at.sub_type || 0) === 2 ? '在评论中提到了你' : '在发布作品时提到了你';
        detail = (at.comment_status === 0) ? (Number(at.sub_type || 0) === 2 ? '此评论已删除' : '此作品已删除') : (at.content || gn.content || '');
        covers = [...coverListOf(at.aweme), ...urlsOf(at.cover), ...urlsOf(at.image_url), ...urlsOf(at.cover_url)];
        awemeID = (n.aweme_id ? String(n.aweme_id) : null) || (at.aweme && at.aweme.aweme_id ? String(at.aweme.aweme_id) : null);
        const m = String(at.schema_url || '').match(/cid=(\d+)/);
        cid = (Number(at.sub_type || 0) === 2 && m) ? m[1] : null;
        author = authorOf(u);
      } else if (t === 9009 || t === 9002 || t === 514 || t === 9067) {
        const u = (inn.from_user && inn.from_user[0]) || {};
        name = u.nickname || inn.author || '';
        avatar = first(u.avatar_thumb) || urlOf(inn.avatar_url);
        action = t === 9009 ? '推荐了你的视频' : (inn.title || gn.title || '推荐了作品');
        detail = inn.content || inn.desc || gn.content || '';
        covers = [...urlsOf(inn.image_url), ...urlsOf(inn.cover_url), ...coverListOf(inn.aweme)];
        awemeID = (inn.aweme && inn.aweme.aweme_id && String(inn.aweme.aweme_id)) || awemeID;
        author = authorOf(u);
      } else {
        name = gn.sender_name || '';
        detail = gn.content || '';
        action = gn.title || '通知';
      }
      // 各类型通用兜底层级：interactive/general 通知自带图、顶层 image_url/cover
      covers.push(...urlsOf(inn.image_url), ...urlsOf(inn.cover_url), ...urlsOf(gn.image_url), ...urlsOf(gn.cover_url), ...urlsOf(n.image_url), ...urlsOf(n.cover),
                  ...coverListOf(n.aweme), ...coverListOf(gn.aweme), ...urlsOf(inn.thumbnail), ...urlsOf(gn.thumbnail));
      // awemeID 兜底：各层级 aweme_id / schema_url 里的 aweme_id，拿到才能按详情补封面、点开视频
      if (!awemeID) {
        const cand = inn.aweme_id || gn.aweme_id || (inn.aweme && inn.aweme.aweme_id) || (gn.aweme && gn.aweme.aweme_id) || (n.aweme && n.aweme.aweme_id);
        const m2 = String(inn.schema_url || gn.schema_url || n.schema_url || '').match(/aweme_id=(\d+)/);
        awemeID = cand ? String(cand) : (m2 ? m2[1] : null);
      }
      covers = [...new Set(covers)].slice(0, 8);
      // 系统通知的字段类型不固定（标题/内容/作者可能是对象、时间可能是字符串）：一律压成 App 要的类型，
      // 否则一条不合格整页解码失败（「系统」进不去：The data couldn't be read…）
      const str = v => v === null || v === undefined ? '' : typeof v === 'string' ? v : typeof v === 'number' || typeof v === 'boolean' ? String(v)
        : (typeof v.text === 'string' ? v.text : typeof v.content === 'string' ? v.content : typeof v.title === 'string' ? v.title : '');
      const opt = v => { const x = typeof v === 'object' && v && v.url_list ? urlOf(v) : str(v); return x ? x : null; };
      const au = author && typeof author === 'object' ? {
        name: str(author.name), avatar: opt(author.avatar), secUid: opt(author.secUid), uid: opt(author.uid),
        follow: typeof author.follow === 'number' ? author.follow : null, follower: typeof author.follower === 'number' ? author.follower : null } : null;
      return {
        id: String(n.nid_str || n.nid || (t + '-' + (n.create_time || 0))),
        type: Number.isFinite(t) ? Math.trunc(t) : 0, time: Number(n.create_time) || 0, name: str(name), avatar: opt(avatar), action: str(action) || '通知',
        detail: str(detail), cover: covers[0] || null, covers: covers.length ? covers : null, images: (images && images.length) ? images.map(opt).filter(Boolean) : null, awemeID: opt(awemeID), author: au,
        hasRead: !!(n.has_read || n.read_time), cid: opt(cid), parentCid: opt(parentCid), quote: opt(quote), diggCount: diggCount ? Math.trunc(Number(diggCount)) || null : null
      };
    };
    const r = await req('GET', '/aweme/v1/web/notice/?' + q({
      is_new_notice: '1', is_mark_read: String(markRead || '0'), count: '10', notice_group: String(group), min_time: String(minTime || 0), max_time: String(maxTime || 0)
    }));
    const d = parse(r.t) || {};
    // 逐条解析：单条脏数据不能炸掉整个列表；解析失败的记进 msg 便于定位
    let items = [];
    let skipped = 0; let skipWhy = '';
    for (const n of (d.notice_list_v2 || d.notice_list || [])) {
      try { items.push(row(n)); } catch (e) { skipped++; skipWhy = String(n.nid_str || '') + ':' + String((e && e.message) || e).slice(0, 120); }
    }
    return JSON.stringify({ status: r.s, code: d.status_code ?? null, items, maxTime: d.max_time || 0, hasMore: !!d.has_more, msg: d.status_msg || (skipped ? ('' + skipped + '条解析失败:' + skipWhy) : null) });
    """#

    private static let detailJS = #"""
    const r = await req('GET', '/aweme/v1/web/aweme/detail/?' + q({ aweme_id: id }));
    const d = parse(r.t) || {};
    const a = d.aweme_detail || d.aweme || (d.aweme_details && d.aweme_details[0]) || (d.data && d.data.aweme_detail) || null;
    // 诊断：记下作品类型和图文相关字段，看网页接口怎么给「文字」帖
    let shape = null;
    if (a) {
      const v = a.video || {};
      shape = { t: a.aweme_type, m: a.media_type, dur: v.duration || 0, wh: (v.width || 0) + 'x' + (v.height || 0),
        play: ((v.play_addr && v.play_addr.url_list) || []).length, gears: (v.bit_rate || []).length,
        img: (a.images || []).length, img0: a.images && a.images[0] ? Object.keys(a.images[0]).join('|') : null,
        music: !!(a.music && a.music.play_url && (a.music.play_url.url_list || []).length),
        keys: Object.keys(a).filter(k => /text|note|slide|graphic|image|clip|media/i.test(k)).join('|') };
    }
    return JSON.stringify({ status: r.s, code: d.status_code ?? null, item: (a && (a.video || a.images)) ? mapA(a) : null, msg: d.status_msg || null, shape });
    """#

    private static let multiDetailJS = #"""
    if (typeof sdkReady === 'function') await sdkReady(6000);
    const body = new URLSearchParams({ aweme_ids: JSON.stringify([id]), request_source: '200', origin_type: 'pc_web' }).toString();
    const r = await req('POST', '/aweme/v1/web/multi/aweme/detail/?' + q({}), body);
    const d = parse(r.t) || {};
    const a = (d.aweme_details && d.aweme_details[0]) || d.aweme_detail || d.aweme || null;
    return JSON.stringify({ status: r.s, code: d.status_code ?? null, item: (a && (a.video || a.images)) ? mapA(a) : null, msg: d.status_msg || null, shape: null });
    """#

    private static let authorPostJS = #"""
    const r = await req('GET', '/aweme/v1/web/aweme/post/?' + qPost({
      sec_user_id: sec, max_cursor: cursor, locate_query: 'false', show_live_replay_strategy: '1',
      need_time_list: '1', time_list_query: '0', whale_cut_token: '', cut_version: '1', count: '18'
    }));
    const d = parse(r.t) || {};
    const items = (d.aweme_list || []).filter(a => a && (a.video || a.images) && !a.is_ads).map(mapA);
    return JSON.stringify({ status: r.s, code: d.status_code ?? null, msg: d.status_msg || null, items, cursor: String(d.max_cursor ?? 0), hasMore: !!d.has_more });
    """#

    private static let followReadJS = #"""
    const r = await req('GET', '/aweme/v1/web/user/profile/other/?' + q({ sec_user_id: sec, publish_video_strategy_type: '2', personal_center_strategy: '1' }));
    const d = parse(r.t) || {};
    const u = d.user || {};
    return JSON.stringify({ status: r.s, code: d.status_code ?? null, follow: u.follow_status || 0, uid: u.uid ? String(u.uid) : null, blocked: !!u.is_block, special: Number(u.special_follow_status || 0) > 0, msg: d.status_msg || null });
    """#

    private static let followWriteJS = #"""
    // 与点赞、评论一致：先等安全 SDK 接管请求，再带 CSRF 降档标记发出；否则刚回前台时会被 403 拒绝
    if (typeof sdkReady === 'function') await sdkReady(6000);
    const body = new URLSearchParams({ user_id: uid, type: type }).toString();
    const r = await req('POST', '/aweme/v1/web/commit/follow/user/?' + q({}), body, { 'x-secsdk-csrf-token': 'DOWNGRADE' });
    const d = parse(r.t) || {};
    return JSON.stringify({ status: r.s, statusCode: d.status_code ?? null, followStatus: d.follow_status ?? null, msg: d.status_msg || null });
    """#

    private static let commentDiggJS = #"""
    if (typeof sdkReady === 'function') await sdkReady(6000);
    const P = { cid: cid, aweme_id: id, digg_type: type, channel_id: '0', app_name: 'aweme', item_type: '0' };
    const r = await req('POST', '/aweme/v1/web/comment/digg?' + q(P), new URLSearchParams(P).toString());
    const d = parse(r.t) || {};
    return JSON.stringify({ status: r.s, statusCode: d.status_code ?? null, msg: d.status_msg || (r.s === 200 ? null : (r.t || '').slice(0, 80)) });
    """#
}
