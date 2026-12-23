import Darwin
import Foundation

/// Reads the host counters Activity Monitor's footers are built from.
public enum SystemSampler {
    public static func sample() -> RawSystem {
        let cpu = cpuTicks()
        let vm = vmStatistics()
        let swap = swapUsage()
        var load = [Double](repeating: 0, count: 3)
        getloadavg(&load, 3)
        return RawSystem(
            cpuTicksUser: cpu.user, cpuTicksSystem: cpu.system, cpuTicksIdle: cpu.idle, cpuTicksNice: cpu.nice,
            logicalCores: Int(sysctlInt64("hw.logicalcpu")),
            pageSize: UInt64(sysctlInt64("hw.pagesize")),
            physicalMemoryBytes: UInt64(sysctlInt64("hw.memsize")),
            managedPages: UInt64(sysctlInt64("vm.pages")),
            internalPages: UInt64(vm.internal_page_count),
            purgeablePages: UInt64(vm.purgeable_count),
            externalPages: UInt64(vm.external_page_count),
            wiredPages: UInt64(vm.wire_count),
            kernelWiredPages: UInt64(sysctlInt64("vm.page_wired_count")),
            compressorPages: UInt64(vm.compressor_page_count),
            freePages: UInt64(vm.free_count),
            speculativePages: UInt64(vm.speculative_count),
            swapUsedBytes: swap.xsu_used,
            swapTotalBytes: swap.xsu_total,
            memoryStatusLevel: Int32(sysctlInt64("kern.memorystatus_level")),
            pressureLevel: Int32(sysctlInt64("kern.memorystatus_vm_pressure_level")),
            loadAverage: load
        )
    }

    /// Pages ever compressed and uncompressed. Any process may read these, so the app does it without the root helper.
    public static func compressorTraffic() -> (compressed: UInt64, uncompressed: UInt64, pageSize: UInt64) {
        let vm = vmStatistics()
        return (vm.compressions, vm.decompressions, UInt64(sysctlInt64("hw.pagesize")))
    }

    private static func cpuTicks() -> (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        precondition(result == KERN_SUCCESS, "host_statistics(HOST_CPU_LOAD_INFO) failed: \(result)")
        let ticks = info.cpu_ticks
        return (UInt64(ticks.0), UInt64(ticks.1), UInt64(ticks.2), UInt64(ticks.3))
    }

    private static func vmStatistics() -> vm_statistics64 {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        precondition(result == KERN_SUCCESS, "host_statistics64(HOST_VM_INFO64) failed: \(result)")
        return stats
    }

    private static func swapUsage() -> xsw_usage {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        precondition(sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0, "sysctl vm.swapusage failed")
        return usage
    }

    private static func sysctlInt64(_ name: String) -> Int64 {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        precondition(sysctlbyname(name, &value, &size, nil, 0) == 0, "sysctl \(name) failed")
        return size == MemoryLayout<Int32>.size ? Int64(Int32(truncatingIfNeeded: value)) : value
    }
}
