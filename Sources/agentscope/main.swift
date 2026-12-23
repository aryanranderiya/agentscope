import Engine
import Foundation
import SamplerCore

let arguments = CommandLine.arguments
func option(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}

let source: SampleSource = arguments.contains("--in-process") ? .inProcess : .socket(SamplerSocket.path)
let monitor = Monitor(source: source)

if arguments.contains("--dump") {
    _ = try monitor.tick()
    Thread.sleep(forTimeInterval: 1)
    FileHandle.standardOutput.write(try JSONEncoder().encode(monitor.tick()))
    exit(0)
}

let port = UInt16(option("--port") ?? "7878")!
let interval = TimeInterval(option("--interval") ?? "1")!
let server = Server(monitor: monitor, uiRoot: option("--ui"), interval: interval)
try server.start(port: port)
print("agentscope on http://127.0.0.1:\(port)")
dispatchMain()
