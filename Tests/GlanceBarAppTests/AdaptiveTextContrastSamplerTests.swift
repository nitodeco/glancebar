import AppKit
import ImageIO
import Testing
@testable import GlanceBarApp

@MainActor
@Test func wallpaperCacheReusesColorAndInvalidatesChangedInputs() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {
        try? FileManager.default.removeItem(at: url)
    }
    try "first wallpaper".write(to: url, atomically: true, encoding: .utf8)
    let key = try #require(makeWallpaperCacheKey(url: url))
    var cache = WallpaperColorCache()
    var loadCount = 0

    for _ in 0..<3 {
        let color = cache.color(for: key) {
            loadCount += 1

            return .red
        }
        #expect(color == .red)
    }
    #expect(loadCount == 1)

    let changedKeys = try [
        #require(makeWallpaperCacheKey(url: url, statusItemRect: CGRect(x: 30, y: 0, width: 36, height: 24))),
        #require(makeWallpaperCacheKey(url: url, screenFrame: CGRect(x: 0, y: 0, width: 800, height: 600))),
        #require(makeWallpaperCacheKey(url: url, backingScaleFactor: 1)),
        #require(makeWallpaperCacheKey(url: url, displayID: 2)),
        #require(makeWallpaperCacheKey(url: url, appearanceName: NSAppearance.Name.darkAqua.rawValue))
    ]

    for changedKey in changedKeys {
        #expect(changedKey != key)
        _ = cache.color(for: changedKey) {
            loadCount += 1

            return .blue
        }
    }
    #expect(loadCount == 6)

    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000)], ofItemAtPath: url.path)
    let modifiedKey = try #require(makeWallpaperCacheKey(url: url))
    #expect(modifiedKey != key)

    try "replacement wallpaper".write(to: url, atomically: true, encoding: .utf8)
    let replacedKey = try #require(makeWallpaperCacheKey(url: url))
    #expect(replacedKey != modifiedKey)

    cache.reset()
    _ = cache.color(for: replacedKey) {
        loadCount += 1

        return .green
    }
    #expect(loadCount == 7)
}

@MainActor
@Test func wallpaperCacheRetriesFailuresAndUnverifiableFiles() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {
        try? FileManager.default.removeItem(at: url)
    }
    try "wallpaper".write(to: url, atomically: true, encoding: .utf8)
    let key = try #require(makeWallpaperCacheKey(url: url))
    var cache = WallpaperColorCache()
    var loadCount = 0

    for _ in 0..<2 {
        #expect(cache.color(for: key) {
            loadCount += 1

            return nil
        } == nil)
    }
    #expect(loadCount == 2)

    for _ in 0..<2 {
        _ = cache.color(for: nil) {
            loadCount += 1

            return .red
        }
    }
    #expect(loadCount == 4)
    try FileManager.default.removeItem(at: url)
    #expect(makeWallpaperCacheKey(url: url) == nil)
}

private func makeWallpaperCacheKey(
    url: URL,
    statusItemRect: CGRect = CGRect(x: 0, y: 0, width: 36, height: 24),
    screenFrame: CGRect = CGRect(x: 0, y: 0, width: 1_000, height: 800),
    backingScaleFactor: CGFloat = 2,
    displayID: UInt32 = 1,
    appearanceName: String = NSAppearance.Name.aqua.rawValue
) -> WallpaperColorCacheKey? {
    getWallpaperColorCacheKey(
        url: url,
        statusItemRect: statusItemRect,
        screenFrame: screenFrame,
        backingScaleFactor: backingScaleFactor,
        maybeDisplayID: NSNumber(value: displayID),
        appearanceName: appearanceName
    )
}

@Test func thumbnailSamplesTheTopOfTheDisplayedWallpaper() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
    defer {
        try? FileManager.default.removeItem(at: url)
    }
    let context = try #require(CGContext(
        data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ))
    context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
    context.fill(CGRect(x: 0, y: 512, width: 1024, height: 512))
    let image = try #require(context.makeImage())
    let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    try #require(CGImageDestinationFinalize(destination))

    let decoder = WallpaperDecoder()
    let sample = await decoder.sample(
        url: url,
        statusItemRect: CGRect(x: 900, y: 576, width: 36, height: 24),
        screenFrame: CGRect(x: 100, y: 0, width: 1000, height: 600)
    )
    let pixel = try #require(sample)
    #expect(pixel.red > 0.9)
    #expect(pixel.blue < 0.1)
}
