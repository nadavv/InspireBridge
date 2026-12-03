// Generates the app icon: an indoor spin bike with broadcast waves.
// Usage: swift tools/make_icon.swift InspireBridge/Assets.xcassets/AppIcon.appiconset/icon-1024.png
import AppKit

let size: CGFloat = 1024
// 32 bits per pixel with the alpha byte ignored: Core Graphics cannot draw into
// 24-bit RGB, and the App Store/iOS reject icons that have transparency.
guard let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8,
                          bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
    fatalError("Could not create drawing context")
}
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

// Background: deep blue to teal (origin is bottom-left).
NSGradient(starting: NSColor(red: 0.06, green: 0.13, blue: 0.32, alpha: 1),
           ending: NSColor(red: 0.02, green: 0.55, blue: 0.62, alpha: 1))!
    .draw(in: NSRect(x: 0, y: 0, width: size, height: size), angle: 60)

ctx.setLineCap(.round)
ctx.setLineJoin(.round)

func line(_ points: [CGPoint], width: CGFloat, color: NSColor) {
    ctx.setStrokeColor(color.cgColor)
    ctx.setLineWidth(width)
    ctx.addLines(between: points)
    ctx.strokePath()
}

let white = NSColor.white
let accent = NSColor(red: 0.45, green: 1.0, blue: 0.75, alpha: 1)

// Base stand with two feet.
line([CGPoint(x: 230, y: 250), CGPoint(x: 790, y: 250)], width: 46, color: white)

// Flywheel (front).
let fly = CGPoint(x: 640, y: 390)
ctx.setStrokeColor(white.cgColor)
ctx.setLineWidth(42)
ctx.strokeEllipse(in: CGRect(x: fly.x - 125, y: fly.y - 125, width: 250, height: 250))
ctx.setFillColor(white.cgColor)
ctx.fillEllipse(in: CGRect(x: fly.x - 26, y: fly.y - 26, width: 52, height: 52))

// Frame: rear leg up to the seat, down tube to the flywheel, front leg to the base.
let seat = CGPoint(x: 360, y: 640)
let crank = CGPoint(x: 450, y: 430)
line([CGPoint(x: 300, y: 250), seat], width: 44, color: white)
// Starts exactly on the rear leg (x at y=470 along 300,250 → 360,640) so no stub sticks out.
line([CGPoint(x: 334, y: 470), crank, fly], width: 44, color: white)
line([fly, CGPoint(x: 700, y: 250)], width: 44, color: white)

// Handlebar post and bars.
let bar = CGPoint(x: 610, y: 690)
line([CGPoint(x: 575, y: 470), bar], width: 40, color: white)
line([CGPoint(x: 560, y: 700), CGPoint(x: 690, y: 730)], width: 40, color: white)

// Saddle.
ctx.setFillColor(white.cgColor)
ctx.addPath(CGPath(roundedRect: CGRect(x: seat.x - 85, y: seat.y - 8, width: 170, height: 46),
                   cornerWidth: 23, cornerHeight: 23, transform: nil))
ctx.fillPath()

// Crank and pedal.
line([crank, CGPoint(x: 405, y: 350)], width: 30, color: white)
line([CGPoint(x: 370, y: 350), CGPoint(x: 440, y: 350)], width: 30, color: white)

// Broadcast waves, top right: the data going out to Zwift.
let waveCenter = CGPoint(x: 720, y: 760)
for (i, radius) in [CGFloat(70), 130, 190].enumerated() {
    ctx.setStrokeColor(accent.withAlphaComponent(1.0 - CGFloat(i) * 0.22).cgColor)
    ctx.setLineWidth(34)
    ctx.addArc(center: waveCenter, radius: radius, startAngle: .pi * 0.05, endAngle: .pi * 0.45, clockwise: false)
    ctx.strokePath()
}

NSGraphicsContext.restoreGraphicsState()
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: CommandLine.arguments[1]))

// Sanity check so a blank image can never slip through again.
for (name, x, y) in [("corner", 20, 20), ("flywheel ring", 640, 1024 - 390 - 125), ("wave", 790, 1024 - 760 - 100)] {
    let c = rep.colorAt(x: x, y: y)!
    print(String(format: "%@: r=%.2f g=%.2f b=%.2f", name, c.redComponent, c.greenComponent, c.blueComponent))
}
