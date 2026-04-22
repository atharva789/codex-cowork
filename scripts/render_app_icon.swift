import AppKit
import Foundation

let outputArgument = CommandLine.arguments.dropFirst().first ?? ".build-app-assets/AppIcon-1024.png"
let outputURL = URL(fileURLWithPath: outputArgument)
let outputDirectory = outputURL.deletingLastPathComponent()
try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

let size = 1024
let canvasRect = CGRect(x: 0, y: 0, width: size, height: size)

guard let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: size,
    pixelsHigh: size,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fatalError("Failed to allocate bitmap")
}

bitmap.size = NSSize(width: size, height: size)

guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
    fatalError("Failed to create graphics context")
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context

let roundedRect = NSBezierPath(
    roundedRect: canvasRect.insetBy(dx: 42, dy: 42),
    xRadius: 236,
    yRadius: 236
)

let backgroundGradient = NSGradient(colors: [
    NSColor(calibratedWhite: 0.04, alpha: 1),
    NSColor(calibratedWhite: 0.08, alpha: 1),
    NSColor(calibratedWhite: 0.12, alpha: 1),
])
backgroundGradient?.draw(in: roundedRect, angle: -38)

NSColor(calibratedWhite: 1.0, alpha: 0.08).setStroke()
roundedRect.lineWidth = 14
roundedRect.stroke()

let haloRect = canvasRect.insetBy(dx: 170, dy: 170)
let halo = NSBezierPath(ovalIn: haloRect)
let haloGradient = NSGradient(colors: [
    NSColor(calibratedWhite: 1.0, alpha: 0.12),
    NSColor(calibratedWhite: 0.5, alpha: 0.0),
])
haloGradient?.draw(in: halo, relativeCenterPosition: NSPoint(x: 0, y: 0))

let center = CGPoint(x: canvasRect.midX, y: canvasRect.midY)
let radius: CGFloat = 292
let baseLineWidth: CGFloat = 122
let highlightWidth: CGFloat = 42

let arcColors: [NSColor] = [
    NSColor(calibratedWhite: 0.97, alpha: 1),
    NSColor(calibratedWhite: 0.88, alpha: 1),
    NSColor(calibratedWhite: 0.76, alpha: 1),
]

for (index, color) in arcColors.enumerated() {
    let startAngle = CGFloat(22 + index * 120)
    let endAngle = CGFloat(292 + index * 120)

    let shadow = NSShadow()
    shadow.shadowBlurRadius = 24
    shadow.shadowOffset = NSSize(width: 0, height: -6)
    shadow.shadowColor = color.withAlphaComponent(0.18)
    shadow.set()

    let arc = NSBezierPath()
    arc.appendArc(withCenter: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: false)
    arc.lineWidth = baseLineWidth
    arc.lineCapStyle = .round
    arc.lineJoinStyle = .round
    color.setStroke()
    arc.stroke()

    NSShadow().set()
    let highlight = NSBezierPath()
    highlight.appendArc(withCenter: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: false)
    highlight.lineWidth = highlightWidth
    highlight.lineCapStyle = .round
    highlight.lineJoinStyle = .round
    NSColor(calibratedWhite: 1.0, alpha: index == 1 ? 0.34 : 0.18).setStroke()
    highlight.stroke()
}

let coreRect = CGRect(x: center.x - 108, y: center.y - 108, width: 216, height: 216)
let core = NSBezierPath(ovalIn: coreRect)
let coreGradient = NSGradient(colors: [
    NSColor(calibratedWhite: 0.07, alpha: 1),
    NSColor(calibratedWhite: 0.14, alpha: 1),
])
coreGradient?.draw(in: core, relativeCenterPosition: NSPoint(x: 0, y: 0))
NSColor(calibratedWhite: 1.0, alpha: 0.08).setStroke()
core.lineWidth = 10
core.stroke()

NSGraphicsContext.restoreGraphicsState()

guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("Failed to encode PNG")
}

try pngData.write(to: outputURL)
print(outputURL.path)
