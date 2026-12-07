// Draws the app icon in the style of the SoundSticks / Ambilight apps: the SF Symbol "display"
// (monochrome rendering, white) on a black macOS squircle.
// Usage: swift scripts/make-icon.swift out.png
import AppKit

let out = CommandLine.arguments[1]
let size = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: size, height: size)
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = ctx
let cg = ctx.cgContext

// macOS icon grid: 824 pt body with 100 pt margin, soft drop shadow.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let squircle = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -12), blur: 24, color: CGColor(gray: 0, alpha: 0.35))
cg.setFillColor(CGColor(gray: 0, alpha: 1))
cg.addPath(squircle)
cg.fillPath()
cg.restoreGState()

// Monochrome rendering as a template, then tinted white (palette colours would fill the screen layer).
let config = NSImage.SymbolConfiguration(pointSize: 440, weight: .regular).applying(.preferringMonochrome())
let symbol = NSImage(systemSymbolName: "display", accessibilityDescription: nil)!
    .withSymbolConfiguration(config)!
let s = symbol.size
let white = NSImage(size: s, flipped: false) { rect in
    symbol.draw(in: rect)
    NSColor.white.set()
    rect.fill(using: .sourceAtop)
    return true
}
white.draw(in: NSRect(x: (CGFloat(size) - s.width) / 2, y: (CGFloat(size) - s.height) / 2,
                      width: s.width, height: s.height))

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("Wrote \(out)")
