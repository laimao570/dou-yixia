import Foundation
import Security

/// 1.2.6 全改名数据迁移：旧 douduo_* 存储键与旧钥匙串 service 一次性搬到本包品牌名下（douyixia_ / douliangxia_，见 DDBrand）。
/// 在 App init 最前面调用，早于任何 @AppStorage / 账号读取；新键已有值时不覆盖，搬完删旧键。
enum DDBrandMigration {
    private static let doneKey = DDBrand.key("rename_migration_v1_applied")
    private static let oldKeyPrefix = "douduo_"
    private static let newKeyPrefix = DDBrand.storagePrefix
    private static let oldKeychainService = "me.rrmm.douduo.accounts"
    private static let newKeychainService = DDBrand.keychainService

    static func apply() {
        let d = UserDefaults.standard
        if !d.bool(forKey: doneKey) {
            for (key, value) in d.dictionaryRepresentation() where key.hasPrefix(oldKeyPrefix) {
                let newKey = newKeyPrefix + key.dropFirst(oldKeyPrefix.count)
                if d.object(forKey: newKey) == nil { d.set(value, forKey: newKey) }
                d.removeObject(forKey: key)
            }
            migrateKeychain()
            d.set(true, forKey: doneKey)
        }
    }

    /// 旧钥匙串整份搬家：枚举旧 service 全部条目（账号 cookie + extras），新 service 没有才写入，搬完删旧条目。
    private static func migrateKeychain() {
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
