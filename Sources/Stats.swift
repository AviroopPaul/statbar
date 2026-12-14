import Darwin
import Foundation
import IOKit
import IOKit.ps

// MARK: - Formatting

func gb(_ b: UInt64) -> String { String(format: "%.1f", Double(b) / 1_073_741_824) }
func gbDec(_ b: UInt64) -> String { String(format: "%.0f", Double(b) / 1e9) }
func rate(_ bps: Double) -> String {
    let p = rateParts(bps)
    return p.1.isEmpty ? p.0 : "\(p.0) \(p.1)"
}
/// (number, unit) so views can style the unit separately.
func rateParts(_ bps: Double?) -> (String, String) {
    guard let b = bps else { return ("...", "") }
    if b >= 1e6 { return (String(format: "%.1f", b / 1e6), "MB/s") }
    if b >= 1e3 { return (String(format: "%.0f", b / 1e3), "KB/s") }
    return (String(format: "%.0f", b), "B/s")
}
func pct(_ v: Double) -> String { String(format: "%.0f%%", v) }
func hm(_ mins: Int) -> String { String(format: "%d:%02d", mins / 60, mins % 60) }
func uptimeString(_ t: TimeInterval) -> String {
    let m = Int(t) / 60
    return "\(m / 1440)d \(m % 1440 / 60)h \(m % 60)m"
}
func uptimeShort(_ t: TimeInterval) -> String {
    let m = Int(t) / 60
    return m >= 1440 ? "\(m / 1440)d \(m % 1440 / 60)h" : "\(m / 60)h \(m % 60)m"
}

// MARK: - Metric, tabs

enum Metric: String, CaseIterable {
    case ram, cpu, disk, both
    var label: String { ["ram": "RAM", "cpu": "CPU", "disk": "Disk", "both": "RAM + CPU"][rawValue]! }
}

enum Tab: Int, CaseIterable {
    case memory, cpu, disk, system
    var title: String { ["Memory", "CPU", "Disk", "System"][rawValue] }
    var symbol: String { ["memorychip", "cpu", "internaldrive", "waveform.path.ecg"][rawValue] }
    var key: String { ["memory", "cpu", "disk", "system"][rawValue] }
}

func level(_ v: Double) -> Int { v >= 80 ? 2 : (v >= 60 ? 1 : 0) }

// MARK: - Helpers

@discardableResult
func sysctlValue<T>(_ name: String, _ v: inout T) -> Bool {
    var size = MemoryLayout<T>.size
    return withUnsafeMutableBytes(of: &v) { sysctlbyname(name, $0.baseAddress, &size, nil, 0) == 0 }
}

// MARK: - Memory

struct MemStats {
    var used: UInt64 = 0
    var total: UInt64 = 0
    var app: UInt64 = 0, wired: UInt64 = 0, compressed: UInt64 = 0
    var cached: UInt64 = 0
    var swapUsed: UInt64 = 0
    var pressure: Int32 = 1
    var pct: Double { total == 0 ? 0 : Double(used) / Double(total) * 100 }
}

struct DiskInfo {
    var name = "", format = ""
    var total: UInt64 = 0, used: UInt64 = 0, purgeable: UInt64 = 0
    var free: UInt64 = 0 // plain free space
    var avail: UInt64 = 0 // free + purgeable
}

struct VolInfo { var name: String; var total: UInt64; var used: UInt64 }

struct ProcRow { var name: String; var path: String?; var value: Double }

enum Stats {
    static let pageSize = UInt64(vm_kernel_page_size)

    static func memory(full: Bool = true) -> MemStats {
        var m = MemStats()
        var total: UInt64 = 0
        sysctlValue("hw.memsize", &total)
        m.total = total
        var s = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let cap = Int(count)
        let kr = withUnsafeMutablePointer(to: &s) {
            $0.withMemoryRebound(to: integer_t.self, capacity: cap) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return m }
        let app = UInt64(s.internal_page_count) &- UInt64(s.purgeable_count)
        let pages = app &+ UInt64(s.wire_count) &+ UInt64(s.compressor_page_count)
        m.used = pages * pageSize
        if full {
            m.app = app * pageSize
            m.wired = UInt64(s.wire_count) * pageSize
            m.compressed = UInt64(s.compressor_page_count) * pageSize
            m.cached = (UInt64(s.external_page_count) + UInt64(s.purgeable_count)) * pageSize
            var sw = xsw_usage()
            if sysctlValue("vm.swapusage", &sw) { m.swapUsed = sw.xsu_used }
            var p: Int32 = 1
            sysctlValue("kern.memorystatus_vm_pressure_level", &p)
            m.pressure = p
        }
        return m
    }

    // MARK: Disk

    private static var diskCache: (info: DiskInfo, at: TimeInterval)?

    /// Cached for `maxAge` seconds: the important-usage query talks to a daemon, so keep it off the hot path.
    static func diskInfo(maxAge: TimeInterval = 0) -> DiskInfo? {
        let now = ProcessInfo.processInfo.systemUptime
        if let c = diskCache, now - c.at < maxAge { return c.info }
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
                                         .volumeAvailableCapacityKey, .volumeNameKey, .volumeLocalizedFormatDescriptionKey]
        guard let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let t = v.volumeTotalCapacity, let a = v.volumeAvailableCapacityForImportantUsage else { return nil }
        let total = UInt64(t), avail = UInt64(max(0, a))
        let plain = UInt64(max(0, v.volumeAvailableCapacity ?? 0))
        var d = DiskInfo()
        d.name = v.volumeName ?? "Macintosh HD"
        d.format = v.volumeLocalizedFormatDescription ?? ""
        d.total = total
        d.used = total > avail ? total - avail : 0
        d.avail = avail
        d.free = min(plain, avail)
        d.purgeable = avail > plain ? avail - plain : 0
        diskCache = (d, now)
        return d
    }

    static func disk(maxAge: TimeInterval = 0) -> (used: UInt64, total: UInt64)? {
        diskInfo(maxAge: maxAge).map { ($0.used, $0.total) }
    }

    static func volumes() -> [VolInfo] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
                                      .volumeAvailableCapacityForImportantUsageKey, .volumeIsBrowsableKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        var out: [VolInfo] = []
        for u in urls {
            guard let v = try? u.resourceValues(forKeys: Set(keys)), v.volumeIsBrowsable == true,
                  let t = v.volumeTotalCapacity, t > 0 else { continue }
            let a = v.volumeAvailableCapacityForImportantUsage.map { Int($0) } ?? v.volumeAvailableCapacity ?? 0
            let total = UInt64(t), avail = UInt64(max(0, a))
            out.append(VolInfo(name: v.volumeName ?? u.lastPathComponent, total: total, used: total > avail ? total - avail : 0))
        }
        return out
    }

    // MARK: Battery

    struct Battery { var pct: Int; var charging: Bool; var onAC: Bool; var minutes: Int? }

    static func battery() -> Battery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  let cur = d[kIOPSCurrentCapacityKey] as? Int else { continue }
            let mx = max(1, d[kIOPSMaxCapacityKey] as? Int ?? 100)
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false
            let onAC = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let key = charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
            var mins = d[key] as? Int
            if let m = mins, m <= 0 { mins = nil }
            return Battery(pct: cur * 100 / mx, charging: charging, onAC: onAC, minutes: mins)
        }
        return nil
    }

    // MARK: GPU

    static func gpu() -> Int? {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &it) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(it) }
        var best: Int?
        while case let e = IOIteratorNext(it), e != 0 {
            if let p = IORegistryEntryCreateCFProperty(e, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any], let u = p["Device Utilization %"] as? Int {
                best = max(best ?? 0, u)
            }
            IOObjectRelease(e)
        }
        return best
    }

    // MARK: Misc

    static func uptime() -> TimeInterval {
        var tv = timeval()
        guard sysctlValue("kern.boottime", &tv) else { return 0 }
        return Date().timeIntervalSince1970 - Double(tv.tv_sec)
    }

    static func loadAvg() -> (Double, Double, Double) {
        var l = [Double](repeating: 0, count: 3)
        getloadavg(&l, 3)
        return (l[0], l[1], l[2])
    }

    static func processCount() -> Int { Int(max(0, proc_listallpids(nil, 0))) }

    static let chipName: String = {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        guard size > 0 else { return "CPU" }
        var buf = [CChar](repeating: 0, count: size)
        sysctlbyname("machdep.cpu.brand_string", &buf, &size, nil, 0)
        return String(cString: buf)
    }()

    static func intValue(_ name: String) -> Int {
        var v: Int32 = 0
        return sysctlValue(name, &v) ? Int(v) : 0
    }
}

// MARK: - Processes

final class ProcSampler {
    private var prevCPU: [pid_t: UInt64] = [:]
    private var prevAt: TimeInterval?
    private let tb: mach_timebase_info_data_t = {
        var t = mach_timebase_info_data_t()
        mach_timebase_info(&t)
        return t
    }()
    private var nameBuf = [CChar](repeating: 0, count: 256)
    private var pathBuf = [CChar](repeating: 0, count: 4096) // PROC_PIDPATHINFO_MAXSIZE

    func reset() { prevCPU = [:]; prevAt = nil }

    /// Name to group a process under: its enclosing .app bundle (so helpers roll up), else its executable name.
    private func group(_ pid: pid_t) -> (name: String, app: String?)? {
        if proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count)) > 0 {
            let p = String(cString: pathBuf)
            if let r = p.range(of: ".app/") {
                let appPath = String(p[..<r.upperBound].dropLast())
                return ((String(p[..<r.lowerBound]) as NSString).lastPathComponent, appPath)
            }
            return ((p as NSString).lastPathComponent, nil) // full name, proc_name truncates at 32 chars
        }
        return proc_name(pid, &nameBuf, UInt32(nameBuf.count)) > 0 ? (String(cString: nameBuf), nil) : nil
    }

    /// One pass over all pids. `mem` is footprint bytes, `cpu` is percent of one core
    /// (nil until a previous snapshot exists, or when `cpu` is false).
    func scan(n: Int, cpu wantCPU: Bool) -> (mem: [ProcRow], cpu: [ProcRow]?) {
        let cnt = proc_listallpids(nil, 0)
        guard cnt > 0 else { return ([], nil) }
        var pids = [pid_t](repeating: 0, count: Int(cnt) + 32)
        let got = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        let now = ProcessInfo.processInfo.systemUptime
        var memBy: [String: UInt64] = [:], cpuBy: [String: UInt64] = [:], paths: [String: String] = [:]
        var cur: [pid_t: UInt64] = [:]
        for pid in pids.prefix(Int(max(0, got))) where pid > 0 {
            var ri = rusage_info_v4()
            let rc = withUnsafeMutablePointer(to: &ri) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            guard rc == 0, let g = group(pid) else { continue }
            memBy[g.name, default: 0] += ri.ri_phys_footprint
            if let a = g.app { paths[g.name] = a }
            if wantCPU {
                let t = ri.ri_user_time &+ ri.ri_system_time
                cur[pid] = t
                if prevAt != nil, let p = prevCPU[pid], t >= p { cpuBy[g.name, default: 0] += t - p }
            }
        }
        let mem = memBy.sorted { $0.value > $1.value }.prefix(n).map { ProcRow(name: $0.key, path: paths[$0.key], value: Double($0.value)) }
        var cpuRows: [ProcRow]?
        if wantCPU {
            if let at = prevAt, now - at > 0.05 {
                let wallNs = (now - at) * 1e9
                let scale = Double(tb.numer) / Double(tb.denom) / wallNs * 100
                cpuRows = cpuBy.filter { $0.value > 0 }.sorted { $0.value > $1.value }.prefix(n)
                    .map { ProcRow(name: $0.key, path: paths[$0.key], value: Double($0.value) * scale) }
            }
            prevCPU = cur; prevAt = now
        }
        return (mem, cpuRows)
    }
}

// MARK: - CPU

final class CPUSampler {
    struct Result { var total = 0.0, user = 0.0, sys = 0.0 }
    private var prev: [UInt32]?
    private(set) var last = Result()

    /// Cheap (one mach call). Call every tick so deltas stay valid.
    @discardableResult
    func sample() -> Result {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let cap = Int(count)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: cap) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return last }
        let t = info.cpu_ticks
        let cur = [t.0, t.1, t.2, t.3] // user, system, idle, nice
        defer { prev = cur }
        guard let p = prev else { return last }
        let d = (0..<4).map { Double(cur[$0] &- p[$0]) }
        let total = d.reduce(0, +)
        guard total > 0 else { return last }
        last = Result(total: (d[0] + d[1] + d[3]) / total * 100, user: (d[0] + d[3]) / total * 100, sys: d[1] / total * 100)
        return last
    }
}

/// Per-core load. On Apple Silicon the efficiency cores are the lower cpu indices, so output is ordered P first.
final class CoreSampler {
    let nCPU = Stats.intValue("hw.ncpu")
    let nP: Int, nE: Int
    private var prev: [[UInt32]]?
    private let order: [Int]

    init() {
        let p = Stats.intValue("hw.perflevel0.logicalcpu"), e = Stats.intValue("hw.perflevel1.logicalcpu")
        if p > 0, e > 0, p + e == nCPU {
            nP = p; nE = e
            order = Array(e..<nCPU) + Array(0..<e)
        } else {
            nP = nCPU; nE = 0
            order = Array(0..<nCPU)
        }
    }

    var hasSplit: Bool { nE > 0 }
    func label(_ i: Int) -> String { hasSplit ? (i < nP ? "P\(i + 1)" : "E\(i - nP + 1)") : "\(i + 1)" }

    func sample() -> [Double] {
        var n: natural_t = 0
        var arr: processor_info_array_t?
        var cnt: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &n, &arr, &cnt) == KERN_SUCCESS, let a = arr else {
            return [Double](repeating: 0, count: nCPU)
        }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: a), vm_size_t(cnt) * vm_size_t(MemoryLayout<integer_t>.size)) }
        let stride = Int(CPU_STATE_MAX)
        var cur: [[UInt32]] = []
        for i in 0..<Int(n) {
            let b = i * stride
            cur.append([UInt32(bitPattern: a[b + Int(CPU_STATE_USER)]), UInt32(bitPattern: a[b + Int(CPU_STATE_SYSTEM)]),
                        UInt32(bitPattern: a[b + Int(CPU_STATE_IDLE)]), UInt32(bitPattern: a[b + Int(CPU_STATE_NICE)])])
        }
        defer { prev = cur }
        var raw = [Double](repeating: 0, count: cur.count)
        if let p = prev, p.count == cur.count {
            for i in 0..<cur.count {
                let d = (0..<4).map { Double(cur[i][$0] &- p[i][$0]) }
                let t = d.reduce(0, +)
                if t > 0 { raw[i] = (d[0] + d[1] + d[3]) / t * 100 }
            }
        }
        return order.compactMap { $0 < raw.count ? raw[$0] : nil }
    }
}

// MARK: - Network

final class NetSampler {
    private var perIf: [String: (UInt32, UInt32)] = [:]
    private var totIn: UInt64 = 0, totOut: UInt64 = 0
    private var prev: (UInt64, UInt64, TimeInterval)?

    /// Returns (down, up) bytes/sec, or nil until a previous sample exists.
    func sample() -> (Double, Double)? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return nil }
        defer { freeifaddrs(head) }
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let a = p {
            defer { p = a.pointee.ifa_next }
            guard let addr = a.pointee.ifa_addr, Int32(addr.pointee.sa_family) == AF_LINK,
                  Int32(a.pointee.ifa_flags) & IFF_LOOPBACK == 0, let data = a.pointee.ifa_data else { continue }
            let d = data.assumingMemoryBound(to: if_data.self).pointee
            let name = String(cString: a.pointee.ifa_name)
            if let o = perIf[name] { // counters are 32-bit: wrap-safe deltas
                totIn += UInt64(d.ifi_ibytes &- o.0)
                totOut += UInt64(d.ifi_obytes &- o.1)
            }
            perIf[name] = (d.ifi_ibytes, d.ifi_obytes)
        }
        let now = ProcessInfo.processInfo.systemUptime
        defer { prev = (totIn, totOut, now) }
        guard let pv = prev, now - pv.2 >= 0.5 else { return nil } // too short a window reads as noise
        let dt = now - pv.2
        return (Double(totIn - pv.0) / dt, Double(totOut - pv.1) / dt)
    }

    func reset() { prev = nil }
}

// MARK: - Disk IO

final class DiskIOSampler {
    private var prev: (UInt64, UInt64, TimeInterval)?

    func reset() { prev = nil }

    /// (read, write) bytes/sec summed over all block storage drivers, nil until a previous sample exists.
    func sample() -> (Double, Double)? {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &it) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(it) }
        var r: UInt64 = 0, w: UInt64 = 0
        while case let e = IOIteratorNext(it), e != 0 {
            if let st = IORegistryEntryCreateCFProperty(e, "Statistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any] {
                r &+= (st["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
                w &+= (st["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
            }
            IOObjectRelease(e)
        }
        let now = ProcessInfo.processInfo.systemUptime
        defer { prev = (r, w, now) }
        guard let p = prev, now - p.2 >= 0.3 else { return nil }
        let dt = now - p.2
        return (r >= p.0 ? Double(r - p.0) / dt : 0, w >= p.1 ? Double(w - p.1) / dt : 0)
    }
}

// MARK: - History and hub

final class Hist {
    static let cap = 60
    private(set) var values: [Double] = []
    func push(_ v: Double) { values.append(v); if values.count > Hist.cap { values.removeFirst() } }
    func clear() { values.removeAll(keepingCapacity: true) }
}

/// All sampled state. Closed popover: `tick(nil)` does only the cheap memory + CPU totals.
/// Open popover: `tick(tab)` additionally samples just what that tab shows.
final class Hub {
    let cpuS = CPUSampler(), cores = CoreSampler(), net = NetSampler(), dio = DiskIOSampler(), procs = ProcSampler()
    let memH = Hist(), userH = Hist(), sysH = Hist(), gpuH = Hist(), downH = Hist(), upH = Hist(), readH = Hist(), writeH = Hist()
    var mem = MemStats(), cpu = CPUSampler.Result(), load = (0.0, 0.0, 0.0)
    var coreLoads: [Double] = []
    var memTop: [ProcRow] = [], cpuTop: [ProcRow]?
    var disk: DiskInfo?, volumes: [VolInfo] = []
    var diskIO: (Double, Double)?
    var gpu: Int?, battery: Stats.Battery?, netNow: (Double, Double)?
    var thermal = 0, uptime = 0.0, procCount = 0
    private var phase = 0
    private var volAt: TimeInterval = -100

    var diskPct: Double? { disk.map { Double($0.used) / Double(max(1, $0.total)) * 100 } }

    func prime() { cpuS.sample() }

    func tick(_ tab: Tab?) {
        cpu = cpuS.sample()
        mem = Stats.memory(full: tab == .memory)
        memH.push(mem.pct); userH.push(cpu.user); sysH.push(cpu.sys)
        if let t = tab { sample(t) }
    }

    /// Popover opened or tab switched: reset rate baselines and sample the tab right away.
    func prepare(_ tab: Tab) {
        phase = 0
        disk = Stats.diskInfo(maxAge: 30)
        switch tab {
        case .cpu: procs.reset(); cpuTop = nil
        case .disk: dio.reset(); readH.clear(); writeH.clear(); diskIO = nil; volAt = -100
        case .system: net.reset(); netNow = nil; gpuH.clear(); downH.clear(); upH.clear()
        case .memory: break
        }
        if tab == .memory { mem = Stats.memory(full: true) }
        sample(tab)
    }

    private func sample(_ tab: Tab) {
        let now = ProcessInfo.processInfo.systemUptime
        gpu = Stats.gpu() // one IOKit read, keeps the System tab label live on every tab
        switch tab {
        case .memory:
            if phase % 3 == 0 { memTop = procs.scan(n: 5, cpu: false).mem }
        case .cpu:
            load = Stats.loadAvg()
            coreLoads = cores.sample()
            if phase % 2 == 0 || cpuTop == nil { cpuTop = procs.scan(n: 5, cpu: true).cpu }
        case .disk:
            disk = Stats.diskInfo(maxAge: 10)
            if now - volAt > 10 { volumes = Stats.volumes(); volAt = now }
            diskIO = dio.sample()
            if let d = diskIO { readH.push(d.0); writeH.push(d.1) }
        case .system:
            gpuH.push(Double(gpu ?? 0))
            battery = Stats.battery()
            netNow = net.sample()
            if let n = netNow { downH.push(n.0); upH.push(n.1) }
            thermal = ProcessInfo.processInfo.thermalState.rawValue
            uptime = Stats.uptime()
            procCount = Stats.processCount()
        }
        phase += 1
    }
}

// MARK: - --dump

func runDump() {
    let hub = Hub(), net = NetSampler()
    hub.prime(); _ = net.sample()
    Thread.sleep(forTimeInterval: 1)
    let c = hub.cpuS.sample(), n = net.sample()
    let m = Stats.memory()
    print("RAM used: \(gb(m.used)) / \(gb(m.total)) GB (\(pct(m.pct)))")
    print("RAM app \(gb(m.app)), wired \(gb(m.wired)), compressed \(gb(m.compressed)), cached \(gb(m.cached)) GB, swap: \(gb(m.swapUsed)) GB, pressure level: \(m.pressure)")
    print("CPU: \(pct(c.total)) (user \(pct(c.user)), sys \(pct(c.sys)))")
    let l = Stats.loadAvg()
    print(String(format: "Load: %.2f %.2f %.2f", l.0, l.1, l.2))
    print("GPU: \(Stats.gpu().map { "\($0)%" } ?? "n/a")")
    if let d = Stats.disk() { print("Disk: \(gbDec(d.used)) / \(gbDec(d.total)) GB (\(pct(Double(d.used) / Double(d.total) * 100)))") }
    print("Net: down \(rate(n?.0 ?? 0)), up \(rate(n?.1 ?? 0))")
    if let b = Stats.battery() { print("Battery: \(b.pct)% charging=\(b.charging) ac=\(b.onAC) mins=\(b.minutes.map(String.init) ?? "n/a")") } else { print("Battery: none") }
    print("Thermal: \(ProcessInfo.processInfo.thermalState.rawValue)")
    print("Uptime: \(uptimeString(Stats.uptime()))")
    for p in ProcSampler().scan(n: 3, cpu: false).mem { print("Top: \(p.name) \(gb(UInt64(p.value))) GB") }
}
