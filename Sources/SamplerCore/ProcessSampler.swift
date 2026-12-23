import Darwin
import Foundation

/// Reads every process's counters. Run as root to see processes owned by other users.
public enum ProcessSampler {
    private static let timebase: (numer: UInt64, denom: UInt64) = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return (UInt64(info.numer), UInt64(info.denom))
    }()

    public static func sampleAll() -> [RawProcess] {
        allPids().compactMap(sample)
    }

    static func allPids() -> [Int32] {
        let capacity = Int(proc_listallpids(nil, 0)) + 64
        var pids = [Int32](repeating: 0, count: capacity)
        let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        return Array(pids.prefix(Int(max(count, 0))))
    }

    /// Nil only when the process exited between listing and reading it.
    static func sample(pid: Int32) -> RawProcess? {
        var bsd = proc_bsdinfo()
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 else { return nil }
        var usage = rusage_info_v6()
        let usageOK = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
        } == 0
        var task = proc_taskinfo()
        let taskOK = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, Int32(MemoryLayout<proc_taskinfo>.size)) > 0
        let (args, env) = argumentsAndEnvironment(pid: pid)
        return RawProcess(
            pid: pid,
            ppid: Int32(bsd.pbi_ppid),
            uid: bsd.pbi_uid,
            name: processName(pid: pid, bsd: bsd),
            path: executablePath(pid: pid),
            args: args,
            env: env,
            cwd: workingDirectory(pid: pid),
            startedAtSec: Double(bsd.pbi_start_tvsec) + Double(bsd.pbi_start_tvusec) / 1_000_000,
            cpuTimeNs: usageOK ? machToNs(usage.ri_user_time + usage.ri_system_time) : 0,
            footprintBytes: usageOK ? usage.ri_phys_footprint : 0,
            residentBytes: usageOK ? usage.ri_resident_size : 0,
            threads: taskOK ? task.pti_threadnum : 0,
            diskReadBytes: usageOK ? usage.ri_diskio_bytesread : 0,
            diskWrittenBytes: usageOK ? usage.ri_diskio_byteswritten : 0,
            energyNj: usageOK ? usage.ri_energy_nj : 0,
            idleWakeups: usageOK ? usage.ri_pkg_idle_wkups : 0
        )
    }

    private static func machToNs(_ ticks: UInt64) -> UInt64 {
        ticks * timebase.numer / timebase.denom
    }

    private static func processName(pid: Int32, bsd: proc_bsdinfo) -> String {
        var buffer = [CChar](repeating: 0, count: 256)
        if proc_name(pid, &buffer, UInt32(buffer.count)) > 0 { return String(cString: buffer) }
        return withUnsafeBytes(of: bsd.pbi_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    private static func executablePath(pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    private static func workingDirectory(pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, Int32(MemoryLayout<proc_vnodepathinfo>.size)) > 0 else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return path.isEmpty ? nil : path
    }

    private static let maxArgBytes = 4096

    /// Arguments (capped) and the attribution subset of the environment, from KERN_PROCARGS2.
    private static func argumentsAndEnvironment(pid: Int32) -> ([String], [String: String]) {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return ([], [:]) }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return ([], [:]) }
        let argc = buffer.withUnsafeBytes { $0.load(as: Int32.self) }
        var index = MemoryLayout<Int32>.size
        while index < size, buffer[index] != 0 { index += 1 }
        while index < size, buffer[index] == 0 { index += 1 }
        var strings: [String] = []
        var start = index
        while index < size {
            if buffer[index] == 0 {
                if index > start { strings.append(String(decoding: buffer[start..<index], as: UTF8.self)) } else { break }
                start = index + 1
            }
            index += 1
        }
        let argCount = min(Int(max(argc, 0)), strings.count)
        var args: [String] = []
        var budget = maxArgBytes
        for arg in strings.prefix(argCount) where budget > 0 {
            let clipped = String(arg.prefix(budget))
            budget -= clipped.utf8.count
            args.append(clipped)
        }
        var env: [String: String] = [:]
        for entry in strings.dropFirst(argCount) {
            guard let equals = entry.firstIndex(of: "=") else { continue }
            let key = String(entry[..<equals])
            if AttributionEnv.keys.contains(key) { env[key] = String(entry[entry.index(after: equals)...]) }
        }
        return (args, env)
    }
}
