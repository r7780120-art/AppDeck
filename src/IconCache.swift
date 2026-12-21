import AppKit
import CryptoKit
import Foundation

final class IconCache {
    static let shared = IconCache()

    private let memoryCache = NSCache<NSString, NSImage>()
    private let fileManager = FileManager.default
    private let cacheDirectory: URL
    private let queue = DispatchQueue(label: "com.local.AppDeck.IconCache", qos: .userInitiated)
    private var vectorCache: [String: [UInt8]] = [:]
    private let vectorLock = NSLock()

    private init() {
        memoryCache.countLimit = 400
        let cachesURL = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        cacheDirectory = cachesURL.appendingPathComponent("AppDeck/icons", isDirectory: true)
        try? fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    private func cacheKey(for item: AppItem) -> String {
        let timestamp = Int(item.modificationDate.timeIntervalSince1970)
        let raw = "\(item.id)|\(item.path)|\(timestamp)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func cacheFileURL(for key: String) -> URL {
        cacheDirectory.appendingPathComponent("\(key).png")
    }

    func cachedIcon(for item: AppItem) -> NSImage? {
        let key = cacheKey(for: item) as NSString
        if let memImage = memoryCache.object(forKey: key) {
            return memImage
        }
        let diskURL = cacheFileURL(for: key as String)
        if fileManager.fileExists(atPath: diskURL.path),
           let diskImage = NSImage(contentsOf: diskURL) {
            diskImage.size = NSSize(width: 128, height: 128)
            memoryCache.setObject(diskImage, forKey: key)
            return diskImage
        }
        return nil
    }

    func loadIcon(for item: AppItem, completion: @escaping (NSImage) -> Void) {
        let key = cacheKey(for: item)
        if let memImage = memoryCache.object(forKey: key as NSString) {
            completion(memImage)
            return
        }

        queue.async { [weak self] in
            guard let self else { return }
            let diskURL = self.cacheFileURL(for: key)

            if self.fileManager.fileExists(atPath: diskURL.path),
               let diskImage = NSImage(contentsOf: diskURL) {
                diskImage.size = NSSize(width: 128, height: 128)
                self.memoryCache.setObject(diskImage, forKey: key as NSString)
                DispatchQueue.main.async {
                    completion(diskImage)
                }
                return
            }

            let workspaceIcon = NSWorkspace.shared.icon(forFile: item.path)
            let rendered = self.renderIcon(workspaceIcon, size: NSSize(width: 128, height: 128))
            self.memoryCache.setObject(rendered, forKey: key as NSString)
            self.savePNG(rendered, to: diskURL)

            DispatchQueue.main.async {
                completion(rendered)
            }
        }
    }

    /// Computes a 16x16 RGBA vector for perceptual similarity comparison.
    func iconVector(for item: AppItem) -> [UInt8]? {
        let key = cacheKey(for: item)
        vectorLock.lock()
        if let cached = vectorCache[key] {
            vectorLock.unlock()
            return cached.isEmpty ? nil : cached
        }
        vectorLock.unlock()

        let image: NSImage
        if let existing = cachedIcon(for: item) {
            image = existing
        } else {
            let workspaceIcon = NSWorkspace.shared.icon(forFile: item.path)
            let rendered = renderIcon(workspaceIcon, size: NSSize(width: 128, height: 128))
            memoryCache.setObject(rendered, forKey: key as NSString)
            savePNG(rendered, to: cacheFileURL(for: key))
            image = rendered
        }

        var proposedRect = NSRect(origin: .zero, size: NSSize(width: 128, height: 128))
        guard let cgSource = image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil) else {
            return nil
        }

        let srcSize = 128
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var srcBytes = [UInt8](repeating: 0, count: srcSize * srcSize * 4)
        guard let srcCtx = CGContext(
            data: &srcBytes,
            width: srcSize,
            height: srcSize,
            bitsPerComponent: 8,
            bytesPerRow: srcSize * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        srcCtx.interpolationQuality = .high
        srcCtx.draw(cgSource, in: CGRect(x: 0, y: 0, width: srcSize, height: srcSize))

        // Find opaque content bounding box (alpha > 128) so padding/drop-shadows don't break alignment
        var cropRect = CGRect(x: 0, y: 0, width: srcSize, height: srcSize)
        var minX = srcSize
        var minY = srcSize
        var maxX = -1
        var maxY = -1
        for y in 0..<srcSize {
            for x in 0..<srcSize {
                let a = srcBytes[(y * srcSize + x) * 4 + 3]
                if a > 128 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }
        if maxX - minX >= 16 && maxY - minY >= 16 {
            cropRect = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        }

        let croppedCG = srcCtx.makeImage()?.cropping(to: cropRect) ?? cgSource

        let px = 16
        var vec = [UInt8](repeating: 0, count: px * px * 4)
        guard let dstCtx = CGContext(
            data: &vec,
            width: px,
            height: px,
            bitsPerComponent: 8,
            bytesPerRow: px * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        dstCtx.interpolationQuality = .medium
        dstCtx.draw(croppedCG, in: CGRect(x: 0, y: 0, width: px, height: px))

        var nonZeroAlpha = 0
        for i in 0..<(px * px) {
            if vec[i * 4 + 3] > 16 { nonZeroAlpha += 1 }
        }

        if nonZeroAlpha < 8 {
            vectorLock.lock()
            vectorCache[key] = []
            vectorLock.unlock()
            return nil
        }

        vectorLock.lock()
        vectorCache[key] = vec
        vectorLock.unlock()
        return vec
    }

    static func areIconsVisuallySame(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count, !a.isEmpty else { return false }
        let pixelCount = a.count / 4
        var activePixels = 0
        var bothOpaquePixels = 0
        var totalRGBDiff = 0
        var differingPixels = 0

        for i in 0..<pixelCount {
            let o = i * 4
            let alphaA = a[o + 3]
            let alphaB = b[o + 3]
            if alphaA <= 20 && alphaB <= 20 {
                continue
            }
            activePixels += 1
            if alphaA > 100 && alphaB > 100 {
                bothOpaquePixels += 1
                let dr = abs(Int(a[o]) - Int(b[o]))
                let dg = abs(Int(a[o + 1]) - Int(b[o + 1]))
                let db = abs(Int(a[o + 2]) - Int(b[o + 2]))
                totalRGBDiff += dr + dg + db
                if max(max(dr, dg), db) > 12 {
                    differingPixels += 1
                }
            }
        }

        guard activePixels >= 32, bothOpaquePixels >= 32 else { return false }
        let overlapRatio = Double(bothOpaquePixels) / Double(activePixels)
        guard overlapRatio >= 0.85 else { return false }
        let mad = Double(totalRGBDiff) / Double(bothOpaquePixels * 3)
        let diffRatio = Double(differingPixels) / Double(bothOpaquePixels)
        return mad <= 3.0 && diffRatio <= 0.05
    }

    func clearCache() {
        memoryCache.removeAllObjects()
        vectorLock.lock()
        vectorCache.removeAll()
        vectorLock.unlock()
        try? fileManager.removeItem(at: cacheDirectory)
        try? fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    func cacheStats() -> (fileCount: Int, totalBytes: Int64) {
        guard let files = try? fileManager.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: .skipsHiddenFiles
        ) else {
            return (0, 0)
        }
        var total: Int64 = 0
        for file in files {
            if let values = try? file.resourceValues(forKeys: [.fileSizeKey]),
               let size = values.fileSize {
                total += Int64(size)
            }
        }
        return (files.count, total)
    }

    private func renderIcon(_ image: NSImage, size: NSSize) -> NSImage {
        let target = NSImage(size: size)
        target.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(
            in: NSRect(origin: .zero, size: size),
            from: NSRect(origin: .zero, size: image.size),
            operation: .copy,
            fraction: 1.0
        )
        target.unlockFocus()
        return target
    }

    private func savePNG(_ image: NSImage, to url: URL) {
        guard let tiffData = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData),
              let pngData = bitmap.representation(using: .png, properties: [:]) else {
            return
        }
        try? pngData.write(to: url, options: .atomic)
    }
}
