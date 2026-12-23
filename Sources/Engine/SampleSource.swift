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
        let data: Data
        do {
            data = try UnixSocket.exchange(path: path)
        } catch let error as UnixSocketError {
            throw SampleSourceError.connect(path, error.code)
        }
        do { return try decoder.decode(RawSample.self, from: data) } catch { throw SampleSourceError.decode(error) }
    }
}
