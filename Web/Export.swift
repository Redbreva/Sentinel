import AppKit

// Saves the title, as the game draws it when it starts: Export <folder>
let out = URL(fileURLWithPath: CommandLine.arguments[1])
try NSBitmapImageRep(cgImage: logo!).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("logo.png"))
