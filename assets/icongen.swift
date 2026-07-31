// Generates the ntty app icon (1024x1024 PNG) with CoreGraphics.
// Usage: swift assets/icongen.swift assets/icon_1024.png
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"

let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()

guard let ctx = NSGraphicsContext.current?.cgContext else { fatalError("no context") }

// Transparent background; macOS squircle tile drawn with margins
// following Apple's icon grid (tile ~= 82% of canvas).
let tileRect = CGRect(
    x: size * 0.09, y: size * 0.09,
    width: size * 0.82, height: size * 0.82
)
let tile = CGPath(
    roundedRect: tileRect,
    cornerWidth: tileRect.width * 0.225,
    cornerHeight: tileRect.height * 0.225,
    transform: nil
)

// Tokyo Night storm background
ctx.addPath(tile)
ctx.setFillColor(CGColor(red: 0x1a / 255, green: 0x1b / 255, blue: 0x26 / 255, alpha: 1))
ctx.fillPath()

// Subtle top-edge highlight for depth
ctx.saveGState()
ctx.addPath(tile)
ctx.clip()
let highlight = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(),
    colors: [
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.08),
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.0),
    ] as CFArray,
    locations: [0, 1]
)!
ctx.drawLinearGradient(
    highlight,
    start: CGPoint(x: size / 2, y: tileRect.maxY),
    end: CGPoint(x: size / 2, y: tileRect.maxY - tileRect.height * 0.35),
    options: []
)
ctx.restoreGState()

// "n" glyph + block cursor, prompt style
let fontSize = size * 0.34
let font = NSFont(name: "JetBrainsMonoNFM-Regular", size: fontSize)
    ?? NSFont(name: "JetBrainsMono Nerd Font Mono", size: fontSize)
    ?? NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)

let fg = NSColor(srgbRed: 0xc0 / 255, green: 0xca / 255, blue: 0xf5 / 255, alpha: 1)
let cyan = NSColor(srgbRed: 0x7d / 255, green: 0xcf / 255, blue: 0xff / 255, alpha: 1)

let n = NSAttributedString(string: "n", attributes: [.font: font, .foregroundColor: fg])
let nSize = n.size()

// Cursor block: one advance wide, sized like a terminal cell
let advance = font.advancement(forGlyph: font.glyph(withName: "n")).width
let gap = advance * 0.18
let totalWidth = nSize.width + gap + advance
let baselineY = size / 2 - nSize.height / 2
let startX = size / 2 - totalWidth / 2

n.draw(at: NSPoint(x: startX, y: baselineY))

let cursorRect = NSRect(
    x: startX + nSize.width + gap,
    y: baselineY + (nSize.height - font.capHeight) / 2 - fontSize * 0.08,
    width: advance,
    height: font.capHeight + fontSize * 0.16
)
cyan.setFill()
NSBezierPath(roundedRect: cursorRect, xRadius: size * 0.008, yRadius: size * 0.008).fill()

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    fatalError("png encode failed")
}
try! png.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
