import Foundation
import Security

struct WidgetPack: Codable, Equatable {
    let name: String
    let date: Date?
    let percent: Int?
    let volts, watts, cell, board: Double?
    let celsius: Bool
    let station: Bool
    let redodo: Bool
    var charge: String { percent.map { "\($0)%" } ?? "—" }
    var voltage: String { volts.map { String(format:"%.2f V",$0) } ?? "—" }
    var power: String { watts.map { String(format:"%+.1f W",$0) } ?? "—" }
    func temperature(_ value:Double?) -> String {
        value.map { String(format:"%.1f",$0) + (celsius ? "°C" : "°F") } ?? "—"
    }
}

enum WidgetData {
    static let kind = "WireBATStatus"
    private static var query:[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrAccessGroup as String:"KTV9W3H439.com.wireproof.wirebat",
         kSecAttrService as String:"com.wireproof.wirebat.widget",
         kSecAttrAccount as String:"snapshot.v1"]
    }
    static func read() -> [WidgetPack] {
        var q = query
        q[kSecReturnData as String] = true
        var result:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&result) == errSecSuccess,
              let data = result as? Data else { return [] }
        return (try? JSONDecoder().decode([WidgetPack].self,from:data)) ?? []
    }
    static func save(_ packs:[WidgetPack]) -> Bool {
        guard let data = try? JSONEncoder().encode(packs) else { return false }
        let attributes:[String:Any] = [kSecValueData as String:data,
            kSecAttrAccessible as String:kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let result = SecItemUpdate(query as CFDictionary,attributes as CFDictionary)
        if result == errSecItemNotFound {
            return SecItemAdd(query.merging(attributes){ _,new in new } as CFDictionary,nil) == errSecSuccess
        }
        return result == errSecSuccess
    }
}
