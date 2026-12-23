import Darwin
import Foundation

struct UnixSocketError: Error {
    let path: String
    let code: Int32
}

enum UnixSocket {
    private static let timeoutSeconds = 30

    /// Connects, sends the request if there is one, and reads until the other side closes.
    static func exchange(path: String, request: Data = Data()) throws -> Data {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw UnixSocketError(path: path, code: errno) }
        defer { close(fd) }
        var timeout = timeval(tv_sec: timeoutSeconds, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: Array(path.utf8.prefix(buffer.count - 1)) + [0])
        }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { throw UnixSocketError(path: path, code: errno) }
        if !request.isEmpty {
            let sent = request.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
            guard sent == request.count else { throw UnixSocketError(path: path, code: errno) }
        }
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 1 << 16)
        while true {
            let count = Darwin.read(fd, &chunk, chunk.count)
            if count < 0 { throw UnixSocketError(path: path, code: errno) }
            if count == 0 { return data }
            data.append(chunk, count: count)
        }
    }
}
