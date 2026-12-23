import AppKit
import Darwin
import Foundation
import Network

/// Local HTTP server: the latest snapshot, a live stream of them, icons, signals, and the built UI.
public final class Server {
    private let monitor: Monitor
    private let icons = IconStore()
    private let uiRoot: String?
    private let interval: TimeInterval
    private let queue = DispatchQueue(label: "agentscope.server")
    private var listener: NWListener?
    private var latest: Snapshot?
    private var streams: [ObjectIdentifier: Stream] = [:]
    private let encoder = JSONEncoder()

    public init(monitor: Monitor, uiRoot: String?, interval: TimeInterval) {
        self.monitor = monitor
        self.uiRoot = uiRoot
        self.interval = interval
    }

    public func start(port: UInt16) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        listener.start(queue: queue)
        self.listener = listener
        startSampling()
    }

    private func startSampling() {
        let thread = Thread { [weak self] in
            while let self {
                let started = Date()
                do {
                    let snapshot = try self.monitor.tick()
                    self.queue.async { self.publish(snapshot) }
                } catch {
                    FileHandle.standardError.write(Data("sample failed: \(error)\n".utf8))
                }
                Thread.sleep(forTimeInterval: max(0.05, self.interval - Date().timeIntervalSince(started)))
            }
        }
        thread.qualityOfService = .utility
        thread.start()
    }

    /// A window that is reading the live updates.
    private final class Stream {
        let connection: NWConnection
        var isSending = false
        /// A newer snapshot arrived while the last one was still being sent.
        var isBehind = false

        init(_ connection: NWConnection) {
            self.connection = connection
        }
    }

    private func publish(_ snapshot: Snapshot) {
        latest = snapshot
        send(to: Array(streams.values))
    }

    /// At most one update is in flight per window: a window that stops reading skips updates instead of queueing them in memory.
    private func send(to targets: [Stream]) {
        for stream in targets where stream.isSending { stream.isBehind = true }
        let ready = targets.filter { !$0.isSending }
        guard !ready.isEmpty, let json = latestJSON() else { return }
        var frame = Data("data: ".utf8)
        frame.append(json)
        frame.append(Data("\n\n".utf8))
        for stream in ready {
            stream.isSending = true
            stream.isBehind = false
            stream.connection.send(content: frame, completion: .contentProcessed { [weak self] error in
                guard let self else { return }
                stream.isSending = false
                if error != nil { self.drop(stream.connection) } else if stream.isBehind { self.send(to: [stream]) }
            })
        }
    }

    private func latestJSON() -> Data? {
        guard let latest else { return nil }
        do {
            return try encoder.encode(latest)
        } catch {
            FileHandle.standardError.write(Data("snapshot could not be encoded: \(error)\n".utf8))
            return nil
        }
    }

    /// A closed window sends nothing more; without a pending read its connection would linger until the next failed send.
    private func watchForClose(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] _, _, done, error in
            if done || error != nil { self?.drop(connection) } else { self?.watchForClose(connection) }
        }
    }

    private func drop(_ connection: NWConnection) {
        streams[ObjectIdentifier(connection)] = nil
        connection.cancel()
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveRequest(connection, buffer: Data())
    }

    private func receiveRequest(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
                self.handle(head: head, connection: connection)
            } else if done || error != nil || buffer.count > 65536 {
                connection.cancel()
            } else {
                self.receiveRequest(connection, buffer: buffer)
            }
        }
    }

    private func handle(head: String, connection: NWConnection) {
        let lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.first ?? ""
        let host = lines.dropFirst().first { $0.lowercased().hasPrefix("host:") }?.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard let host, isLocalHost(host) else {
            return respond(connection, status: 403, body: Data("forbidden host".utf8))
        }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return respond(connection, status: 400, body: Data("bad request".utf8)) }
        let method = String(parts[0])
        let components = URLComponents(string: String(parts[1])) ?? URLComponents()
        let query = Dictionary((components.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { _, last in last })
        switch (method, components.path) {
        case ("GET", "/api/snapshot"):
            respond(connection, status: 200, type: "application/json", body: latestJSON() ?? Data("{}".utf8))
        case ("GET", "/api/stream"):
            let header = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-cache\r\nConnection: keep-alive\r\n\r\n"
            connection.send(content: Data(header.utf8), completion: .contentProcessed { _ in })
            let stream = Stream(connection)
            streams[ObjectIdentifier(connection)] = stream
            watchForClose(connection)
            send(to: [stream])
        case ("GET", "/api/icon"):
            guard let key = query["key"], let png = icons.png(key: key, dark: query["theme"] != "light") else {
                return respond(connection, status: 404, body: Data("no icon".utf8))
            }
            respond(connection, status: 200, type: "image/png", body: png, cache: true)
        case ("GET", "/api/capture"):
            capture(app: query["app"] ?? "", connection: connection)
        case ("POST", "/api/reveal"):
            reveal(path: query["path"] ?? "", connection: connection)
        case ("POST", "/api/signal"):
            signal(query: query, connection: connection)
        case ("POST", "/api/stop-container"):
            stopContainer(id: query["id"] ?? "", connection: connection)
        case ("POST", "/api/open-chat"):
            openChat(owner: query["owner"] ?? "", connection: connection)
        case ("GET", _):
            serveStatic(path: components.path, connection: connection)
        default:
            respond(connection, status: 405, body: Data("method not allowed".utf8))
        }
    }

    /// Only requests addressed to this machine by name or loopback address; blocks DNS-rebinding pages.
    private func isLocalHost(_ host: String) -> Bool {
        let name = host.split(separator: ":").first.map(String.init) ?? host
        return name == "127.0.0.1" || name == "localhost"
    }

    private func capture(app: String, connection: NWConnection) {
        Task {
            do {
                let png = try await WindowCapture.png(app: app)
                queue.async { self.respond(connection, status: 200, type: "image/png", body: png) }
            } catch {
                queue.async { self.respond(connection, status: 409, body: Data("\(error)".utf8)) }
            }
        }
    }

    /// Show a folder in Finder; only existing directories, so a page cannot open arbitrary files.
    private func reveal(path: String, connection: NWConnection) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return respond(connection, status: 404, body: Data("no such folder".utf8))
        }
        DispatchQueue.main.async { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path) }
        respond(connection, status: 200, type: "application/json", body: Data("{\"ok\":true}".utf8))
    }

    private func stopContainer(id: String, connection: NWConnection) {
        guard latest?.processes.contains(where: { $0.containerId == id }) == true else {
            return respond(connection, status: 404, body: Data("no such container".utf8))
        }
        // Stopping waits for the container to shut down, so it must not hold up the server's queue.
        DispatchQueue.global().async {
            do {
                try ContainerStore.stop(id: id)
                self.queue.async { self.respond(connection, status: 200, type: "application/json", body: Data("{\"ok\":true}".utf8)) }
            } catch {
                self.queue.async { self.respond(connection, status: 409, body: Data("\(error)".utf8)) }
            }
        }
    }

    /// Opens an owner's chat in Conductor; the link comes from the snapshot, so a page cannot open arbitrary URLs.
    private func openChat(owner: String, connection: NWConnection) {
        guard let link = latest?.groups.first(where: { $0.id == owner })?.chat?.link.flatMap(URL.init(string:)) else {
            return respond(connection, status: 404, body: Data("no chat for this owner".utf8))
        }
        DispatchQueue.main.async { NSWorkspace.shared.open(link) }
        respond(connection, status: 200, type: "application/json", body: Data("{\"ok\":true}".utf8))
    }

    private func signal(query: [String: String], connection: NWConnection) {
        guard let pid = query["pid"].flatMap(Int32.init), pid > 1 else {
            return respond(connection, status: 400, body: Data("pid required".utf8))
        }
        let number: Int32 = query["signal"] == "KILL" ? SIGKILL : SIGTERM
        if kill(pid, number) == 0 {
            respond(connection, status: 200, type: "application/json", body: Data("{\"ok\":true}".utf8))
        } else {
            let reason = String(cString: strerror(errno))
            respond(connection, status: 409, type: "application/json", body: Data("{\"ok\":false,\"error\":\"\(reason)\"}".utf8))
        }
    }

    private static let contentTypes = [
        "html": "text/html; charset=utf-8", "js": "text/javascript", "css": "text/css", "svg": "image/svg+xml",
        "png": "image/png", "woff2": "font/woff2", "json": "application/json",
    ]

    private func serveStatic(path: String, connection: NWConnection) {
        guard let uiRoot else { return respond(connection, status: 404, body: Data("UI not built".utf8)) }
        let relative = path == "/" ? "index.html" : String(path.drop(while: { $0 == "/" }))
        let full = ((uiRoot as NSString).appendingPathComponent(relative) as NSString).standardizingPath
        guard full.hasPrefix(uiRoot), let data = FileManager.default.contents(atPath: full) else {
            return respond(connection, status: 404, body: Data("not found".utf8))
        }
        let type = Self.contentTypes[(full as NSString).pathExtension] ?? "application/octet-stream"
        respond(connection, status: 200, type: type, body: data, cache: relative.hasPrefix("assets/"))
    }

    private func respond(_ connection: NWConnection, status: Int, type: String = "text/plain", body: Data, cache: Bool = false) {
        var head = "HTTP/1.1 \(status) \(status == 200 ? "OK" : "Error")\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\n"
        head += "Connection: close\r\n"
        head += cache ? "Cache-Control: max-age=86400\r\n\r\n" : "Cache-Control: no-store\r\n\r\n"
        var payload = Data(head.utf8)
        payload.append(body)
        connection.send(content: payload, completion: .contentProcessed { _ in connection.cancel() })
    }
}
