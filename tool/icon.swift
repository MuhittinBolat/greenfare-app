// Uygulama simgesini çizer: yeşil zemin, fiyat etiketi biçiminde yol iğnesi, içinde onay işareti.
// Çalıştırma (proje kökünde): swift tool/icon.swift
import AppKit

func draw(_ px: Int, background: Bool, scale: CGFloat = 1, mono: Bool = false, round: Bool = false) -> Data {
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: (background && !round ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue)!
    let s = CGFloat(px) / 1024
    ctx.scaleBy(x: s, y: s)
    if background {
        if round { ctx.addEllipse(in: CGRect(x: 0, y: 0, width: 1024, height: 1024)); ctx.clip() }
        let g = CGGradient(colorsSpace: nil, colors: [CGColor(red: 0.10, green: 0.78, blue: 0.45, alpha: 1), CGColor(red: 0.02, green: 0.50, blue: 0.33, alpha: 1)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 1024), end: CGPoint(x: 1024, y: 0), options: [])
    }
    ctx.translateBy(x: 512, y: 512); ctx.scaleBy(x: scale, y: scale); ctx.translateBy(x: -512, y: -512)
    // İğne: daire + sivri uç
    let c = CGPoint(x: 512, y: 590), r: CGFloat = 262, tip = CGPoint(x: 512, y: 148)
    let pin = CGMutablePath()
    pin.addArc(center: c, radius: r, startAngle: -.pi * 0.21, endAngle: .pi * 1.21, clockwise: false)
    pin.addQuadCurve(to: tip, control: CGPoint(x: 400, y: 300))
    pin.addQuadCurve(to: CGPoint(x: c.x + r * cos(-.pi * 0.21), y: c.y + r * sin(-.pi * 0.21)), control: CGPoint(x: 624, y: 300))
    pin.closeSubpath()
    ctx.setFillColor(.white); ctx.addPath(pin); ctx.fillPath()
    let check = CGMutablePath()
    check.move(to: CGPoint(x: 386, y: 588)); check.addLine(to: CGPoint(x: 478, y: 492)); check.addLine(to: CGPoint(x: 648, y: 690))
    ctx.setLineWidth(82); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    if mono { ctx.setBlendMode(.clear) }
    ctx.setStrokeColor(CGColor(red: 0.03, green: 0.56, blue: 0.36, alpha: 1)); ctx.addPath(check); ctx.strokePath()
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}
func save(_ d: Data, _ path: String) {
    try! FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try! d.write(to: URL(fileURLWithPath: path))
}
let ios = "ios/Runner/Assets.xcassets/AppIcon.appiconset/"
for (name, px) in [("1024x1024@1x", 1024), ("20x20@1x", 20), ("20x20@2x", 40), ("20x20@3x", 60), ("29x29@1x", 29), ("29x29@2x", 58), ("29x29@3x", 87), ("40x40@1x", 40), ("40x40@2x", 80), ("40x40@3x", 120), ("60x60@2x", 120), ("60x60@3x", 180), ("76x76@1x", 76), ("76x76@2x", 152), ("83.5x83.5@2x", 167)] {
    save(draw(px, background: true), ios + "Icon-App-\(name).png")
}
for (name, px) in [("LaunchImage", 120), ("LaunchImage@2x", 240), ("LaunchImage@3x", 360)] { save(draw(px, background: true, round: true), "ios/Runner/Assets.xcassets/LaunchImage.imageset/\(name).png") }
let res = "android/app/src/main/res/"
for (d, k) in [("mdpi", 1.0), ("hdpi", 1.5), ("xhdpi", 2.0), ("xxhdpi", 3.0), ("xxxhdpi", 4.0)] {
    save(draw(Int(48 * k), background: true, round: true), res + "mipmap-\(d)/ic_launcher.png")
    // Uyarlanabilir simgede kenar payı sistemce kırpılır; şekil güvenli alanda kalır.
    save(draw(Int(108 * k), background: false, scale: 0.62), res + "mipmap-\(d)/ic_fore.png")
    save(draw(Int(108 * k), background: false, scale: 0.62, mono: true), res + "mipmap-\(d)/ic_mono.png")
}
save(draw(512, background: true), "docs/play-icon-512.png")
