// sentinel-trace gen | sim | SCRIPT FRAMES WORKDIR  (DUMP_DRAW=frame prints that frame's drawing)
import Foundation
import SentinelCore

let args = CommandLine.arguments
var lines: [String]
switch args[1] {
case "gen": lines = Trace.gen()
case "sim": lines = Trace.sim()
default:
    let script = try! String(contentsOfFile: args[1], encoding: .utf8)
    let dump = ProcessInfo.processInfo.environment["DUMP_DRAW"].flatMap { Int($0) }
    lines = Trace.run(script: script, frames: Int(args[2])!, work: URL(fileURLWithPath: args[3]), dumpDraw: dump)
}
FileHandle.standardOutput.write((lines.joined(separator: "\n") + "\n").data(using: .utf8)!)
