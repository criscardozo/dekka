import Foundation
import SystemConfiguration

enum NetworkInfo {
    /// `MacBook-Pro.local`: stable across DHCP changes, resolves fine on iPadOS.
    static var bonjourHost: String? {
        guard let name = SCDynamicStoreCopyLocalHostName(nil) as String? else { return nil }
        return "\(name).local"
    }

    /// First private IPv4 address. Android does not reliably resolve `.local`, so
    /// the phone gets the IP (reserve it in the router to keep it fixed).
    static var lanIPv4: String? {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return nil }
        defer { freeifaddrs(pointer) }

        var candidates: [(name: String, address: String)] = []
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = entry.pointee
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  (Int32(ifa.ifa_flags) & IFF_UP) != 0, (Int32(ifa.ifa_flags) & IFF_LOOPBACK) == 0
            else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0
            else { continue }
            let name = String(cString: ifa.ifa_name)
            let address = String(cString: host)
            if address.hasPrefix("192.168.") || address.hasPrefix("10.") || address.hasPrefix("172.") {
                candidates.append((name, address))
            }
        }
        // Prefer Wi-Fi/Ethernet (en*) over VPNs and bridges.
        return (candidates.first { $0.name.hasPrefix("en") } ?? candidates.first)?.address
    }
}
