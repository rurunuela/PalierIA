import Darwin
import Foundation

public struct MachineDiagnostic: Sendable, Equatable {
    public let macOSVersion: String
    public let chip: String
    public let memoryGB: Int

    public init(macOSVersion: String, chip: String, memoryGB: Int) {
        self.macOSVersion = macOSVersion
        self.chip = chip
        self.memoryGB = memoryGB
    }

    public static func current() -> MachineDiagnostic {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return MachineDiagnostic(
            macOSVersion: "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)",
            chip: chipName(),
            memoryGB: Int(ProcessInfo.processInfo.physicalMemory / 1_073_741_824)
        )
    }

    private static func chipName() -> String {
        var length = 0
        guard sysctlbyname("machdep.cpu.brand_string", nil, &length, nil, 0) == 0,
              length > 1 else {
            return "Puce non identifiée"
        }
        var buffer = [UInt8](repeating: 0, count: length)
        let status = buffer.withUnsafeMutableBytes { bytes in
            sysctlbyname("machdep.cpu.brand_string", bytes.baseAddress, &length, nil, 0)
        }
        guard status == 0 else {
            return "Puce non identifiée"
        }
        return String(decoding: buffer.prefix(while: { $0 != 0 }), as: UTF8.self)
    }
}
