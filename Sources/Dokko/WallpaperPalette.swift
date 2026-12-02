import AppKit
import ImageIO

/// Extracts a color palette from an image (k-means on a small thumbnail).
enum WallpaperPalette {
    static func currentWallpaperURL() -> URL? {
        guard let screen = NSScreen.screens.first else { return nil }
        return NSWorkspace.shared.desktopImageURL(for: screen)
    }

    /// For dynamic wallpapers (.heic), the frame that fits the appearance or time of day is used.
    static func extract(from url: URL, dark: Bool = DynamicWallpaper.isDark, date: Date = Date()) -> Palette? {
        guard let cg = DynamicWallpaper.image(at: url, dark: dark, date: date) else { return nil }

        let w = 48, h = 48
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        buf.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h,
                                      bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        }

        var pixels: [SIMD3<Double>] = []
        for i in 0..<(w * h) where buf[i * 4 + 3] > 128 {
            pixels.append(SIMD3(Double(buf[i * 4]) / 255,
                                Double(buf[i * 4 + 1]) / 255,
                                Double(buf[i * 4 + 2]) / 255))
        }
        guard pixels.count > 50 else { return nil }

        // k-means with fixed starting points spread by brightness (deterministic)
        let k = 6
        let sorted = pixels.sorted { lum($0) < lum($1) }
        var centers = (0..<k).map { sorted[(2 * $0 + 1) * sorted.count / (2 * k)] }
        var counts = [Int](repeating: 0, count: k)

        for _ in 0..<10 {
            var sums = [SIMD3<Double>](repeating: .zero, count: k)
            counts = [Int](repeating: 0, count: k)
            for p in pixels {
                var best = 0
                var bd = Double.infinity
                for j in 0..<k {
                    let d = p - centers[j]
                    let dd = (d * d).sum()
                    if dd < bd { bd = dd; best = j }
                }
                sums[best] += p
                counts[best] += 1
            }
            for j in 0..<k where counts[j] > 0 {
                centers[j] = sums[j] / Double(counts[j])
            }
        }

        let total = Double(pixels.count)
        let cl: [(c: SIMD3<Double>, share: Double)] = (0..<k)
            .filter { counts[$0] > 0 }
            .map { (c: centers[$0], share: Double(counts[$0]) / total) }
        guard !cl.isEmpty else { return nil }

        // Background: darkest large cluster. Foreground: lightest cluster.
        let bgC = (cl.filter { $0.share >= 0.04 }.min { lum($0.c) < lum($1.c) } ?? cl[0]).c
        var fgC = (cl.filter { $0.share >= 0.01 }.max { lum($0.c) < lum($1.c) } ?? cl[0]).c
        if lum(fgC) - lum(bgC) < 0.45 {
            fgC = lum(bgC) < 0.5 ? SIMD3(0.93, 0.93, 0.95) : SIMD3(0.1, 0.1, 0.12)
        }
        let surfaceC = bgC + (fgC - bgC) * 0.12

        // Accent: vivid and common. Secondary: a different hue.
        func score(_ e: (c: SIMD3<Double>, share: Double)) -> Double {
            let (_, s, b) = hsb(e.c)
            guard s > 0.25, b > 0.35 else { return 0 }
            return s * b * pow(e.share, 0.3)
        }
        let ranked = cl.sorted { score($0) > score($1) }
        let accentEntry = ranked.first.flatMap { score($0) > 0 ? $0 : nil }
        let accentC = accentEntry?.c ?? fgC

        var secondaryC: SIMD3<Double>?
        if let a = accentEntry {
            let ah = hsb(a.c).h
            secondaryC = ranked.dropFirst().first { e in
                guard score(e) > 0 else { return false }
                let d = abs(hsb(e.c).h - ah)
                return min(d, 1 - d) > 0.08
            }?.c
        }
        if secondaryC == nil {
            let (h, s, b) = hsb(accentC)
            let ns = NSColor(hue: (h + 0.12).truncatingRemainder(dividingBy: 1),
                             saturation: max(s, 0.3), brightness: max(b, 0.6), alpha: 1)
                .usingColorSpace(.sRGB)
            secondaryC = ns.map { SIMD3(Double($0.redComponent), Double($0.greenComponent), Double($0.blueComponent)) }
        }

        return Palette(background: hex(bgC), surface: hex(surfaceC), foreground: hex(fgC),
                       accent: hex(accentC), secondary: hex(secondaryC ?? accentC))
    }

    private static func lum(_ c: SIMD3<Double>) -> Double {
        0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z
    }

    private static func hsb(_ c: SIMD3<Double>) -> (h: Double, s: Double, b: Double) {
        let ns = NSColor(srgbRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return (Double(h), Double(s), Double(b))
    }

    private static func hex(_ c: SIMD3<Double>) -> String {
        RGBA(min(max(c.x, 0), 1), min(max(c.y, 0), 1), min(max(c.z, 0), 1)).hex
    }
}

/// Follows the desktop wallpaper and creates a new theme when needed.
final class WallpaperWatcher {
    static let shared = WallpaperWatcher()
    private var lastKey = ""
    private var busy = false

    func start() {
        Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    private func tick() {
        let store = ThemeStore.shared
        guard store.followWallpaper, !busy, let url = WallpaperPalette.currentWallpaperURL() else { return }

        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let mtime = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        // The frame of a dynamic wallpaper changes with dark mode or the time of day.
        let dark = DynamicWallpaper.isDark
        let now = Date()
        let frame = DynamicWallpaper.frameIndex(at: url, dark: dark, date: now)
        let key = "\(url.path)|\(mtime)|\(frame)|\(store.followStyle.rawValue)|\(store.followApplyToCurrent)"
        guard key != lastKey else { return }
        lastKey = key
        busy = true

        DispatchQueue.global(qos: .utility).async { [weak self] in
            let palette = WallpaperPalette.extract(from: url, dark: dark, date: now)
            DispatchQueue.main.async {
                self?.busy = false
                if let palette { store.applyWallpaperTheme(palette, wallpaper: url) }
            }
        }
    }
}

// MARK: Dynamic wallpapers

/// Dynamic .heic wallpapers hold several images plus metadata saying which one to show:
/// "apr" (light/dark), "h24" (time of day) or "solar" (sun position).
enum DynamicWallpaper {
    static var isDark: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    static func image(at url: URL, dark: Bool, date: Date) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, frameIndex(at: url, dark: dark, date: date), nil)
    }

    /// Index of the image to use; 0 for ordinary images.
    static func frameIndex(at url: URL, dark: Bool, date: Date) -> Int {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return 0 }
        let count = CGImageSourceGetCount(src)
        guard count > 1, let meta = CGImageSourceCopyMetadataAtIndex(src, 0, nil),
              let tags = CGImageMetadataCopyTags(meta) as? [CGImageMetadataTag] else { return 0 }
        for tag in tags {
            guard let name = CGImageMetadataTagCopyName(tag) as String?,
                  let b64 = CGImageMetadataTagCopyValue(tag) as? String,
                  let data = Data(base64Encoded: b64),
                  let plist = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
            else { continue }
            let ap = plist["ap"] as? [String: Any] ?? [:]
            let index: Int?
            switch name {
            case "apr": index = appearance(plist, dark)
            case "h24": index = timeOfDay(plist, date) ?? appearance(ap, dark)
            case "solar": index = solar(plist, date) ?? appearance(ap, dark)
            default: index = nil
            }
            if let index, index >= 0, index < count { return index }
        }
        return 0
    }

    private static func num(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }

    private static func appearance(_ p: [String: Any], _ dark: Bool) -> Int? {
        num(p[dark ? "d" : "l"]).map { Int($0) }
    }

    private static func dayFraction(_ date: Date) -> Double {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (Double(c.hour ?? 12) * 60 + Double(c.minute ?? 0)) / 1440
    }

    /// "ti": [{i: image, t: fraction of the day}]; the last entry at or before now wins.
    private static func timeOfDay(_ p: [String: Any], _ date: Date) -> Int? {
        let items = (p["ti"] as? [[String: Any]] ?? [])
            .compactMap { d -> (i: Int, t: Double)? in
                guard let i = num(d["i"]), let t = num(d["t"]) else { return nil }
                return (Int(i), t)
            }
            .sorted { $0.t < $1.t }
        guard let last = items.last else { return nil }
        let now = dayFraction(date)
        return (items.last { $0.t <= now } ?? last).i
    }

    /// "si": [{i: image, a: sun altitude, z: azimuth}].
    /// ponytail: estimates the sun from the clock (peak at noon, ±60°) instead of real solar
    /// position for your location; use latitude/longitude if this is visibly off.
    private static func solar(_ p: [String: Any], _ date: Date) -> Int? {
        let hour = dayFraction(date) * 24
        let altitude = 60 * sin(Double.pi * (hour - 6) / 12)
        let morning = hour < 12
        let items = (p["si"] as? [[String: Any]] ?? []).compactMap { d -> (i: Int, score: Double)? in
            guard let i = num(d["i"]), let a = num(d["a"]) else { return nil }
            let z = num(d["z"]) ?? 180
            let sideMismatch = (z < 180) != morning
            return (Int(i), abs(a - altitude) + (sideMismatch ? 30 : 0))
        }
        return items.min { $0.score < $1.score }?.i
    }
}
