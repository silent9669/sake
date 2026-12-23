import AppKit

/// The game's own logo as a Mac-style icon. Wine shows the first icon resource of the running
/// executable in the Dock, so Sake hands this ICO to the launcher, which adds it to its private copy.
enum GameIcon {
    private static let sizes = [256, 128, 64, 48, 32, 16]

    static var file: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Sake/GameIcon.ico")
    }

    /// The square logo named in the game folder's MicrosoftGame.config, largest first.
    static func logo(for exe: URL) -> URL? {
        let folder = exe.deletingLastPathComponent()
        for attribute in ["Square480x480Logo", "Square150x150Logo", "StoreLogo"] {
            guard let value = config(exe, attribute) else { continue }
            let url = folder.appendingPathComponent(value)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    /// The splash picture named in the game folder's MicrosoftGame.config.
    static func splash(for exe: URL) -> URL? {
        guard let value = config(exe, "SplashScreenImage") else { return nil }
        let url = exe.deletingLastPathComponent().appendingPathComponent(value)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// The game's name as its MicrosoftGame.config gives it, for the window title.
    static func displayName(for exe: URL) -> String? {
        guard let name = config(exe, "DefaultDisplayName") else { return nil }
        let decoded = name.replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: .whitespaces)
        return decoded.isEmpty ? nil : decoded
    }

    /// The first value of `attribute` in the game folder's MicrosoftGame.config.
    private static func config(_ exe: URL, _ attribute: String) -> String? {
        let folder = exe.deletingLastPathComponent()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        guard let config = names.first(where: { $0.lowercased() == "microsoftgame.config" }),
              let text = try? String(contentsOf: folder.appendingPathComponent(config), encoding: .utf8),
              let range = text.range(of: "\(attribute)=\"")
        else { return nil }
        let rest = text[range.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        return String(rest[..<end])
    }

    /// Writes the ICO when the logo is newer than the last one. Returns nil when the game has no logo.
    static func prepare(for exe: URL) -> URL? {
        guard let logo = logo(for: exe) else { return nil }
        let fm = FileManager.default
        let logoDate = (try? fm.attributesOfItem(atPath: logo.path)[.modificationDate] as? Date) ?? .distantFuture
        let iconDate = (try? fm.attributesOfItem(atPath: file.path)[.modificationDate] as? Date) ?? .distantPast
        if iconDate > logoDate { return file }
        guard let image = NSImage(contentsOf: logo), let data = ico(from: image) else { return nil }
        try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? data.write(to: file, options: .atomic)) == nil ? nil : file
    }

    /// A rounded square on Apple's icon grid (824 of 1024 with a soft shadow), as straight-alpha BGRA.
    private static func pixels(_ image: NSImage, size: Int) -> [UInt8]? {
        let s = CGFloat(size)
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.interpolationQuality = .high
        let inset = size >= 64 ? s * 100 / 1024 : s * 40 / 1024
        let body = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
        let shape = CGPath(roundedRect: body, cornerWidth: body.width * 0.225, cornerHeight: body.width * 0.225, transform: nil)
        if size >= 64 {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -s * 10 / 1024), blur: s * 20 / 1024,
                          color: CGColor(gray: 0, alpha: 0.35))
            ctx.addPath(shape)
            ctx.setFillColor(CGColor(gray: 0, alpha: 1))
            ctx.fillPath()
            ctx.restoreGState()
        }
        ctx.saveGState()
        ctx.addPath(shape)
        ctx.clip()
        ctx.draw(cg, in: body)
        ctx.restoreGState()
        ctx.addPath(shape)
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.12))
        ctx.setLineWidth(max(1, s / 256))
        ctx.strokePath()
        guard let data = ctx.data else { return nil }
        let rgba = data.bindMemory(to: UInt8.self, capacity: size * size * 4)
        var out = [UInt8](repeating: 0, count: size * size * 4)
        // Bottom-up rows, BGRA, alpha not premultiplied: the layout of a 32-bit icon bitmap.
        for y in 0..<size {
            for x in 0..<size {
                let src = (y * size + x) * 4
                let dst = ((size - 1 - y) * size + x) * 4
                let a = rgba[src + 3]
                func straight(_ c: UInt8) -> UInt8 { a == 0 ? 0 : UInt8(min(255, Int(c) * 255 / Int(a))) }
                out[dst] = straight(rgba[src + 2])
                out[dst + 1] = straight(rgba[src + 1])
                out[dst + 2] = straight(rgba[src])
                out[dst + 3] = a
            }
        }
        return out
    }

    private static func ico(from image: NSImage) -> Data? {
        var images: [Data] = []
        for size in sizes {
            guard let bgra = pixels(image, size: size) else { return nil }
            var bmp = Data()
            func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { bmp.append(contentsOf: $0) } }
            put(UInt32(40)); put(Int32(size)); put(Int32(size * 2)); put(UInt16(1)); put(UInt16(32))
            put(UInt32(0)); put(UInt32(0)); put(Int32(0)); put(Int32(0)); put(UInt32(0)); put(UInt32(0))
            bmp.append(contentsOf: bgra)
            bmp.append(Data(count: (size + 31) / 32 * 4 * size))
            images.append(bmp)
        }
        var out = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { out.append(contentsOf: $0) } }
        put(UInt16(0)); put(UInt16(1)); put(UInt16(images.count))
        var offset = 6 + 16 * images.count
        for (size, bmp) in zip(sizes, images) {
            out.append(UInt8(size % 256)); out.append(UInt8(size % 256)); out.append(0); out.append(0)
            put(UInt16(1)); put(UInt16(32)); put(UInt32(bmp.count)); put(UInt32(offset))
            offset += bmp.count
        }
        images.forEach { out.append($0) }
        return out
    }
}
