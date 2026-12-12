//
//  DemoFixtures.swift
//  AssistantDemoShared
//
//  Generates real local sample PDFs, EXIF/GPS-tagged high-res images, and large
//  clipboard logs so every composer & attachment feature can be exercised in one
//  click across macOS, iOS, and iPadOS.
//

#if os(macOS)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif
import AssistantKit
import AssistantUI
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

@MainActor
public enum DemoFixtures {
    /// Generates a 2600x1600 JPEG carrying fake GPS + EXIF tags, then passes it
    /// through `AssistantAttachmentBuilder.buildImageAttachment` so you can verify
    /// ImageIO downscaling (<= 2048px), EXIF scrubbing, and 480px preview creation.
    public static func makeSampleHighResEXIFImageAttachment() -> AssistantAttachment? {
        let width = 2600
        let height = 1600
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        // Draw colorful diagonal stripes so the preview & zoom sheet look crisp.
        let colors: [CGColor] = [
            CGColor(red: 0.24, green: 0.28, blue: 0.78, alpha: 1),
            CGColor(red: 0.14, green: 0.56, blue: 0.78, alpha: 1),
            CGColor(red: 0.16, green: 0.68, blue: 0.48, alpha: 1),
            CGColor(red: 0.92, green: 0.56, blue: 0.20, alpha: 1),
        ]
        let bandW = width / colors.count
        for (idx, color) in colors.enumerated() {
            ctx.setFillColor(color)
            ctx.fill(CGRect(x: idx * bandW, y: 0, width: bandW + 2, height: height))
        }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.9))
        ctx.fill(CGRect(x: 240, y: 520, width: 2120, height: 560))

        guard let cgImage = ctx.makeImage() else { return nil }
        let rawOut = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(rawOut, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        let metadata: [CFString: Any] = [
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 37.3349,
                kCGImagePropertyGPSLongitude: -122.0090,
            ],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifUserComment: "Demo EXIF comment (should be scrubbed)",
            ],
        ]
        CGImageDestinationAddImage(dest, cgImage, metadata as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }

        return AssistantAttachmentBuilder.buildImageAttachment(
            from: rawOut as Data,
            name: "sample-photo-exif.jpg"
        )
    }

    /// Generates a real 2-page PDF in the temporary directory for testing PDF text/image import.
    public static func makeSamplePDFFileURL() -> URL? {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("AssistantKit-Demo-\(UUID().uuidString.prefix(6)).pdf")
        var mediaBox = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let consumer = CGDataConsumer(url: url as CFURL),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)
        else { return nil }

        for page in 1 ... 2 {
            ctx.beginPDFPage(nil)
            ctx.setFillColor(CGColor(red: 0.97, green: 0.98, blue: 1.0, alpha: 1))
            ctx.fill(mediaBox)

            let accent = page == 1
                ? CGColor(red: 0.29, green: 0.29, blue: 0.78, alpha: 1)
                : CGColor(red: 0.14, green: 0.63, blue: 0.36, alpha: 1)
            ctx.setFillColor(accent)
            ctx.fill(CGRect(x: 48, y: 740, width: 499, height: 54))

            let titleText = "AssistantKit Demo PDF — Page \(page)"
            let bodyText = """
            Page \(page) of 2

            This PDF was generated locally by AssistantDemo to test:
            1. PDF text extraction (Import as Text)
            2. PDF page-to-image rendering (Convert Pages to Images)
            3. ImageIO downscaling & thumbnail previews
            """

            #if os(macOS)
            NSGraphicsContext.saveGraphicsState()
            let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.current = nsCtx
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.boldSystemFont(ofSize: 22),
                .foregroundColor: NSColor.white,
            ]
            NSString(string: titleText)
                .draw(at: NSPoint(x: 64, y: 754), withAttributes: titleAttrs)

            let bodyAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 14),
                .foregroundColor: NSColor.darkGray,
            ]
            NSString(string: bodyText).draw(in: NSRect(x: 48, y: 420, width: 499, height: 280), withAttributes: bodyAttrs)
            NSGraphicsContext.restoreGraphicsState()
            #elseif canImport(UIKit)
            ctx.saveGState()
            // Flip UIKit text drawing vertically inside PDF bottom-left coordinates.
            ctx.translateBy(x: 0, y: mediaBox.height)
            ctx.scaleBy(x: 1, y: -1)
            UIGraphicsPushContext(ctx)
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 22),
                .foregroundColor: UIColor.white,
            ]
            NSString(string: titleText)
                .draw(at: CGPoint(x: 64, y: 64), withAttributes: titleAttrs)

            let bodyAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 14),
                .foregroundColor: UIColor.darkGray,
            ]
            NSString(string: bodyText)
                .draw(in: CGRect(x: 48, y: 136, width: 499, height: 280), withAttributes: bodyAttrs)
            UIGraphicsPopContext()
            ctx.restoreGState()
            #endif

            ctx.endPDFPage()
        }
        ctx.closePDF()
        return url
    }

    /// Generates a ~1,500-character structured log snippet for testing clipboard auto-attachment on paste.
    public static func makeLargeSampleLog() -> String {
        var lines = [
            "=== AssistantKit Demo Diagnostic Log (1,500+ chars) ===",
            "Timestamp: \(ISO8601DateFormatter().string(from: Date()))",
            "",
        ]
        for idx in 1 ... 32 {
            lines.append(
                String(
                    format: "[%02d] INFO  worker-%d  processed batch=%04d latency=%dms status=OK",
                    idx,
                    (idx % 4) + 1,
                    1000 + idx * 7,
                    12 + (idx * 3) % 45
                )
            )
        }
        return lines.joined(separator: "\n")
    }
}
