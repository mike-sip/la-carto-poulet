// Turns raw simulator captures (1320x2868) into titled App Store pictures, one folder per screen size.
// swift compose.swift <folder with map, conclave, sheet, form and carnet .png> <output folder>
import AppKit
import CoreText

let input = CommandLine.arguments[1], output = CommandLine.arguments[2]
let font = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../fonts/Shrikhand-Regular.ttf")
CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil)

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}
let yolk = color(0xFFC425), comb = color(0xC1121F), ink = color(0x14213D), feather = NSColor.white

let pages: [(shot: String, title: String, back: NSColor, text: NSColor)] = [
    ("map", "Où manger\ndu poulet ?", yolk, ink),
    ("conclave", "À plusieurs ?\nVotez !", comb, feather),
    ("sheet", "Horaires, notes,\nitinéraire", yolk, ink),
    ("form", "Note-le\nen pilons", comb, feather),
    ("carnet", "Collectionne\ntes poulets", yolk, ink),
]
// 6.9", 6.5" and 6.3" screens.
for (folder, width, height) in [("", 1320, 2868), ("6.5", 1284, 2778), ("6.3", 1206, 2622)] {
    let directory = output + "/" + folder
    try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    for (index, page) in pages.enumerated() {
        let (w, h) = (CGFloat(width), CGFloat(height)), unit = w / 1320
        // No alpha channel: App Store Connect refuses it.
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        page.back.setFill()
        NSRect(x: 0, y: 0, width: w, height: h).fill()

        let center = NSMutableParagraphStyle()
        center.alignment = .center
        center.lineHeightMultiple = 0.95
        (page.title as NSString).draw(in: NSRect(x: 30 * unit, y: h - 480 * unit, width: w - 60 * unit, height: 380 * unit), withAttributes: [
            .font: NSFont(name: "Shrikhand-Regular", size: 134 * unit)!, .foregroundColor: page.text, .paragraphStyle: center])

        let shot = NSImage(contentsOfFile: "\(input)/\(page.shot).png")!
        let phoneHeight = h - 610 * unit, phoneWidth = phoneHeight * 1320 / 2868, scale = phoneWidth / 1320
        let screen = NSRect(x: (w - phoneWidth) / 2, y: 80 * unit, width: phoneWidth, height: phoneHeight)
        ink.setFill()
        NSBezierPath(roundedRect: screen.insetBy(dx: -22 * unit, dy: -22 * unit), xRadius: 170 * scale + 22 * unit, yRadius: 170 * scale + 22 * unit).fill()
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: screen, xRadius: 170 * scale, yRadius: 170 * scale).addClip()
        shot.draw(in: screen)
        // Captures leave the camera's pill out, at times: draw it on all.
        NSColor.black.setFill()
        NSBezierPath(roundedRect: NSRect(x: screen.midX - 142 * scale, y: screen.maxY - 152 * scale, width: 284 * scale, height: 110 * scale),
                     xRadius: 55 * scale, yRadius: 55 * scale).fill()
        NSGraphicsContext.restoreGraphicsState()

        let jpeg = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.92])!
        try jpeg.write(to: URL(fileURLWithPath: "\(directory)/\(index + 1)-\(page.shot).jpg"))
    }
}
