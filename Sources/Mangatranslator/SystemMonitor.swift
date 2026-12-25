import Darwin
import Foundation
import IOKit
import MangaCore

/// Downloads a model with `/api/pull`, reporting progress as it streams.
enum ModelPuller {
    static func pull(_ model: String, from base: URL,
                     update: @escaping @MainActor (PullProgress) -> Void) async throws -> PullProgress {
        var request = URLRequest(url: base.appendingPathComponent("api/pull"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["model": model, "stream": true])
        // The limit applies between bytes, not to the whole download.
        request.timeoutInterval = 300

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            var body = ""
            for try await line in bytes.lines {
                body += line
                if body.count > 500 { break }
            }
            var progress = PullProgress()
            progress.apply(line: body)
            throw OllamaError.server(http.statusCode, progress.error ?? body)
        }

        var progress = PullProgress()
        var lastUpdate = Date.distantPast
        for try await line in bytes.lines {
            try Task.checkCancellation()
            progress.apply(line: line)
            if progress.error != nil { break }
            if Date().timeIntervalSince(lastUpdate) > 0.2 {
                lastUpdate = Date()
                let snapshot = progress
                await update(snapshot)
            }
        }
        if !progress.isFinished && progress.error == nil {
            throw OllamaError.server(0, "the download ended before it was complete")
        }
        let final = progress
        await update(final)
        return final
    }
}

/// Keeps the Mac from going to sleep, and the app from being slowed down in
/// the background, during long work. The display can still turn off.
@MainActor
final class KeepAwake {
    private var activity: NSObjectProtocol?

    func set(_ on: Bool, reason: String) {
        if on, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: reason)
        } else if !on, let current = activity {
            ProcessInfo.processInfo.endActivity(current)
            activity = nil
        }
    }
}

/// Memory, CPU and GPU readings for the gauges, sampled every couple of seconds.
@MainActor
final class SystemMonitor: ObservableObject {
    @Published private(set) var memoryUsed: UInt64 = 0
    let memoryTotal = ProcessInfo.processInfo.physicalMemory
    @Published private(set) var cpu: Double?
    @Published private(set) var gpu: Double?

    private var lastTicks: SystemStats.CPUTicks?

    var memoryFraction: Double {
        memoryTotal > 0 ? min(1, Double(memoryUsed) / Double(memoryTotal)) : 0
    }

    var memoryFree: UInt64 {
        memoryTotal > memoryUsed ? memoryTotal - memoryUsed : 0
    }

    func sample() {
        if let used = Self.readMemoryUsed() { memoryUsed = used }
        if let ticks = Self.readCPUTicks() {
            if let last = lastTicks { cpu = SystemStats.cpuUsage(from: last, to: ticks) ?? cpu }
            lastTicks = ticks
        }
        gpu = Self.readGPUUtilization()
    }

    /// Asked once: each call to mach_host_self() takes one more reference.
    private static let host = mach_host_self()

    private static func readMemoryUsed() -> UInt64? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        var pageSize: vm_size_t = 0
        host_page_size(host, &pageSize)
        return SystemStats.memoryUsed(internalPages: UInt64(stats.internal_page_count),
                                      purgeablePages: UInt64(stats.purgeable_count),
                                      wiredPages: UInt64(stats.wire_count),
                                      compressedPages: UInt64(stats.compressor_page_count),
                                      pageSize: UInt64(pageSize))
    }

    private static func readCPUTicks() -> SystemStats.CPUTicks? {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount)
                == KERN_SUCCESS, let info else { return nil }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }
        var user: UInt64 = 0, system: UInt64 = 0, idle: UInt64 = 0, nice: UInt64 = 0
        for cpu in 0..<Int(cpuCount) {
            let base = Int(CPU_STATE_MAX) * cpu
            user += UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            system += UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            idle += UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            nice += UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
        }
        return SystemStats.CPUTicks(user: user, system: system, idle: idle, nice: nice)
    }

    /// "Device Utilization %" of the GPU, as published by its IOKit driver.
    private static func readGPUUtilization() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator)
                == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var best: Double?
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            var properties: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(entry, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dictionary = properties?.takeRetainedValue() as? [String: Any],
               let statistics = dictionary["PerformanceStatistics"] as? [String: Any],
               let value = (statistics["Device Utilization %"] as? NSNumber)?.doubleValue {
                best = max(best ?? 0, value / 100)
            }
            IOObjectRelease(entry)
            entry = IOIteratorNext(iterator)
        }
        return best.map { min(1, max(0, $0)) }
    }
}
