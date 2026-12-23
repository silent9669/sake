import AppKit
import IOKit

/// This Mac's chip, GPU, memory and display, read once at launch.
struct MachineInfo {
    let chip: String
    let gpuCores: Int
    let performanceCores: Int
    let efficiencyCores: Int
    let memoryGB: Int
    let display: String?

    static let current = MachineInfo.detect()

    enum Tier { case entry, mid, high }

    /// Apple GPU generation from the chip name ("Apple M3 Pro" → 3).
    var generation: Int {
        guard let m = chip.range(of: #"M(\d+)"#, options: .regularExpression) else { return 0 }
        return Int(chip[m].dropFirst()) ?? 0
    }

    /// GPU cores weighted by generation. Rough calibration from Series S runs with ray tracing at
    /// 720p → 1080p: a 20-core M5 Pro reached about 27 game FPS, an 18-core M3 Pro about 20.
    var gpuScore: Double {
        let factor: [Int: Double] = [1: 1.0, 2: 1.15, 3: 1.35, 4: 1.5, 5: 1.9]
        return Double(gpuCores) * (factor[generation] ?? (generation > 5 ? 2.2 : 1.0))
    }

    var tier: Tier { gpuScore >= 45 ? .high : gpuScore >= 30 ? .mid : .entry }

    var gpuLabel: String { gpuCores > 0 ? "\(gpuCores)-core GPU" : "GPU" }
    var cpuLabel: String { "\(performanceCores)P + \(efficiencyCores)E CPU" }

    /// Memory in use across the Mac (active, wired and compressed pages), in GB.
    static func memoryInUseGB() -> Double {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        let pages = Double(stats.active_count) + Double(stats.wire_count) + Double(stats.compressor_page_count)
        return pages * Double(vm_kernel_page_size) / 1_073_741_824
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    private static func sysctlInt(_ name: String) -> Int {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname(name, &value, &size, nil, 0) == 0 ? Int(value) : 0
    }

    private static func gpuCoreCount() -> Int {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AGXAccelerator"))
        guard service != 0 else { return 0 }
        defer { IOObjectRelease(service) }
        let value = IORegistryEntryCreateCFProperty(service, "gpu-core-count" as CFString, kCFAllocatorDefault, 0)
        return (value?.takeRetainedValue() as? NSNumber)?.intValue ?? 0
    }

    private static func detect() -> MachineInfo {
        var display: String?
        if let screen = NSScreen.main {
            let scale = screen.backingScaleFactor
            let w = Int(screen.frame.width * scale)
            let h = Int(screen.frame.height * scale)
            display = "\(w) × \(h), \(screen.maximumFramesPerSecond) Hz"
        }
        return MachineInfo(
            chip: sysctlString("machdep.cpu.brand_string") ?? "Apple silicon",
            gpuCores: gpuCoreCount(),
            performanceCores: sysctlInt("hw.perflevel0.physicalcpu"),
            efficiencyCores: sysctlInt("hw.perflevel1.physicalcpu"),
            memoryGB: Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824).rounded()),
            display: display)
    }
}
