import AppKit
import CoreGraphics
import Foundation

// Renders a crisp 1024x1024 macOS squircle icon for DroidBridge.
let size = 1024
let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fatalError("Failed to create CGContext")
}

let rect = CGRect(x: 0, y: 0, width: size, height: size)
let pad: CGFloat = 92
let iconRect = rect.insetBy(dx: pad, dy: pad)
let cornerRadius: CGFloat = 190

// Drop shadow under rounded square
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -22), blur: 48, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.32))
let squircle = CGPath(roundedRect: iconRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
ctx.addPath(squircle)
ctx.setFillColor(CGColor(red: 0.08, green: 0.14, blue: 0.24, alpha: 1.0))
ctx.fillPath()
ctx.restoreGState()

// Clip to squircle for rich gradient background
ctx.saveGState()
ctx.addPath(squircle)
ctx.clip()

let bgColors = [
    CGColor(red: 0.06, green: 0.16, blue: 0.36, alpha: 1.0),
    CGColor(red: 0.09, green: 0.34, blue: 0.56, alpha: 1.0),
    CGColor(red: 0.08, green: 0.54, blue: 0.42, alpha: 1.0)
] as CFArray
let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.52, 1.0])!
ctx.drawLinearGradient(
    bgGradient,
    start: CGPoint(x: iconRect.minX, y: iconRect.maxY),
    end: CGPoint(x: iconRect.maxX, y: iconRect.minY),
    options: []
)

// Subtle top highlight glow
let glowColors = [
    CGColor(red: 1, green: 1, blue: 1, alpha: 0.22),
    CGColor(red: 1, green: 1, blue: 1, alpha: 0.0)
] as CFArray
let glowGrad = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0])!
ctx.drawRadialGradient(
    glowGrad,
    startCenter: CGPoint(x: 340, y: 800),
    startRadius: 0,
    endCenter: CGPoint(x: 340, y: 800),
    endRadius: 520,
    options: [.drawsBeforeStartLocation]
)

// Subtle inner rim
ctx.addPath(squircle)
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
ctx.setLineWidth(6)
ctx.strokePath()

// Left Mac icon card (stylized rounded laptop screen)
let leftCard = CGRect(x: 208, y: 382, width: 224, height: 170)
let leftPath = CGPath(roundedRect: leftCard, cornerWidth: 28, cornerHeight: 28, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.25))
ctx.addPath(leftPath)
ctx.setFillColor(CGColor(red: 0.96, green: 0.98, blue: 1.0, alpha: 0.96))
ctx.fillPath()
ctx.restoreGState()

// Mac inner screen
let screenRect = leftCard.insetBy(dx: 18, dy: 18)
let screenPath = CGPath(roundedRect: screenRect, cornerWidth: 14, cornerHeight: 14, transform: nil)
ctx.addPath(screenPath)
ctx.setFillColor(CGColor(red: 0.18, green: 0.50, blue: 0.96, alpha: 1.0))
ctx.fillPath()

// Mac base bar
let baseRect = CGRect(x: 186, y: 350, width: 268, height: 22)
let basePath = CGPath(roundedRect: baseRect, cornerWidth: 11, cornerHeight: 11, transform: nil)
ctx.addPath(basePath)
ctx.setFillColor(CGColor(red: 0.93, green: 0.96, blue: 1.0, alpha: 0.95))
ctx.fillPath()

// Right Android phone card
let phoneRect = CGRect(x: 618, y: 312, width: 196, height: 320)
let phonePath = CGPath(roundedRect: phoneRect, cornerWidth: 38, cornerHeight: 38, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.25))
ctx.addPath(phonePath)
ctx.setFillColor(CGColor(red: 0.96, green: 1.0, blue: 0.98, alpha: 0.97))
ctx.fillPath()
ctx.restoreGState()

let phoneScreen = phoneRect.insetBy(dx: 16, dy: 26)
let phoneScreenPath = CGPath(roundedRect: phoneScreen, cornerWidth: 24, cornerHeight: 24, transform: nil)
ctx.addPath(phoneScreenPath)
ctx.setFillColor(CGColor(red: 0.14, green: 0.72, blue: 0.45, alpha: 1.0))
ctx.fillPath()

// Phone camera punch hole
let camRect = CGRect(x: phoneRect.midX - 8, y: phoneScreen.maxY - 22, width: 16, height: 16)
ctx.setFillColor(CGColor(red: 0.08, green: 0.22, blue: 0.16, alpha: 0.75))
ctx.fillEllipse(in: camRect)

// High-speed bidirectional transfer arrows bridging Mac & Android
func drawArrow(startX: CGFloat, endX: CGFloat, y: CGFloat, color: CGColor, pointingRight: Bool) {
    let shaftHeight: CGFloat = 24
    let headLen: CGFloat = 46
    let headHalfH: CGFloat = 44
    let path = CGMutablePath()
    if pointingRight {
        path.move(to: CGPoint(x: startX, y: y - shaftHeight / 2))
        path.addLine(to: CGPoint(x: endX - headLen, y: y - shaftHeight / 2))
        path.addLine(to: CGPoint(x: endX - headLen, y: y - headHalfH))
        path.addLine(to: CGPoint(x: endX, y: y))
        path.addLine(to: CGPoint(x: endX - headLen, y: y + headHalfH))
        path.addLine(to: CGPoint(x: endX - headLen, y: y + shaftHeight / 2))
        path.addLine(to: CGPoint(x: startX, y: y + shaftHeight / 2))
    } else {
        path.move(to: CGPoint(x: startX, y: y - shaftHeight / 2))
        path.addLine(to: CGPoint(x: endX + headLen, y: y - shaftHeight / 2))
        path.addLine(to: CGPoint(x: endX + headLen, y: y - headHalfH))
        path.addLine(to: CGPoint(x: endX, y: y))
        path.addLine(to: CGPoint(x: endX + headLen, y: y + headHalfH))
        path.addLine(to: CGPoint(x: endX + headLen, y: y + shaftHeight / 2))
        path.addLine(to: CGPoint(x: startX, y: y + shaftHeight / 2))
    }
    path.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 16, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.30))
    ctx.addPath(path)
    ctx.setFillColor(color)
    ctx.fillPath()
    ctx.restoreGState()
}

// Top arrow: Mac -> Android
drawArrow(
    startX: 356,
    endX: 694,
    y: 526,
    color: CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.98),
    pointingRight: true
)

// Bottom arrow: Android -> Mac
drawArrow(
    startX: 694,
    endX: 356,
    y: 416,
    color: CGColor(red: 0.72, green: 1.0, blue: 0.86, alpha: 0.98),
    pointingRight: false
)

// Subtle folder silhouette accents inside bottom strip? Clean minimal wins.
ctx.restoreGState()

let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"
guard let cgImage = ctx.makeImage() else {
    fatalError("Failed to create CGImage")
}
let rep = NSBitmapImageRep(cgImage: cgImage)
guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fatalError("Failed to encode PNG")
}
try pngData.write(to: URL(fileURLWithPath: outputPath))
print("Generated icon at \(outputPath)")
