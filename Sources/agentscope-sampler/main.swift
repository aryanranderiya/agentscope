import Darwin
import Foundation
import SamplerCore

// Read-only root helper: answers each connection from the allowed user with one fresh RawSample as JSON.

let arguments = CommandLine.arguments
func option(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}

let encoder = JSONEncoder()

if arguments.contains("--once") {
    FileHandle.standardOutput.write(try encoder.encode(Sampling.take()))
    exit(0)
}

guard let allowedUidText = option("--uid"), let allowedUid = uid_t(allowedUidText) else {
    FileHandle.standardError.write(Data("usage: agentscope-sampler --uid <client uid> [--socket path] | --once\n".utf8))
    exit(64)
}
let socketPath = option("--socket") ?? SamplerSocket.path

func fail(_ what: String) -> Never {
    FileHandle.standardError.write(Data("agentscope-sampler: \(what): \(String(cString: strerror(errno)))\n".utf8))
    exit(1)
}

unlink(socketPath)
let server = socket(AF_UNIX, SOCK_STREAM, 0)
guard server >= 0 else { fail("socket") }
var address = sockaddr_un()
address.sun_family = sa_family_t(AF_UNIX)
withUnsafeMutableBytes(of: &address.sun_path) { buffer in
    let bytes = Array(socketPath.utf8.prefix(buffer.count - 1))
    buffer.copyBytes(from: bytes + [0])
}
let bound = withUnsafePointer(to: &address) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
}
guard bound == 0 else { fail("bind \(socketPath)") }
guard chown(socketPath, allowedUid, gid_t(0)) == 0, chmod(socketPath, 0o600) == 0 else { fail("restrict \(socketPath)") }
guard listen(server, 8) == 0 else { fail("listen") }
signal(SIGPIPE, SIG_IGN)

/// Clients that queued up while the last sample was taken share it instead of each paying for another.
let shareForNs: UInt64 = 500_000_000
var latest: (payload: Data, readyAtNs: UInt64)?

func payload() throws -> Data {
    if let latest, clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) - latest.readyAtNs < shareForNs { return latest.payload }
    let payload = try encoder.encode(Sampling.take())
    latest = (payload, clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW))
    return payload
}

while true {
    let client = accept(server, nil, nil)
    guard client >= 0 else { continue }
    var peerUid: uid_t = 0
    var peerGid: gid_t = 0
    // A client that stops reading must not hold up the others.
    var timeout = timeval(tv_sec: 5, tv_usec: 0)
    setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    if getpeereid(client, &peerUid, &peerGid) == 0, peerUid == allowedUid || peerUid == 0,
       let payload = try? payload() {
        payload.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let written = write(client, buffer.baseAddress! + offset, buffer.count - offset)
                if written <= 0 { break }
                offset += written
            }
        }
    }
    close(client)
}
