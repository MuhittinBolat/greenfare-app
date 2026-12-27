// App Store saydamlık kanalı olan görseli kabul etmez; dosyalar yerinde düz renge çevrilir. Çalıştırma: swift tool/store/flatten.swift dosya.png…
import CoreGraphics
import Foundation
import ImageIO
for p in CommandLine.arguments.dropFirst() {
    let u = URL(fileURLWithPath: p) as CFURL
    let i = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(u, nil)!, 0, nil)!
    let c = CGContext(data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
    let d = CGImageDestinationCreateWithURL(u, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(d, c.makeImage()!, nil); CGImageDestinationFinalize(d)
}
