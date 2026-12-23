import Engine
import Foundation
import SamplerCore

// Prints one snapshot as JSON: what the app would show now.

let source: SampleSource = CommandLine.arguments.contains("--in-process") ? .inProcess : .socket(SamplerSocket.path)
let monitor = Monitor(source: source)
_ = try monitor.tick()
Thread.sleep(forTimeInterval: 2)
FileHandle.standardOutput.write(try JSONEncoder().encode(monitor.tick()))
