import AppKit

// 既存メーカーの素材を使わず、ローカルアプリの識別用アイコンを描く。
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for (name, pixels) in [("16x16",16),("16x16@2x",32),("32x32",32),("32x32@2x",64),("128x128",128),("128x128@2x",256),("256x256",256),("256x256@2x",512),("512x512",512),("512x512@2x",1024)] {
    let image = NSImage(size: NSSize(width: pixels, height: pixels))
    image.lockFocus()
    let scale = CGFloat(pixels) / 1024
    let transform = NSAffineTransform()
    transform.scale(by: scale)
    transform.concat()
    NSColor(calibratedRed: 0.045, green: 0.09, blue: 0.17, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 32, y: 32, width: 960, height: 960), xRadius: 210, yRadius: 210).fill()
    NSColor(calibratedRed: 0.9, green: 0.96, blue: 0.97, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 280, y: 190, width: 470, height: 650), xRadius: 210, yRadius: 210).fill()
    NSColor(calibratedRed: 0.08, green: 0.66, blue: 0.65, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: 185, y: 340, width: 300, height: 300)).fill()
    NSColor(calibratedRed: 0.045, green: 0.09, blue: 0.17, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 490, y: 650, width: 48, height: 105), xRadius: 20, yRadius: 20).fill()
    image.unlockFocus()
    let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
    try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("icon_\(name).png"))
}
