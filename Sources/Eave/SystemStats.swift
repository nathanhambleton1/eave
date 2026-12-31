import AppKit
import Darwin
import IOKit
import IOKit.ps
import Observation

/// Processor, graphics, memory and network use, read straight from the kernel. Only runs while it's on screen.
@MainActor @Observable
final class SystemStats {
    static let shared = SystemStats()

    private(set) var cpu = 0.0
    private(set) var gpu = 0.0
    private(set) var memoryUsed = 0.0
    let memoryTotal = Double(ProcessInfo.processInfo.physicalMemory)
    private(set) var down = 0.0
    private(set) var up = 0.0
    private(set) var battery: (percent: Int, charging: Bool)?
    private(set) var diskFree = 0.0
    private(set) var apps: [AppUsage] = []

    var memory: Double { memoryUsed / memoryTotal }

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var round = 0
    @ObservationIgnored private let kernel = KernelSampler()
    @ObservationIgnored private let processes = ProcessSampler()

    func run(_ on: Bool) {
        if !on {
            timer?.invalidate()
            timer = nil
            return
        }
        guard timer == nil, !Snapshots.requested || Benchmark.requested else { return }
        // Rates need two readings: take one now and the next soon after.
        round = 0
        kernel.reset()
        processes.reset()
        sample()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { if self.timer != nil { self.sample() } }
        let pause = max(Prefs.shared.settings.readingsEvery, Prefs.shared.isEased ? 5 : 0.5)
        let timer = Timer(timeInterval: pause, repeats: true) { _ in MainActor.assumeIsolated { SystemStats.shared.sample() } }
        timer.tolerance = pause / 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func sample() {
        kernel.sample(everything: round % 10 == 0) { new in
            let stats = SystemStats.shared
            // The panel may have closed in the meantime.
            guard stats.timer != nil else { return }
            stats.cpu = new.cpu ?? stats.cpu
            stats.gpu = new.gpu ?? 0
            stats.memoryUsed = new.memoryUsed ?? stats.memoryUsed
            if let net = new.net { (stats.down, stats.up) = net }
            if let slow = new.slow { (stats.battery, stats.diskFree) = slow }
        }
        // Listing every process costs more than the rest together, so only when the list is showing.
        if NotchModel.shared.tab == .system || round == 0, round < 2 || round % 2 == 0 {
            processes.sample { apps in if !apps.isEmpty { SystemStats.shared.apps = apps } }
        }
        round += 1
    }

    /// Made-up readings for pictures, so nobody's real apps end up in one.
    func showSample(cpu: Double, gpu: Double, down: Double, up: Double) {
        (self.cpu, self.gpu, self.down, self.up) = (cpu, gpu, down, up)
        memoryUsed = memoryTotal * 0.54
        battery = (82, false)
        diskFree = 412_000_000_000
        apps = [("Safari", 0.31, 2.1), ("Music", 0.09, 0.4), ("Maps", 0.07, 0.6), ("Photos", 0.05, 1.3), ("Notes", 0.03, 0.2), ("Calendar", 0.01, 0.1)].map {
            let path = $0.0 == "Safari" ? "/System/Cryptexes/App/System/Applications/Safari.app" : "/System/Applications/\($0.0).app"
            return AppUsage(id: path, name: $0.0, cpu: $0.1, memory: $0.2 * 1_073_741_824, isApp: true)
        }
    }
}

/// Everything but the list of apps. Works on its own queue: asking the graphics driver and the disk can take
/// longer than a frame, and the first reading is taken just as the panel starts to open.
private final class KernelSampler: @unchecked Sendable {
    struct Reading: Sendable {
        var cpu: Double?, gpu: Double?, memoryUsed: Double?
        var net: (down: Double, up: Double)?
        /// Changes slowly, so it isn't in every reading.
        var slow: (battery: (percent: Int, charging: Bool)?, diskFree: Double)?
    }

    private let queue = DispatchQueue(label: "eave.kernel", qos: .userInitiated)
    private var lastTicks: [UInt32]?
    private var lastNet: (down: UInt64, up: UInt64, at: TimeInterval)?

    func reset() {
        queue.async { self.lastTicks = nil; self.lastNet = nil }
    }

    func sample(everything: Bool, _ done: @escaping @MainActor (Reading) -> Void) {
        queue.async {
            var new = Reading(cpu: self.cpuLoad(), gpu: Self.gpuLoad(), memoryUsed: Self.usedMemory(), net: self.networkRate())
            if everything {
                let home = URL(fileURLWithPath: NSHomeDirectory())
                let free = (try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
                new.slow = (Self.readBattery(), Double(free ?? 0))
            }
            let reading = new
            DispatchQueue.main.async { MainActor.assumeIsolated { done(reading) } }
        }
    }

    private func cpuLoad() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let ticks = [info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3]  // user, system, idle, nice
        defer { lastTicks = ticks }
        guard let last = lastTicks else { return nil }
        let delta = zip(ticks, last).map { Double($0 &- $1) }
        let total = delta.reduce(0, +)
        return total > 0 ? 1 - delta[2] / total : nil
    }

    private static func gpuLoad() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var best: Double?
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, nil, 0)?.takeRetainedValue() as? [String: Any]
            if let percent = stats?["Device Utilization %"] as? Double { best = max(best ?? 0, percent / 100) }
        }
        return best
    }

    /// App memory + wired + compressed, which is what Activity Monitor calls "Memory Used".
    private static func usedMemory() -> Double? {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let app = Double(vm.internal_page_count) - Double(vm.purgeable_count)
        return (app + Double(vm.wire_count) + Double(vm.compressor_page_count)) * Double(getpagesize())
    }

    private func networkRate() -> (down: Double, up: Double)? {
        guard let total = Self.networkBytes() else { return nil }
        let now = ProcessInfo.processInfo.systemUptime
        defer { lastNet = (total.down, total.up, now) }
        guard let last = lastNet, now > last.at else { return nil }
        // An interface that disappears takes its count with it, so the total can go down.
        return (total.down >= last.down ? Double(total.down - last.down) / (now - last.at) : 0,
                total.up >= last.up ? Double(total.up - last.up) / (now - last.at) : 0)
    }

    /// Wi-Fi and Ethernet only. A VPN's traffic goes through these too, so counting its own interface would double it.
    private static func networkBytes() -> (down: UInt64, up: UInt64)? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return nil }
        var down: UInt64 = 0, up: UInt64 = 0, offset = 0
        buffer.withUnsafeBytes { raw in
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(message.ifm_index), &name) != nil, String(cString: name).hasPrefix("en") {
                        down += message.ifm_data.ifi_ibytes
                        up += message.ifm_data.ifi_obytes
                    }
                }
                offset += Int(header.ifm_msglen)
            }
        }
        return (down, up)
    }

    private static func readBattery() -> (percent: Int, charging: Bool)? {
        let blob = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(blob).takeRetainedValue() as [CFTypeRef]
        for source in sources {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  let level = info[kIOPSCurrentCapacityKey] as? Int, let full = info[kIOPSMaxCapacityKey] as? Int, full > 0 else { continue }
            return (level * 100 / full, info[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        }
        return nil
    }
}

struct AppUsage: Identifiable, Sendable {
    let id: String  // the app's or program's path
    let name: String
    let cpu: Double  // 1 is one full core
    let memory: Double
    let isApp: Bool
}

/// What each app is using, with its helper processes added up. Works on its own queue.
final class ProcessSampler: @unchecked Sendable {
    private let queue = DispatchQueue(label: "eave.processes", qos: .utility)
    private var last: [pid_t: UInt64] = [:]
    private var lastAt: UInt64 = 0
    private var paths: [pid_t: String] = [:]
    private let nanosPerTick: Double = {
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        return Double(base.numer) / Double(base.denom)
    }()

    func reset() {
        queue.async { self.last = [:]; self.lastAt = 0; self.paths = [:] }
    }

    func sample(_ done: @escaping @MainActor ([AppUsage]) -> Void) {
        queue.async {
            let apps = self.read()
            DispatchQueue.main.async { MainActor.assumeIsolated { done(apps) } }
        }
    }

    private func read() -> [AppUsage] {
        var pids = [pid_t](repeating: 0, count: 4096)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        guard count > 0 else { return [] }
        let now = mach_absolute_time()
        let elapsed = Double(now - lastAt)
        var current: [pid_t: UInt64] = [:]
        var groups: [String: (cpu: Double, memory: Double)] = [:]

        for pid in pids.prefix(count) where pid > 0 {
            var usage = rusage_info_v2()
            let result = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
            }
            guard result == 0 else { continue }  // someone else's process
            let time = usage.ri_user_time + usage.ri_system_time
            current[pid] = time
            let path = paths[pid] ?? Self.path(of: pid)
            paths[pid] = path
            guard !path.isEmpty else { continue }
            var cpu = 0.0
            if lastAt > 0, let before = last[pid], time >= before { cpu = Double(time - before) / elapsed }
            let key = Self.group(path)
            let sum = groups[key] ?? (0, 0)
            groups[key] = (sum.cpu + cpu, sum.memory + Double(usage.ri_phys_footprint))
        }
        let first = lastAt == 0
        last = current
        lastAt = now
        paths = paths.filter { current[$0.key] != nil }
        if first { return [] }
        return groups.map { path, sum in
            let url = URL(fileURLWithPath: path)
            let isApp = path.hasSuffix(".app")
            return AppUsage(id: path, name: isApp ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent,
                            cpu: sum.cpu, memory: sum.memory, isApp: isApp)
        }
    }

    private static func path(of pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : ""
    }

    /// Chrome's dozens of helpers live inside Google Chrome.app, so the outermost app stands for all of them.
    static func group(_ path: String) -> String {
        guard let end = path.range(of: ".app/") else { return path }
        return String(path[..<path.index(before: end.upperBound)])
    }
}

enum Format {
    static func percent(_ value: Double) -> String { "\(Int((min(max(value, 0), 1) * 100).rounded()))%" }

    static func gigabytes(_ bytes: Double) -> String {
        let gb = bytes / 1_073_741_824
        return gb >= 1 ? String(format: gb >= 100 ? "%.0f GB" : "%.1f GB", gb) : String(format: "%.0f MB", bytes / 1_048_576)
    }

    /// As the Finder counts, in thousands.
    static func size(_ bytes: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }

    static func rate(_ bytes: Double) -> String {
        if bytes >= 1_000_000 { return String(format: bytes >= 100_000_000 ? "%.0f MB/s" : "%.1f MB/s", bytes / 1_000_000) }
        return String(format: "%.0f KB/s", bytes / 1000)
    }

    static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}
