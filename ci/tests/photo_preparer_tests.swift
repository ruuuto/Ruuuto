// requires: PhotoImagePreparer.swift
// tests: photoPreparerTests
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// RCNO-30: GPS付きの写真から、位置情報のないアップロード用JPEGを作れるか

/// 幅 w・高さ h の画像に、GPS（EXIF と XMP）と向き orientation を付けたJPEGを作る
func makeGPSJPEG(width w: Int, height h: Int, orientation: Int = 1) -> Data {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    let image = ctx.makeImage()!

    let out = NSMutableData()
    let dest = CGImageDestinationCreateWithData(out as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil)!
    let props: [CFString: Any] = [
        kCGImagePropertyOrientation: orientation,
        kCGImagePropertyGPSDictionary: [
            kCGImagePropertyGPSLatitude: 35.6812, kCGImagePropertyGPSLatitudeRef: "N",
            kCGImagePropertyGPSLongitude: 139.7671, kCGImagePropertyGPSLongitudeRef: "E",
        ],
        kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "test"],
    ]
    CGImageDestinationAddImage(dest, image, props as CFDictionary)
    CGImageDestinationFinalize(dest)
    return out as Data
}

let photoPreparerTests: [(String, () -> String?)] = [
    ("RCNO-30 元の画像にはGPSがある（検査の前提）", {
        PhotoImagePreparer.containsLocation(makeGPSJPEG(width: 64, height: 32)) ? nil : "GPSを検出できない"
    }),
    ("RCNO-30 作り直した画像にGPSがない", {
        let prepared = try? PhotoImagePreparer.prepare(makeGPSJPEG(width: 64, height: 32))
        guard let prepared else { return "prepare が失敗した" }
        return PhotoImagePreparer.containsLocation(prepared.data) ? "GPSが残っている" : nil
    }),
    ("RCNO-30 EXIF も残らない", {
        guard let prepared = try? PhotoImagePreparer.prepare(makeGPSJPEG(width: 64, height: 32)),
              let src = CGImageSourceCreateWithData(prepared.data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        else { return "読み直せない" }
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        return exif?[kCGImagePropertyExifUserComment] == nil ? nil : "EXIFのコメントが残っている"
    }),
    ("RCNO-30 向きを画素に反映する（90度回転の写真は縦長になる）", {
        guard let p = try? PhotoImagePreparer.prepare(makeGPSJPEG(width: 64, height: 32, orientation: 6))
        else { return "prepare が失敗した" }
        return (p.width, p.height) == (32, 64) ? nil : "大きさが \(p.width)x\(p.height)"
    }),
    ("RCNO-30 長辺を2048に縮める", {
        guard let p = try? PhotoImagePreparer.prepare(makeGPSJPEG(width: 4096, height: 1024))
        else { return "prepare が失敗した" }
        return (p.width, p.height) == (2048, 512) ? nil : "大きさが \(p.width)x\(p.height)"
    }),
    ("RCNO-30 画像でないデータは unreadable", {
        do { _ = try PhotoImagePreparer.prepare(Data("not an image".utf8)); return "例外にならない" }
        catch PhotoPreparationError.unreadable { return nil }
        catch { return "別の例外 \(error)" }
    }),
]
