import AppKit

let width = 720
let height = 416
let compact = CommandLine.arguments.dropFirst(3).first == "compact"
let canvas = NSImage(size: NSSize(width: width, height: height), flipped: true) { rect in
  func ink(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
  }
  func text(_ value: String, x: CGFloat, y: CGFloat, size: CGFloat, weight: NSFont.Weight, color: NSColor) {
    (value as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
      .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color,
    ])
  }

  ink(0.98, 0.985, 0.996).setFill()
  rect.fill()
  let blue = ink(0.08, 0.33, 0.78)
  let title = ink(0.06, 0.09, 0.15)
  let caption = ink(0.32, 0.36, 0.44)
  text("OpenSkydive", x: 53, y: 58, size: 44, weight: .bold, color: title)
  text(compact ? "Talk to your Mac" : "Offline voice for your Mac",
    x: 55, y: 111, size: 21, weight: .semibold, color: blue)
  text("Open the installer to get started.", x: 55, y: 162, size: 16, weight: .regular, color: caption)
  text("Apple silicon · macOS 26 or later", x: 55, y: 364, size: 13, weight: .medium, color: caption)

  ink(0.91, 0.94, 1).setFill()
  NSBezierPath(roundedRect: NSRect(x: 426, y: 40, width: 246, height: 332), xRadius: 30, yRadius: 30).fill()
  if let art = NSImage(contentsOfFile: CommandLine.arguments[1]) {
    let scale = min(208 / art.size.width, 272 / art.size.height)
    let size = NSSize(width: art.size.width * scale, height: art.size.height * scale)
    art.draw(in: NSRect(x: 549 - size.width / 2, y: 206 - size.height / 2, width: size.width, height: size.height),
      from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
  }
  return true
}
guard let image = canvas.tiffRepresentation,
  let png = NSBitmapImageRep(data: image)?.representation(using: .png, properties: [:])
else { exit(1) }
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
