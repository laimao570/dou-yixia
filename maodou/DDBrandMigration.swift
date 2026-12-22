import Foundation
import Security

/// 改名数据迁移：旧品牌存储键与旧钥匙串 service 一次性搬到猫抖（maodou）名下。
/// 历史前缀：douduo_（1.2.6 前）→ douyixia_ / douliangxia_（1.4.5 前）→ maodou_ / maodouios15_（1.4.6 起）。
/// 在 App init 最前面调用，早于任何 @AppStorage / 账号读取；新键已有值时不覆盖，搬完删旧键。
/// 注意：1.4.6 同时换了 bundle id，系统按新 App 建沙盒，旧 App 的 UserDefaults 默认不在新沙盒里；
/// 本迁移覆盖同沙盒内残留旧键的情形（及钥匙串同访问组可达时），跨沙盒数据无法由 App 自行读取。
enum DDBrandMigration {
    private static let doneKey = DDBrand.key("rename_migration_v2_applied")
    #if DOU_IOS15
    private static let oldKeyPrefixes = ["douliangxia_", "douduo_"]
    private static let oldKeychainServices = ["com.douliangxia.accounts", "me.rrmm.douduo.accounts"]
    #else
    private static let oldKeyPrefixes = ["douyixia_", "douduo_"]
    private static let oldKeychainServices = ["com.douyixia.accounts", "me.rrmm.douduo.accounts"]
    #endif
    private static let newKeyPrefix = DDBrand.storagePrefix
    private static let newKeychainService = DDBrand.keychainService

    static func apply() {
        let d = UserDefaults.standard
        if !d.bool(forKey: doneKey) {
            for oldPrefix in oldKeyPrefixes {
                for (key, value) in d.dictionaryRepresentation() where key.hasPrefix(oldPrefix) {
                    let newKey = newKeyPrefix + key.dropFirst(oldPrefix.count)
                    if d.object(forKey: newKey) == nil { d.set(value, forKey: newKey) }
                    d.removeObject(forKey: key)
                }
            }
            for service in oldKeychainServices { migrateKeychain(from: service) }
            d.set(true, forKey: doneKey)
        }
    }

    /// 旧钥匙串整份搬家：枚举旧 service 全部条目（账号 cookie + extras），新 service 没有才写入，搬完删旧条目。
    private static func migrateKeychain(from oldKeychainService: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: oldKeychainService,
            kSecReturnAttributes as String: true,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let items = out as? [[String: Any]] else { return }
        for item in items {
            guard let account = item[kSecAttrAccount as String] as? String,
                  let data = item[kSecValueData as String] as? Data else { continue }
            let newQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: newKeychainService,
                kSecAttrAccount as String: account,
            ]
            var existing: CFTypeRef?
            if SecItemCopyMatching(newQuery as CFDictionary, &existing) == errSecItemNotFound {
                var add = newQuery
                add[kSecValueData as String] = data
                add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
                SecItemAdd(add as CFDictionary, nil)
            }
            SecItemDelete([
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: oldKeychainService,
                kSecAttrAccount as String: account,
            ] as CFDictionary)
        }
    }
}
