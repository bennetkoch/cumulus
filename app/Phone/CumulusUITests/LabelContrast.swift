import UIKit
import XCTest

/// Independent cross-check for the 26.5 simulator's gradient-background findings.
/// Restrict this to short labels set in the standard dark ink on the light sky.
/// Never apply it to images, icons, display amounts or custom accessibility controls.
@MainActor
struct LabelContrast {
    let ratio: Double
    let coverage: Double

    static func recheck(_ element: XCUIElement) -> Bool {
        guard [.staticText, .button, .link].contains(element.elementType),
            !element.label.isEmpty
        else { return false }
        let screenshot = element.screenshot()
        guard let image = screenshot.image.cgImage, let result = measure(image) else { return false }
        // For text-sized controls, require readable cores from the actual app ink
        // and a locally sampled background. A bright icon alone cannot pass.
        let passed = result.ratio >= 4.5 && result.coverage >= 0.005
        print(
            String(
                format: "AX rendered text: %.2f:1 across %.2f%% core pixels (%@)",
                result.ratio, 100 * result.coverage, passed ? "confirmed" : "investigate"))
        if passed {
            let proof = XCTAttachment(screenshot: screenshot)
            proof.name = String(format: "Rendered contrast %.2f to 1", result.ratio)
            proof.lifetime = .keepAlways
            XCTContext.runActivity(named: "Gradient contrast measurement") { $0.add(proof) }
        }
        return passed
    }

    static func measure(_ source: CGImage) -> LabelContrast? {
        let w = source.width
        let h = source.height
        guard w > 6, h > 6, w <= 1800, h <= 420 else { return nil }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let drew = bytes.withUnsafeMutableBytes { storage -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                let ctx = CGContext(
                    data: storage.baseAddress, width: w, height: h,
                    bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
            else { return false }
            ctx.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drew else { return nil }
        let linear = (0...255).map { v -> Double in
            let c = Double(v) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        var brightness = [Double](repeating: 0, count: w * h)
        var ink = [Int]()
        var white = [Int]()
        var blueCount = 0
        for i in brightness.indices {
            let k = 4 * i
            guard bytes[k + 3] == 255 else { return nil }
            let r = Int(bytes[k])
            let g = Int(bytes[k + 1])
            let b = Int(bytes[k + 2])
            brightness[i] = 0.2126 * linear[r] + 0.7152 * linear[g] + 0.0722 * linear[b]
            // Match opaque pixels of #141c2c and #2e3a4f with a small color
            // conversion tolerance. Exclude antialiased edge pixels.
            if (abs(r - 20) <= 3 && abs(g - 28) <= 3 && abs(b - 44) <= 3)
                || (abs(r - 46) <= 3 && abs(g - 58) <= 3 && abs(b - 79) <= 3)
            {
                ink.append(i)
            }
            if r >= 253 && g >= 253 && b >= 253 { white.append(i) }
            if abs(r - 32) < 6 && abs(g - 86) < 6 && abs(b - 220) < 6 { blueCount += 1 }
        }
        let reversed = blueCount > w * h / 2
        let cores = reversed ? white : ink
        guard cores.count >= 24 else { return nil }
        var ratios = [Double]()
        // Take the fifth percentile across glyphs to reduce interference from adjacent letters.
        // Estimate background from the outer quartile of the surrounding ring. A median
        // is easily biased by neighboring strokes in bold text. Do not use the
        // brightest point in the screenshot or a remote background sample.
        for i in cores {
            let x = i % w
            let y = i / w
            var ring = [Double]()
            for dx in stride(from: -10, through: 10, by: 5) {
                for dy in stride(from: -10, through: 10, by: 5)
                where (abs(dx) == 10 || abs(dy) == 10) && (0..<w).contains(x + dx) && (0..<h).contains(y + dy) {
                    ring.append(brightness[i + dx + dy * w])
                }
            }
            guard ring.count >= 4 else { return nil }
            let background = ring.sorted()[ring.count * (reversed ? 1 : 3) / 4]
            let ratio = (background + 0.05) / (brightness[i] + 0.05)
            ratios.append(reversed ? 1 / ratio : ratio)
        }
        return LabelContrast(
            ratio: ratios.sorted()[ratios.count / 20], coverage: Double(cores.count) / Double(w * h))
    }
}
