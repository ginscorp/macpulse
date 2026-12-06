import Foundation
import SystemConfiguration

struct InternetInterface {
    let systemRoute: String?
    let uplink: String?

    static func read(from interfaces: [LiveInterface]) -> Self {
        let keys = ["State:/Network/Global/IPv4", "State:/Network/Global/IPv6",
                    "Setup:/Network/Global/IPv4"]
        let patterns = ["^State:/Network/Service/[^/]+/IPv[46]$",
                        "^Setup:/Network/Service/[^/]+/Interface$"]
        let configuration = SCDynamicStoreCopyMultiple(nil, keys as CFArray, patterns as CFArray)
            as? [String: [String: Any]] ?? [:]
        return resolve(configuration, interfaces: interfaces)
    }

    static func resolve(_ configuration: [String: [String: Any]], interfaces: [LiveInterface]) -> Self {
        let primary = ["IPv4", "IPv6"].compactMap {
            configuration["State:/Network/Global/\($0)"]?["PrimaryInterface"] as? String
        }
        let active = interfaces.filter(\.up).map(\.name)
        func isUplink(_ name: String) -> Bool {
            // enN covers Wi-Fi, Ethernet and tethering. Configured bridges,
            // VLANs and bonds can also be the system's uplink.
            ["en", "bridge", "vlan", "bond"].contains { prefix in
                name.hasPrefix(prefix) && Int(name.dropFirst(prefix.count)) != nil
            }
        }

        if let direct = primary.first, isUplink(direct), active.contains(direct) {
            return Self(systemRoute: primary.first, uplink: direct)
        }

        let serviceOrder = configuration["Setup:/Network/Global/IPv4"]?["ServiceOrder"] as? [String] ?? []
        func routedInterface(_ key: String) -> String? {
            guard let state = configuration[key], let router = state["Router"] as? String, !router.isEmpty,
                  let id = key.split(separator: "/").dropLast().last
            else { return nil }
            let setup = configuration["Setup:/Network/Service/\(id)/Interface"]
            guard let name = state["InterfaceName"] as? String ?? setup?["DeviceName"] as? String,
                  isUplink(name), active.contains(name) else { return nil }
            return name
        }

        let ordered = serviceOrder.lazy.flatMap { id in
            ["State:/Network/Service/\(id)/IPv4", "State:/Network/Service/\(id)/IPv6"]
        }
        if let routed = ordered.lazy.compactMap(routedInterface).first
            ?? primary.dropFirst().first(where: { isUplink($0) && active.contains($0) }) {
            return Self(systemRoute: primary.first, uplink: routed)
        }
        let otherRoutes = Set(configuration.keys.filter { $0.hasPrefix("State:/Network/Service/") }
            .compactMap(routedInterface))
        let physical = active.filter { $0.hasPrefix("en") && isUplink($0) }
        let unambiguous = otherRoutes.isEmpty ? physical : Array(otherRoutes)
        return Self(systemRoute: primary.first, uplink: unambiguous.count == 1 ? unambiguous.first : nil)
    }
}
