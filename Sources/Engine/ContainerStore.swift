import Foundation

struct Container {
    var id: String
    var name: String
    var image: String
    /// Where its compose project lives, which ties it to the worktree that started it.
    var folder: String?
    var createdAt: Double
    var cpuPct: Double
    var memoryBytes: UInt64
    var threads: Int32
    var isInUse: Bool

    /// Containers sit in the process list beside real pids, so theirs are negative and stable for the container's life.
    var listId: Int32 { -2 - (Int32(id.prefix(7), radix: 16) ?? 0) }
}

/// What runs inside OrbStack's virtual machine, which macOS sees as one large process. Read on its own thread, so a slow engine never delays a tick.
public final class ContainerStore: @unchecked Sendable {
    private static let socketPath = NSHomeDirectory() + "/.orbstack/run/docker.sock"
    private static let interval: TimeInterval = 5
    private static let firstInterval: TimeInterval = 1
    private let lock = NSLock()
    private var latest: [Container] = []
    /// A container is unused only after this long without sending anything; one just seen gets the benefit of the doubt.
    private static let unusedAfter: TimeInterval = 10 * 60
    private var traffic: [String: (sentBytes: UInt64, changedAt: Date)] = [:]
    private var cpuBefore: [String: (nanoseconds: UInt64, at: Date)] = [:]

    init() {
        let thread = Thread { [weak self] in
            var pause = Self.firstInterval
            while true {
                guard let self else { return }
                let containers = self.read()
                self.lock.withLock { self.latest = containers }
                Thread.sleep(forTimeInterval: pause)
                pause = Self.interval
            }
        }
        thread.qualityOfService = .utility
        thread.start()
    }

    var containers: [Container] { lock.withLock { latest } }

    public static func stop(id: String) throws {
        _ = try call("POST", "/containers/\(id)/stop")
    }

    private struct Listing: Decodable {
        let Id: String
        let Names: [String]
        let Image: String
        let Created: Double
        let Labels: [String: String]
    }

    private struct Stats: Decodable {
        struct CPU: Decodable {
            struct Usage: Decodable { let total_usage: UInt64 }
            let cpu_usage: Usage
        }
        struct Memory: Decodable {
            struct Detail: Decodable { let inactive_file: UInt64? }
            let usage: UInt64?
            let stats: Detail?
        }
        struct Network: Decodable { let tx_bytes: UInt64 }
        struct Pids: Decodable { let current: Int32? }
        let cpu_stats: CPU
        let memory_stats: Memory
        let pids_stats: Pids
        let networks: [String: Network]?
    }

    private func read() -> [Container] {
        do {
            let listings = try JSONDecoder().decode([Listing].self, from: Self.call("GET", "/containers/json"))
            var trafficNow: [String: (sentBytes: UInt64, changedAt: Date)] = [:]
            var cpuNow: [String: (nanoseconds: UInt64, at: Date)] = [:]
            let containers = listings.compactMap { listing -> Container? in
                guard let stats = Self.stats(of: listing.Id) else { return nil }
                let used = stats.cpu_stats.cpu_usage.total_usage
                let now = Date()
                cpuNow[listing.Id] = (used, now)
                let sent = (stats.networks ?? [:]).values.reduce(UInt64(0)) { $0 + $1.tx_bytes }
                let lastSent = traffic[listing.Id].flatMap { $0.sentBytes == sent ? $0.changedAt : nil } ?? now
                trafficNow[listing.Id] = (sent, lastSent)
                var cpuPct = 0.0
                if let before = cpuBefore[listing.Id], used >= before.nanoseconds {
                    cpuPct = Double(used - before.nanoseconds) / 1e9 / now.timeIntervalSince(before.at) * 100
                }
                let memory = stats.memory_stats.usage ?? 0
                return Container(
                    id: listing.Id, name: String(listing.Names.first?.drop { $0 == "/" } ?? listing.Id.prefix(12)), image: listing.Image,
                    folder: listing.Labels["com.docker.compose.project.working_dir"], createdAt: listing.Created, cpuPct: cpuPct,
                    memoryBytes: memory - min(memory, stats.memory_stats.stats?.inactive_file ?? 0),
                    threads: stats.pids_stats.current ?? 0, isInUse: now.timeIntervalSince(lastSent) < Self.unusedAfter
                )
            }
            cpuBefore = cpuNow
            traffic = trafficNow
            return containers
        } catch let error as UnixSocketError where error.code == ENOENT || error.code == ECONNREFUSED {
            return [] // OrbStack is not running.
        } catch {
            FileHandle.standardError.write(Data("containers could not be read: \(error)\n".utf8))
            return []
        }
    }

    /// Nil when the container stopped since it was listed, or its stats could not be read, which is logged.
    private static func stats(of id: String) -> Stats? {
        do {
            return try JSONDecoder().decode(Stats.self, from: call("GET", "/containers/\(id)/stats?stream=false&one-shot=true"))
        } catch let error as EngineError where error.status.contains(" 404 ") || error.status.contains(" 409 ") {
            return nil
        } catch {
            FileHandle.standardError.write(Data("container \(id.prefix(12)) could not be read: \(error)\n".utf8))
            return nil
        }
    }

    private struct EngineError: Error {
        let request: String
        let status: String
    }

    /// OrbStack's proxy answers chunked whatever the request's version, so ask it to close and join the chunks here.
    private static func call(_ method: String, _ path: String) throws -> Data {
        let request = "\(method) \(path) HTTP/1.1\r\nHost: docker\r\nConnection: close\r\n\r\n"
        let reply = try UnixSocket.exchange(path: socketPath, request: Data(request.utf8))
        guard let end = reply.range(of: Data("\r\n\r\n".utf8)) else { throw EngineError(request: "\(method) \(path)", status: "no reply") }
        let head = String(decoding: reply[..<end.lowerBound], as: UTF8.self)
        let status = head.components(separatedBy: "\r\n")[0]
        guard status.split(separator: " ").dropFirst().first?.first == "2" else {
            throw EngineError(request: "\(method) \(path)", status: status)
        }
        let body = Data(reply[end.upperBound...])
        return head.lowercased().contains("transfer-encoding: chunked") ? joinChunks(body) : body
    }

    private static func joinChunks(_ body: Data) -> Data {
        var joined = Data()
        var rest = body[...]
        while let line = rest.range(of: Data("\r\n".utf8)),
              let size = Int(String(decoding: rest[..<line.lowerBound], as: UTF8.self), radix: 16), size > 0, line.upperBound + size <= rest.endIndex {
            joined.append(rest[line.upperBound..<line.upperBound + size])
            rest = rest[(line.upperBound + size)...].dropFirst(2)
        }
        return joined
    }
}
