import Foundation

/// How hard the GPU works: the share of time it is on, its clock and its power. A GPU can be on for a whole frame and
/// still run slowly, which a frame's GPU time does not show. Read from IOReport, a private macOS library that needs
/// no administrator rights; `init` fails where a macOS version changed it.
final class GPUMeter {
    struct Reading { let busy, clock, watts: Double }

    private typealias Channels = @convention(c) (CFString?, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFMutableDictionary>?
    private typealias Merge = @convention(c) (CFMutableDictionary, CFMutableDictionary, CFTypeRef?) -> Void
    private typealias Subscribe = @convention(c) (UnsafeRawPointer?, CFMutableDictionary, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>, UInt64, CFTypeRef?) -> UnsafeRawPointer?
    private typealias Sample = @convention(c) (UnsafeRawPointer, CFMutableDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias Delta = @convention(c) (CFDictionary, CFDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias Name = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    private typealias Count = @convention(c) (CFDictionary) -> Int32
    private typealias Value = @convention(c) (CFDictionary, Int32) -> Int64

    private let subscription: UnsafeRawPointer
    private let channels: CFMutableDictionary
    private let sample: Sample, delta: Delta, name: Name, count: Count, residency: Value, integer: Value
    private var last: (CFDictionary, Date)?

    init?() {
        guard let lib = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW) else { return nil }
        func load<T>(_ symbol: String, _: T.Type) -> T? { dlsym(lib, symbol).map { unsafeBitCast($0, to: T.self) } }
        guard let copy = load("IOReportCopyChannelsInGroup", Channels.self), let merge = load("IOReportMergeChannels", Merge.self),
              let subscribe = load("IOReportCreateSubscription", Subscribe.self),
              let sample = load("IOReportCreateSamples", Sample.self), let delta = load("IOReportCreateSamplesDelta", Delta.self),
              let name = load("IOReportChannelGetChannelName", Name.self), let count = load("IOReportStateGetCount", Count.self),
              let residency = load("IOReportStateGetResidency", Value.self),
              let integer = load("IOReportSimpleGetIntegerValue", Value.self),
              let states = copy("GPU Stats" as CFString, "GPU Performance States" as CFString, 0, 0, 0)?.takeRetainedValue(),
              let energy = copy("Energy Model" as CFString, nil, 0, 0, 0)?.takeRetainedValue() else { return nil }
        merge(states, energy, nil)
        var out: Unmanaged<CFMutableDictionary>?
        guard let subscription = subscribe(nil, states, &out, 0, nil), let channels = out?.takeUnretainedValue() else { return nil }
        self.subscription = subscription
        self.channels = channels
        (self.sample, self.delta, self.name, self.count, self.residency, self.integer) = (sample, delta, name, count, residency, integer)
    }

    /// Since the last call; nil the first time.
    func read() -> Reading? {
        guard let now = sample(subscription, channels, nil)?.takeRetainedValue() else { return nil }
        let at = Date()
        defer { last = (now, at) }
        guard let (before, then) = last, let change = delta(before, now, nil)?.takeRetainedValue() as NSDictionary?,
              let list = change["IOReportChannels"] as? [CFDictionary] else { return nil }
        var busy = 0.0, clock = 0.0, watts = 0.0
        for channel in list {
            switch name(channel)?.takeUnretainedValue() as String? {
            case "GPUPH":
                // State 0 is off, the rest are clock steps from slowest to fastest.
                let time = (0..<count(channel)).map { Double(residency(channel, $0)) }
                let on = time.dropFirst().reduce(0, +)
                guard on > 0, time.count > 2 else { continue }
                busy = on / time.reduce(0, +)
                clock = zip(time.indices, time).map { Double($0) * $1 }.reduce(0, +) / on / Double(time.count - 1)
            case "GPU Energy": watts = Double(integer(channel, 0)) / 1e9 / at.timeIntervalSince(then)
            default: break
            }
        }
        return Reading(busy: busy, clock: clock, watts: watts)
    }
}
