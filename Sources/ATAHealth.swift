import Foundation
import IOKit

struct ATAAttributes: Sendable {
    let temperature: Int?
    let powerOnHours: UInt32?
    let reallocatedSectors: UInt32?
    let pendingSectors: UInt32?
    let offlineUncorrectable: UInt32?

    static func decode(_ data: Data, model: String?) -> Self? {
        let bytes = [UInt8](data)
        guard bytes.count == 512, (bytes[0] != 0 || bytes[1] != 0),
              !(bytes[0] == 255 && bytes[1] == 255),
              bytes.reduce(UInt8(0), &+) == 0 else { return nil }

        var raw: [UInt8: ArraySlice<UInt8>] = [:]
        for offset in stride(from: 2, to: 362, by: 12) {
            let id = bytes[offset]
            guard id != 0 else { continue }
            guard raw[id] == nil else { return nil }
            raw[id] = bytes[(offset + 5)..<(offset + 11)]
        }
        guard !raw.isEmpty else { return nil }

        // Raw attributes are vendor specific. Limit interpretation to the
        // WD and Seagate HDD model families whose conventional layout we expect.
        let name = model?.uppercased() ?? ""
        let isWD = name.range(of: #"\bWD[0-9]{2,}[ ]*(?:EFRX|EFAX|EFZX|EFBX|NPZZ)\b"#, options: .regularExpression) != nil
        let isSeagate = name.range(of: #"\bST[0-9]{3,}(?:DM|VN|VX|NM)[0-9]*\b"#, options: .regularExpression) != nil
        guard isWD || isSeagate else {
            return Self(temperature: nil, powerOnHours: nil, reallocatedSectors: nil,
                        pendingSectors: nil, offlineUncorrectable: nil)
        }

        func temperature(_ id: UInt8) -> Int? {
            guard let byte = raw[id]?.first, (1...100).contains(byte) else { return nil }
            return Int(byte)
        }
        func counter(_ id: UInt8) -> UInt32? {
            guard let bytes = raw[id], bytes.suffix(2).allSatisfy({ $0 == 0 }) else { return nil }
            let value = bytes.prefix(4).enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << ($1.offset * 8) }
            return value == UInt32.max ? nil : value
        }

        return Self(temperature: temperature(194) ?? temperature(190), powerOnHours: counter(9),
                    reallocatedSectors: counter(5), pendingSectors: counter(197),
                    offlineUncorrectable: counter(198))
    }
}

struct ATAHealth: Sendable {
    let thresholdExceeded: Bool?
    let attributes: ATAAttributes?
}

enum ATAHealthReader {
    /// Start from the exact storage driver instance rather than a reusable BSD name.
    static func read(driverID: UInt64, model: String?) -> ATAHealth? {
        guard MemoryLayout<ATASMARTData>.size == 512 else { return nil }
        var entry = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(driverID))
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }

        // Walk from the block driver to its storage device. The device must
        // advertise the ATA interface before we try the system plug-in.
        for _ in 0..<8 {
            if IOObjectConformsTo(entry, "IOBlockStorageDevice") != 0 {
                guard IORegistryEntryCreateCFProperty(entry, "SMART Capable" as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? Bool == true else { return nil }
                return readDevice(entry, model: model)
            }
            var parent: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent) == KERN_SUCCESS else { return nil }
            IOObjectRelease(entry)
            entry = parent
        }
        return nil
    }

    private static func readDevice(_ device: io_registry_entry_t, model: String?) -> ATAHealth? {
        var plugin: UnsafeMutablePointer<UnsafeMutablePointer<IOCFPlugInInterface>?>?
        var interface: UnsafeMutablePointer<UnsafeMutablePointer<IOATASMARTInterface>?>?
        var score: Int32 = 0
        guard IOCreatePlugInInterfaceForService(device, MPATAClientID()?.takeUnretainedValue(),
                    ARPluginInterfaceID()?.takeUnretainedValue(), &plugin, &score) == KERN_SUCCESS,
              let plugin else { return nil }
        defer { IODestroyPlugInInterface(plugin) }
        let query = withUnsafeMutablePointer(to: &interface) { pointer in
            pointer.withMemoryRebound(to: Optional<LPVOID>.self, capacity: 1) {
                plugin.pointee?.pointee.QueryInterface(plugin, CFUUIDGetUUIDBytes(MPATAInterfaceID()?.takeUnretainedValue()), $0) ?? -1
            }
        }
        guard query == S_OK, let interface, let table = interface.pointee else { return nil }
        defer { _ = table.pointee.Release(interface) }

        var exceeded = DarwinBoolean(false)
        let status: Bool? = table.pointee.SMARTReturnStatus(interface, &exceeded) == KERN_SUCCESS
            ? exceeded.boolValue : nil

        var raw = ATASMARTData()
        let attributes: ATAAttributes?
        if table.pointee.SMARTReadData(interface, &raw) == KERN_SUCCESS {
            attributes = withUnsafeBytes(of: &raw) { ATAAttributes.decode(Data($0), model: model) }
        } else {
            attributes = nil
        }
        guard status != nil || attributes != nil else { return nil }
        return ATAHealth(thresholdExceeded: status, attributes: attributes)
    }
}
