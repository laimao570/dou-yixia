import SwiftUI
import WebKit

/// 商城真机探针（临时，默认关）：只为定「只读商城接口到底存不存在」。
/// 记录范围严格脱敏：只记域名、路径（长 ID 段打码）、参数名、状态码、响应字段名。
/// 绝不记录 Cookie / token / 账号 / 参数值 / 响应值 / 价格下单信息。
/// 开关打开后：① 内嵌网页注入 fetch/XHR 钩子；② 原生接口层记录相关请求；
/// ③ 小黄车点按改走 App 内网页详情（不跳抖音 App，否则探针什么都看不到）。
enum DDMallProbe {
    static let enabledKey = "dd_mall_probe_enabled_v1"
    static var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    /// 只记商城相关：电商域名，或路径含商品/店铺/搜索等关键词
    static func isRelevant(host: String, path: String) -> Bool {
        let h = host.lowercased(), p = path.lowercased()
        if h.hasSuffix("jinritemai.com") || h.hasPrefix("ecom.") || h.contains(".ecom.") { return true }
        let keys = ["product", "goods", "mall", "shop", "ecom", "commerce", "cart", "coupon", "search"]
        return keys.contains { p.contains($0) }
    }

    /// 路径脱敏：纯数字长段、长 token 段一律打码成 :id
    static func maskedPath(_ path: String) -> String {
        path.split(separator: "/", omittingEmptySubsequences: false).map { seg -> String in
            let s = String(seg)
            if s.count >= 16 { return ":id" }
            if s.count >= 6, s.allSatisfy({ $0.isNumber }) { return ":id" }
            if s.contains("=") || s.contains("%") { return ":id" }
            return s
        }.joined(separator: "/")
    }

    /// JSON 响应只抽字段名（深度 ≤3，上限 120 个），不碰任何值
    static func fieldNames(from data: Data) -> [String] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var out: [String] = []
        func walk(_ v: Any, _ depth: Int) {
            guard depth <= 3, out.count < 120 else { return }
            if let d = v as? [String: Any] {
                for k in d.keys.sorted() {
                    if out.count >= 120 { return }
                    out.append(String(repeating: "·", count: depth) + k)
                    walk(d[k] as Any, depth + 1)
                }
            } else if let a = v as? [Any], let first = a.first {
                walk(first, depth + 1)
            }
        }
        walk(obj, 0)
        return out
    }

    @MainActor static func record(source: String, method: String, url: URL, status: Int, fields: [String] = []) {
        guard enabled, let host = url.host, isRelevant(host: host, path: url.path) else { return }
        let queryNames = (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
            .map(\.name).sorted()
        DDMallProbeStore.shared.append(.init(
            ts: Date(), source: source, method: method, host: host,
            path: maskedPath(url.path), queryNames: queryNames, status: status, fields: fields))
    }

    @MainActor static func recordTap() {
        guard enabled else { return }
        DDMallProbeStore.shared.append(.init(
            ts: Date(), source: "tap", method: "-", host: "product-pill",
            path: "/open-web-detail", queryNames: [], status: 0, fields: []))
    }

    /// 网页钩子：wrap fetch / XHR，只回传方法、URL、状态码、响应 JSON 字段名
    static let hookJS = #"""
    (() => {
      if (window.__ddMallProbe) return; window.__ddMallProbe = 1;
      const post = o => { try { window.webkit.messageHandlers.ddMallProbe.postMessage(JSON.stringify(o)); } catch (e) {} };
      const relevant = u => {
        try { const x = new URL(u, location.href);
          return /(^|\.)jinritemai\.com$/.test(x.hostname) || /(^|\.)ecom\./.test(x.hostname)
            || /product|goods|mall|shop|ecom|commerce|cart|coupon|search/i.test(x.pathname);
        } catch (e) { return false; }
      };
      const fields = (v, d, out) => {
        if (d > 3 || out.length >= 120 || v == null) return out;
        if (Array.isArray(v)) { if (v.length) fields(v[0], d + 1, out); return out; }
        if (typeof v === 'object') for (const k of Object.keys(v).sort()) {
          if (out.length >= 120) break;
          out.push('·'.repeat(d) + k); fields(v[k], d + 1, out);
        }
        return out;
      };
      const origFetch = window.fetch;
      window.fetch = function(input, init) {
        const url = typeof input === 'string' ? input : (input && input.url) || '';
        const method = (init && init.method) || (input && input.method) || 'GET';
        const p = origFetch.apply(this, arguments);
        if (relevant(url)) p.then(r => {
          const done = f => post({source: 'web-fetch', method, url: String(url), status: r.status, fields: f});
          try { r.clone().json().then(j => done(fields(j, 0, []))).catch(() => done([])); }
          catch (e) { done([]); }
        }).catch(() => post({source: 'web-fetch', method, url: String(url), status: -1, fields: []}));
        return p;
      };
      const origOpen = XMLHttpRequest.prototype.open;
      const origSend = XMLHttpRequest.prototype.send;
      XMLHttpRequest.prototype.open = function(method, url) {
        this.__ddProbe = {method, url: String(url)};
        return origOpen.apply(this, arguments);
      };
      XMLHttpRequest.prototype.send = function() {
        const info = this.__ddProbe;
        if (info && relevant(info.url)) this.addEventListener('loadend', () => {
          let f = [];
          try { f = fields(JSON.parse(this.responseText), 0, []); } catch (e) {}
          post({source: 'web-xhr', method: info.method, url: info.url, status: this.status, fields: f});
        });
        return origSend.apply(this, arguments);
      };
    })();
    """#

    static func install(in cfg: WKWebViewConfiguration) {
        guard enabled else { return }
        cfg.userContentController.addUserScript(
            WKUserScript(source: hookJS, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        cfg.userContentController.add(DDMallProbeHandler(), name: "ddMallProbe")
    }
}

final class DDMallProbeHandler: NSObject, WKScriptMessageHandler {
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? String,
              let data = body.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let urlStr = obj["url"] as? String, let url = URL(string: urlStr) else { return }
        Task { @MainActor in DDMallProbe.record(source: obj["source"] as? String ?? "web",
                           method: obj["method"] as? String ?? "GET",
                           url: url,
                           status: obj["status"] as? Int ?? 0,
                           fields: (obj["fields"] as? [String]) ?? []) }
    }
}

struct DDMallProbeEntry: Codable, Identifiable {
    var id: String { "\(ts.timeIntervalSince1970)-\(host)\(path)-\(status)" }
    let ts: Date
    let source: String
    let method: String
    let host: String
    let path: String
    let queryNames: [String]
    let status: Int
    let fields: [String]
}

@MainActor
final class DDMallProbeStore: ObservableObject {
    static let shared = DDMallProbeStore()
    @Published private(set) var entries: [DDMallProbeEntry] = []
    private let cap = 800

    private var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("dd-mall-probe.json")
    }

    init() { load() }

    func append(_ e: DDMallProbeEntry) {
        if let last = entries.last, last.host == e.host, last.path == e.path,
           last.status == e.status, last.source == e.source { return } // 连续重复只记一条
        entries.append(e)
        if entries.count > cap { entries.removeFirst(entries.count - cap) }
        save()
    }

    func clear() { entries = []; save() }

    private func load() {
        guard let d = try? Data(contentsOf: fileURL),
              let list = try? JSONDecoder().decode([DDMallProbeEntry].self, from: d) else { return }
        entries = list
    }

    private func save() {
        guard let d = try? JSONEncoder().encode(entries) else { return }
        try? d.write(to: fileURL, options: .atomic)
    }

    /// 导出脱敏文本（可直接发回排查）
    func exportFile() -> URL? {
        let fmt = DateFormatter(); fmt.dateFormat = "HH:mm:ss"
        var lines = ["\(DDBrand.displayName) 商城探针日志（脱敏：仅域名/路径/参数名/状态码/字段名）",
                     "共 \(entries.count) 条", ""]
        for e in entries {
            lines.append("[\(fmt.string(from: e.ts))] \(e.source) \(e.method) \(e.status) \(e.host)\(e.path)")
            if !e.queryNames.isEmpty { lines.append("  参数名: \(e.queryNames.joined(separator: ","))") }
            if !e.fields.isEmpty { lines.append("  字段名: \(e.fields.joined(separator: ","))") }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(DDBrand.id)-mall-probe.txt")
        do { try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8); return url }
        catch { return nil }
    }
}

/// 设置 → 商城探针（临时）：开关 + 记录数 + 导出 + 清空 + 操作说明
struct DDMallProbeScreen: View {
    @AppStorage(DDMallProbe.enabledKey) private var enabled = false
    @ObservedObject private var store = DDMallProbeStore.shared
    @State private var exportURL: URL?

    var body: some View {
        List {
            Section {
                Toggle("开启商城探针", isOn: $enabled)
                    .accessibilityIdentifier("settings.mallProbe.toggle")
                HStack { Text("已记录"); Spacer(); Text("\(store.entries.count) 条").foregroundStyle(.secondary) }
                if let exportURL {
                    DDShareLink(item: exportURL) { Label("导出探针日志", systemImage: "square.and.arrow.up") }
                }
                Button("清空记录", role: .destructive) { store.clear(); exportURL = nil }
            } footer: {
                Text("临时排查用，默认关。只记域名、路径、参数名、状态码、响应字段名，不记 Cookie、账号和任何内容。开启后小黄车点按改走 App 内网页详情；探完请关掉。")
            }
            Section("怎么探") {
                Text("1. 打开开关\n2. 回首页刷到带小黄车的视频，点小黄车进商品页，上下滑、点店铺/评价等\n3. 用搜索搜一个商品词，点结果\n4. 回这里点「导出探针日志」，把文件发回")
                    .font(.footnote)
            }
            if !store.entries.isEmpty {
                Section("最近记录") {
                    ForEach(store.entries.suffix(20).reversed()) { e in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(e.method) \(e.status) \(e.host)").font(.caption.weight(.semibold))
                            Text(e.path).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                }
            }
        }
        .navigationTitle("商城探针")
        .onAppear { exportURL = store.exportFile() }
        .ddOnChange(of: store.entries.count) { _, _ in exportURL = store.exportFile() }
    }
}
