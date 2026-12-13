import Darwin
import Dispatch
import Foundation

public enum ThermalLevel: Int, Sendable, Equatable, Comparable, Codable {
    case nominal
    case fair
    case serious
    case critical

    public static func < (lhs: ThermalLevel, rhs: ThermalLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public enum MemoryPressureLevel: Int, Sendable, Equatable, Comparable {
    case unknown
    case normal
    case warning
    case critical

    public static func < (lhs: MemoryPressureLevel, rhs: MemoryPressureLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public enum ResourceHealth: Sendable, Equatable {
    case normal
    case vigilance
    case degraded
}

public struct ResourceSnapshot: Sendable, Equatable {
    public let timestamp: Date
    public let thermalLevel: ThermalLevel
    public let lowPowerModeEnabled: Bool
    public let processorCount: Int
    public let activeProcessorCount: Int
    public let physicalMemoryBytes: UInt64
    public let processMemoryBytes: UInt64
    public let processCPUPercent: Double?
    public let memoryPressure: MemoryPressureLevel

    public init(
        timestamp: Date = Date(),
        thermalLevel: ThermalLevel,
        lowPowerModeEnabled: Bool,
        processorCount: Int,
        activeProcessorCount: Int,
        physicalMemoryBytes: UInt64,
        processMemoryBytes: UInt64,
        processCPUPercent: Double?,
        memoryPressure: MemoryPressureLevel
    ) {
        self.timestamp = timestamp
        self.thermalLevel = thermalLevel
        self.lowPowerModeEnabled = lowPowerModeEnabled
        self.processorCount = processorCount
        self.activeProcessorCount = activeProcessorCount
        self.physicalMemoryBytes = physicalMemoryBytes
        self.processMemoryBytes = processMemoryBytes
        self.processCPUPercent = processCPUPercent
        self.memoryPressure = memoryPressure
    }

    public var health: ResourceHealth {
        if thermalLevel >= .serious || memoryPressure == .critical {
            return .degraded
        }
        if thermalLevel == .fair || lowPowerModeEnabled || memoryPressure == .warning
            || activeProcessorCount < processorCount {
            return .vigilance
        }
        return .normal
    }
}

public protocol ResourceMonitoring: Sendable {
    func sample() -> ResourceSnapshot
}

public final class LiveResourceMonitor: ResourceMonitoring, @unchecked Sendable {
    private let lock = NSLock()
    private let processInfo: ProcessInfo
    private let pressureSource: any DispatchSourceMemoryPressure
    private var pressure: MemoryPressureLevel = .unknown
    private var previousCPUTime: Double?
    private var previousSampleDate: Date?

    public init(processInfo: ProcessInfo = .processInfo) {
        self.processInfo = processInfo
        let source = DispatchSource.makeMemoryPressureSource(eventMask: .all, queue: .global(qos: .utility))
        pressureSource = source
        source.setEventHandler { [weak self] in
            self?.recordMemoryPressure()
        }
        source.activate()
    }

    deinit {
        pressureSource.cancel()
    }

    public func sample() -> ResourceSnapshot {
        let now = Date()
        let cpuTime = Self.cpuTime()
        let cpuPercent = lock.withLock { () -> Double? in
            defer {
                previousCPUTime = cpuTime
                previousSampleDate = now
            }
            guard let previousCPUTime, let previousSampleDate else { return nil }
            let wallTime = now.timeIntervalSince(previousSampleDate)
            guard wallTime > 0 else { return nil }
            let maximum = Double(max(1, processInfo.activeProcessorCount)) * 100
            return min(maximum, max(0, (cpuTime - previousCPUTime) / wallTime * 100))
        }
        let currentPressure = lock.withLock { pressure }
        return ResourceSnapshot(
            timestamp: now,
            thermalLevel: Self.thermalLevel(processInfo.thermalState),
            lowPowerModeEnabled: processInfo.isLowPowerModeEnabled,
            processorCount: processInfo.processorCount,
            activeProcessorCount: processInfo.activeProcessorCount,
            physicalMemoryBytes: processInfo.physicalMemory,
            processMemoryBytes: Self.residentMemory(),
            processCPUPercent: cpuPercent,
            memoryPressure: currentPressure
        )
    }

    private func recordMemoryPressure() {
        let event = pressureSource.data
        let value: MemoryPressureLevel
        if event.contains(.critical) {
            value = .critical
        } else if event.contains(.warning) {
            value = .warning
        } else if event.contains(.normal) {
            value = .normal
        } else {
            value = .unknown
        }
        lock.withLock { pressure = value }
    }

    private static func thermalLevel(_ state: ProcessInfo.ThermalState) -> ThermalLevel {
        switch state {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        @unknown default: .fair
        }
    }

    private static func residentMemory() -> UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(
            MemoryLayout<mach_task_basic_info_data_t>.size / MemoryLayout<natural_t>.size
        )
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                task_info(
                    mach_task_self_,
                    task_flavor_t(MACH_TASK_BASIC_INFO),
                    rebound,
                    &count
                )
            }
        }
        return result == KERN_SUCCESS ? UInt64(info.resident_size) : 0
    }

    private static func cpuTime() -> Double {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else { return 0 }
        return timeInterval(usage.ru_utime) + timeInterval(usage.ru_stime)
    }

    private static func timeInterval(_ value: timeval) -> Double {
        Double(value.tv_sec) + Double(value.tv_usec) / 1_000_000
    }
}

public extension DiagnosticResult {
    var generatedTokensPerSecond: Double? {
        guard let generatedTokens, duration > .zero else { return nil }
        let components = duration.components
        let seconds = Double(components.seconds) + Double(components.attoseconds) / 1e18
        guard seconds > 0 else { return nil }
        return Double(generatedTokens.count) / seconds
    }
}

public enum ResourceFormatting {
    public static func bytes(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .memory)
    }

    public static func percent(_ value: Double) -> String {
        value.formatted(
            .number.locale(Locale(identifier: "fr_FR")).precision(.fractionLength(0))
        ) + " %"
    }

    public static func tokensPerSecond(_ value: Double) -> String {
        value.formatted(
            .number.locale(Locale(identifier: "fr_FR")).precision(.fractionLength(1))
        ) + " tokens/s"
    }
}
