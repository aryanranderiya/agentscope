import Darwin
import Foundation
import SamplerCore

public enum SampleSourceError: Error, CustomStringConvertible {
    case connect(String, Int32)
    case decode(Error)

    public var description: String {
        switch self {
        case let .connect(path, code):
            "cannot reach the root sampler at \(path) (\(String(cString: strerror(code)))); install it with scripts/install-sampler.sh"
        case let .decode(error): "sampler sent an unreadable sample: \(error)"
        }
    }
}

/// Where raw samples come from: the root helper's socket, or this process (sees only your own processes).
public enum SampleSource: Sendable {
    case socket(String)
    case inProcess

    func take() throws -> RawSample {
        switch self {
        case .inProcess: return Sampling.take()
        case let .socket(path): return try Self.fetch(path: path)
        }
    }

    private static let decoder = JSONDecoder()

    private static func fetch(path: String) throws -> RawSample {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw SampleSourceError.connect(path, errno) }
        defer { close(fd) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: Array(path.utf8.prefix(buffer.count - 1)) + [0])
        }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { throw SampleSourceError.connect(path, errno) }
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 1 << 16)
        while true {
            let count = Darwin.read(fd, &chunk, chunk.count)
            if count <= 0 { break }
            data.append(chunk, count: count)
        }
        do { return try decoder.decode(RawSample.self, from: data) } catch { throw SampleSourceError.decode(error) }
    }
}
