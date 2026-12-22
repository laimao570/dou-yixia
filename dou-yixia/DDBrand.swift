import Foundation

/// 双包品牌分流（洋洋 2026-12-22 拍板：一套代码双包）。
/// 同一份源码编两个 target：
/// - dou-yixia（iOS 26+，com.douyixia.app，显示名「dou一下」）
/// - dou-yixia-ios15（iOS 15+，com.douliangxia.app，显示名「dou 一下 for iOS15」，
///   编译条件 DOU_IOS15；bundle 与存储键沿用原 dou 两下，老用户覆盖安装数据不丢）
///
/// 显示名 / 存储键前缀 / 钥匙串 service / 更新源全部只从这里取，
/// 业务代码里不再写死品牌字面量。版本号双包同号（project.yml 统一维护）。
enum DDBrand {
    #if DOU_IOS15
    static let isIOS15Package = true
    /// 桌面 / 开屏 / 关于页显示名
    static let displayName = "dou 一下 for iOS15"
    /// 内部标识：队列名 / 通知名 / URL scheme / 家族列表 id 的前缀
    static let id = "douliangxia"
    /// UserDefaults 存储键前缀（沿用 dou 两下，覆盖安装不丢设置与账号）
    static let storagePrefix = "douliangxia_"
    static let bundleID = "com.douliangxia.app"
    /// 钥匙串 service（沿用 dou 两下，登录态不丢）
    static let keychainService = "com.douliangxia.accounts"
    /// 更新检查读的软件源（与 iOS 26 包同仓不同文件，版本号同号、下载链接各指各的 IPA）
    static let updateSourceFile = "douyixia-ios15.json"
    #else
    static let isIOS15Package = false
    static let displayName = "dou一下"
    static let id = "douyixia"
    static let storagePrefix = "douyixia_"
    static let bundleID = "com.douyixia.app"
    static let keychainService = "com.douyixia.accounts"
    static let updateSourceFile = "douyixia.json"
    #endif

    /// 双包同仓发布：一个 Release 带两个 IPA
    static let repo = "laimao570/dou-yixia"
    static let repoName = "dou-yixia"
    static var repoURL: URL { URL(string: "https://github.com/\(repo)")! }
    static var updatePage: URL { URL(string: "https://github.com/\(repo)/releases/latest")! }
    static var updateSourceURL: URL {
        URL(string: "https://raw.githubusercontent.com/\(repo)/main/docs/source/\(updateSourceFile)")!
    }
    static var userAgent: String { "\(repoName)-iOS" }
    /// App 内深链 scheme（展开标题 / hashtag 等内部跳转，沿用各包旧值）
    static var urlScheme: String { id }

    /// 存储键：DDBrand.key("accounts_v1") → "douyixia_accounts_v1" / "douliangxia_accounts_v1"
    static func key(_ suffix: String) -> String { storagePrefix + suffix }
}
