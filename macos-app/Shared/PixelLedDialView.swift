import AppKit
import CoreGraphics
import SwiftUI

/// Native rasterized 64x64 circular pixel LED display ("电子牌").
/// Renders to a crisp 2x Retina CGImage (cached by state) so both the macOS cockpit and WidgetKit
/// timelines stay razor-sharp, fast, and lightweight (<20 KB archive size instead of 3,000 vector nodes).
public struct PixelLedDialView: View {
    public let weeklyPercent: Double?
    public let fiveHourPercent: Double?
    public let tag: String
    public let estimated: Bool
    public let size: CGFloat
    public let interactive: Bool
    public let monochromeGlass: Bool

    @Environment(\.colorScheme) private var colorScheme
    @State private var hoverOffset: CGSize = .zero

    public init(
        weeklyPercent: Double?,
        fiveHourPercent: Double? = nil,
        tag: String = "AGY",
        estimated: Bool = false,
        size: CGFloat = 140,
        interactive: Bool = false,
        monochromeGlass: Bool = false
    ) {
        self.weeklyPercent = weeklyPercent
        self.fiveHourPercent = fiveHourPercent
        self.tag = tag
        self.estimated = estimated
        self.size = size
        self.interactive = interactive
        self.monochromeGlass = monochromeGlass
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        let bezelThickness = max(5.5, size * 0.066)
        let innerSize = max(40, size - bezelThickness * 2.0)

        let ledImage = Self.cachedLedMatrixImage(
            weeklyPercent: weeklyPercent,
            fiveHourPercent: fiveHourPercent,
            tag: tag,
            estimated: estimated,
            pointSize: innerSize,
            monochromeMask: monochromeGlass
        )

        let dialBody: AnyView = {
            if monochromeGlass {
                // macOS Tinted / Clear / Monochrome Liquid Glass widget rendering:
                // Never draw opaque alpha=1.0 background discs (WidgetKit turns opaque fills into solid white masks).
                // Use low-alpha glass bezel rings + an alpha-graded template LED bitmap instead.
                return AnyView(
                    ZStack {
                        Circle()
                            .fill(Color.primary.opacity(0.08))
                            .frame(width: size, height: size)

                        Circle()
                            .stroke(Color.primary.opacity(0.28), lineWidth: max(1.4, size * 0.016))
                            .frame(width: size - 1.5, height: size - 1.5)

                        Circle()
                            .stroke(Color.primary.opacity(0.14), lineWidth: 1.0)
                            .frame(width: innerSize + 2, height: innerSize + 2)

                        if let cgImg = ledImage {
                            Image(decorative: cgImg, scale: 2.0)
                                .renderingMode(.template)
                                .resizable()
                                .interpolation(.high)
                                .foregroundStyle(.primary)
                                .frame(width: innerSize, height: innerSize)
                        }
                    }
                    .frame(width: size, height: size)
                )
            }

            let bezelOuterGrad = LinearGradient(
                colors: isDark
                    ? [Color(red: 0.27, green: 0.28, blue: 0.31), Color(red: 0.11, green: 0.12, blue: 0.14)]
                    : [Color(red: 0.31, green: 0.32, blue: 0.35), Color(red: 0.13, green: 0.14, blue: 0.16)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            let bezelInnerRim = LinearGradient(
                colors: [Color(white: 0.06), Color(white: 0.22)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            return AnyView(
                ZStack {
                    // Grounded studio contact shadow beneath the anodized hardware puck
                    Circle()
                        .fill(Color.black.opacity(isDark ? 0.58 : 0.22))
                        .frame(width: size * 0.90, height: size * 0.90)
                        .blur(radius: size * 0.085)
                        .offset(x: -size * 0.02, y: size * 0.055)

                    // Outer milled anodized titanium housing
                    Circle()
                        .fill(bezelOuterGrad)
                        .frame(width: size, height: size)
                        .overlay(
                            Circle()
                                .stroke(
                                    LinearGradient(
                                        colors: [Color.white.opacity(isDark ? 0.18 : 0.32), Color.black.opacity(0.45)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 1.0
                                )
                        )

                    // Recessed machined bezel step
                    Circle()
                        .fill(bezelInnerRim)
                        .frame(width: size - bezelThickness * 1.12, height: size - bezelThickness * 1.12)

                    // Deep obsidian LED faceplate + crisp rasterized 64x64 dot matrix
                    ZStack {
                        Circle()
                            .fill(Color(red: 0.032, green: 0.036, blue: 0.044))

                        if let cgImg = ledImage {
                            Image(decorative: cgImg, scale: 2.0)
                                .resizable()
                                .interpolation(.high)
                                .frame(width: innerSize, height: innerSize)
                        }

                        // Inner dark vignette rim so the LED board sits physically recessed
                        Circle()
                            .stroke(Color.black.opacity(0.72), lineWidth: max(1.5, size * 0.02))
                    }
                    .frame(width: innerSize, height: innerSize)
                    .clipShape(Circle())
                }
                .frame(width: size, height: size)
            )
        }()

        if interactive {
            dialBody
                .rotation3DEffect(.degrees(Double(hoverOffset.width) * 4.5), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
                .rotation3DEffect(.degrees(Double(-hoverOffset.height) * 4.5), axis: (x: 1, y: 0, z: 0), perspective: 0.55)
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let loc):
                        let nx = max(-1, min(1, (loc.x / max(1, size)) * 2 - 1))
                        let ny = max(-1, min(1, (loc.y / max(1, size)) * 2 - 1))
                        withAnimation(.interactiveSpring(response: 0.25, dampingFraction: 0.78)) {
                            hoverOffset = CGSize(width: nx, height: ny)
                        }
                    case .ended:
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.78)) {
                            hoverOffset = .zero
                        }
                    }
                }
        } else {
            dialBody
        }
    }

    // MARK: - 64x64 Dot-Matrix CGImage Rasterizer + Thread-Safe Cache

    private struct RGB {
        let r: Double
        let g: Double
        let b: Double
        let intensity: Double
    }

    private static let gridSize = 64
    private static let cacheLock = NSLock()
    private static var imageCache: [String: CGImage] = [:]

    private static func cachedLedMatrixImage(
        weeklyPercent: Double?,
        fiveHourPercent: Double?,
        tag: String,
        estimated: Bool,
        pointSize: CGFloat,
        monochromeMask: Bool
    ) -> CGImage? {
        let wBucket = weeklyPercent.map { Int(round(min(100, max(0, $0)))) } ?? -1
        let fBucket = fiveHourPercent.map { Int(round(min(100, max(0, $0)))) } ?? -1
        let cleanTag = formatLedTag(tag)
        let pxSize = max(96, min(400, Int(round(pointSize * 2.0))))
        let key = "\(wBucket)|\(fBucket)|\(cleanTag)|\(estimated ? 1 : 0)|\(pxSize)|\(monochromeMask ? 1 : 0)"

        if let hit = cacheLock.withLock({ imageCache[key] }) {
            return hit
        }

        guard let img = rasterizeLedMatrix(
            weeklyPercent: weeklyPercent,
            fiveHourPercent: fiveHourPercent,
            cleanTag: cleanTag,
            estimated: estimated,
            pixelSize: pxSize,
            monochromeMask: monochromeMask
        ) else {
            return nil
        }

        cacheLock.withLock {
            if imageCache.count > 48 {
                imageCache.removeAll(keepingCapacity: true)
            }
            imageCache[key] = img
        }
        return img
    }

    private static func rasterizeLedMatrix(
        weeklyPercent: Double?,
        fiveHourPercent: Double?,
        cleanTag: String,
        estimated: Bool,
        pixelSize: Int,
        monochromeMask: Bool
    ) -> CGImage? {
        // 2x oversampled render -> high-quality bicubic downsample removes 100% of 64x64 grid moire
        let hiSize = min(768, max(256, pixelSize * 2))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: hiSize,
            height: hiSize,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        // Flip to top-left origin so glyph coordinates match SwiftUI Canvas 1:1
        ctx.translateBy(x: 0, y: CGFloat(hiSize))
        ctx.scaleBy(x: 1, y: -1)
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)

        let N = gridSize
        let sizeF = CGFloat(hiSize)
        let pad = sizeF * 0.03
        let usable = sizeF - pad * 2
        let step = usable / CGFloat(N)
        let center = Double(N) * 0.5
        let discRadius = 30.6

        var pixels = [RGB?](repeating: nil, count: N * N)

        let weeklyFrac = weeklyPercent.map { min(1.0, max(0.0, $0 / 100.0)) }
        let fiveFrac = fiveHourPercent.map { min(1.0, max(0.0, $0 / 100.0)) }

        let weeklyLed: RGB = {
            if monochromeMask {
                return RGB(r: 1.0, g: 1.0, b: 1.0, intensity: weeklyPercent == nil ? 0.22 : 1.0)
            }
            guard let pct = weeklyPercent else {
                return RGB(r: 0.25, g: 0.28, b: 0.34, intensity: 0.35)
            }
            if pct <= 15 { return RGB(r: 0.97, g: 0.30, b: 0.27, intensity: 1.0) }
            if pct <= 40 { return RGB(r: 0.99, g: 0.72, b: 0.12, intensity: 1.0) }
            return RGB(r: 0.28, g: 0.56, b: 1.00, intensity: 1.0)
        }()

        let fiveLed: RGB = {
            if monochromeMask {
                return RGB(r: 1.0, g: 1.0, b: 1.0, intensity: fiveHourPercent == nil ? 0.16 : 0.66)
            }
            guard let pct = fiveHourPercent else {
                return RGB(r: 0.25, g: 0.28, b: 0.34, intensity: 0.3)
            }
            if pct <= 15 { return RGB(r: 0.97, g: 0.32, b: 0.28, intensity: 0.95) }
            if pct <= 40 { return RGB(r: 0.99, g: 0.75, b: 0.20, intensity: 0.92) }
            return RGB(r: 0.85, g: 0.89, b: 0.96, intensity: 0.86)
        }()

        let trackDot = monochromeMask
            ? RGB(r: 1.0, g: 1.0, b: 1.0, intensity: 0.20)
            : RGB(r: 0.14, g: 0.16, b: 0.20, intensity: 0.45)
        let innerTrackDot = monochromeMask
            ? RGB(r: 1.0, g: 1.0, b: 1.0, intensity: 0.14)
            : RGB(r: 0.12, g: 0.14, b: 0.18, intensity: 0.36)

        for y in 0..<N {
            for x in 0..<N {
                let dx = Double(x) + 0.5 - center
                let dy = Double(y) + 0.5 - center
                let r = sqrt(dx * dx + dy * dy)
                if r > discRadius { continue }

                var angle = atan2(dx, -dy)
                if angle < 0 { angle += .pi * 2.0 }
                let normAngle = angle / (.pi * 2.0)

                if r >= 25.0 && r <= 29.2 {
                    if let wf = weeklyFrac, wf > 0 && normAngle <= wf {
                        pixels[y * N + x] = weeklyLed
                    } else {
                        pixels[y * N + x] = trackDot
                    }
                } else if r >= 21.1 && r <= 22.5 {
                    if let ff = fiveFrac {
                        if ff > 0 && normAngle <= ff {
                            pixels[y * N + x] = fiveLed
                        } else {
                            pixels[y * N + x] = innerTrackDot
                        }
                    }
                }
            }
        }

        let valueStr: String = {
            guard let pct = weeklyPercent else { return "--" }
            let rounded = Int(round(min(100, max(0, pct))))
            return "\(rounded)%"
        }()
        let useCompact = valueStr.count >= 4
        let mainInk = RGB(r: 0.95, g: 0.97, b: 1.00, intensity: 1.0)
        let subInk = monochromeMask
            ? RGB(r: 1.0, g: 1.0, b: 1.0, intensity: 0.58)
            : (estimated
                ? RGB(r: 0.45, g: 0.69, b: 1.00, intensity: 0.95)
                : RGB(r: 0.62, g: 0.67, b: 0.74, intensity: 0.85))
        let wkInk = monochromeMask
            ? RGB(r: 1.0, g: 1.0, b: 1.0, intensity: 0.52)
            : RGB(r: 0.62, g: 0.67, b: 0.74, intensity: 0.80)

        let putPixel: (Int, Int, RGB) -> Void = { px, py, col in
            guard px >= 0 && px < N && py >= 0 && py < N else { return }
            pixels[py * N + px] = col
        }

        drawGlyphString("WK", cx: 32, topY: 16, table: microGlyphs, color: wkInk, gap: 1, put: putPixel)
        if useCompact {
            drawGlyphString(valueStr, cx: 32, topY: 26, table: compactBigGlyphs, color: mainInk, gap: 1, put: putPixel)
        } else {
            drawGlyphString(valueStr, cx: 32, topY: 24, table: bigGlyphs, color: mainInk, gap: 1, put: putPixel)
        }
        if !cleanTag.isEmpty {
            drawGlyphString(cleanTag, cx: 32, topY: 39, table: microGlyphs, color: subInk, gap: 1, put: putPixel)
        }

        let dotDiameter = step * 0.78
        let dotOffset = (step - dotDiameter) * 0.5
        let coreDiameter = step * 0.42
        let coreOffset = (step - coreDiameter) * 0.5
        let haloDia = step * 1.18
        let haloOff = (step - haloDia) * 0.5

        for y in 0..<N {
            for x in 0..<N {
                let dx = Double(x) + 0.5 - center
                let dy = Double(y) + 0.5 - center
                if dx * dx + dy * dy > discRadius * discRadius { continue }

                let cellX = pad + CGFloat(x) * step
                let cellY = pad + CGFloat(y) * step

                if let led = pixels[y * N + x] {
                    if monochromeMask {
                        // Alpha-only template mask: intensity drives opacity directly, background stays alpha=0.
                        ctx.setFillColor(red: 1.0, green: 1.0, blue: 1.0, alpha: min(1.0, max(0.12, led.intensity)))
                        ctx.fillEllipse(in: CGRect(x: cellX + dotOffset, y: cellY + dotOffset, width: dotDiameter, height: dotDiameter))
                    } else {
                        if led.intensity >= 0.8 {
                            ctx.setFillColor(red: led.r, green: led.g, blue: led.b, alpha: 0.22 * led.intensity)
                            ctx.fillEllipse(in: CGRect(x: cellX + haloOff, y: cellY + haloOff, width: haloDia, height: haloDia))
                        }
                        ctx.setFillColor(red: led.r, green: led.g, blue: led.b, alpha: min(1.0, 0.35 + 0.65 * led.intensity))
                        ctx.fillEllipse(in: CGRect(x: cellX + dotOffset, y: cellY + dotOffset, width: dotDiameter, height: dotDiameter))
                        if led.intensity >= 0.85 {
                            ctx.setFillColor(
                                red: min(1.0, led.r + 0.32),
                                green: min(1.0, led.g + 0.32),
                                blue: min(1.0, led.b + 0.32),
                                alpha: 0.75
                            )
                            ctx.fillEllipse(in: CGRect(x: cellX + coreOffset, y: cellY + coreOffset, width: coreDiameter, height: coreDiameter))
                        }
                    }
                } else if !monochromeMask {
                    // Subtle low-contrast unlit dot floor prevents moire interference at small widget sizes
                    ctx.setFillColor(red: 0.062, green: 0.069, blue: 0.082, alpha: 1.0)
                    ctx.fillEllipse(in: CGRect(x: cellX + dotOffset, y: cellY + dotOffset, width: dotDiameter, height: dotDiameter))
                }
            }
        }

        guard let hiImage = ctx.makeImage() else { return nil }
        guard let outCtx = CGContext(
            data: nil,
            width: pixelSize,
            height: pixelSize,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return hiImage
        }
        outCtx.interpolationQuality = .high
        outCtx.draw(hiImage, in: CGRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
        return outCtx.makeImage() ?? hiImage
    }

    // MARK: - Hand-aligned Bitmap Fonts (1:1 port of agy-plugin/stage-src/pixel-font.mjs)

    private static let bigGlyphs: [Character: [String]] = [
        "0": [".#####.", "##...##", "##...##", "##..###", "##.###.", "###.##.", "##..##.", "##...##", "##...##", "##...##", ".#####."],
        "1": ["...##..", "..###..", ".####..", "...##..", "...##..", "...##..", "...##..", "...##..", "...##..", "...##..", ".######"],
        "2": [".#####.", "##...##", ".....##", ".....##", "....##.", "...##..", "..##...", ".##....", "##.....", "##...##", "#######"],
        "3": [".#####.", "##...##", ".....##", ".....##", "..####.", ".....##", ".....##", ".....##", ".....##", "##...##", ".#####."],
        "4": ["....##.", "...###.", "..####.", ".##.##.", "##..##.", "##..##.", "#######", "....##.", "....##.", "....##.", "....##."],
        "5": ["#######", "##.....", "##.....", "##.....", "######.", ".....##", ".....##", ".....##", ".....##", "##...##", ".#####."],
        "6": [".#####.", "##...##", "##.....", "##.....", "######.", "##...##", "##...##", "##...##", "##...##", "##...##", ".#####."],
        "7": ["#######", "##...##", ".....##", "....##.", "....##.", "...##..", "..##...", "..##...", "..##...", "..##...", "..##..."],
        "8": [".#####.", "##...##", "##...##", "##...##", ".#####.", "##...##", "##...##", "##...##", "##...##", "##...##", ".#####."],
        "9": [".#####.", "##...##", "##...##", "##...##", ".######", ".....##", ".....##", ".....##", ".....##", "##...##", ".#####."],
        "-": [".......", ".......", ".......", ".......", ".......", ".#####.", ".#####.", ".......", ".......", ".......", "......."],
        "%": [".......", ".......", "##...#.", "##..#..", "...#...", "..#....", ".#...##", "#....##", ".......", ".......", "......."],
    ]

    private static let compactBigGlyphs: [Character: [String]] = [
        "0": [".###.", "##.##", "##.##", "##.##", "##.##", "##.##", "##.##", "##.##", ".###."],
        "1": ["..##.", ".###.", "..##.", "..##.", "..##.", "..##.", "..##.", "..##.", ".####"],
        "%": [".....", "##..#", "##.#.", "..#..", ".#.##", "#..##", ".....", ".....", "....."],
    ]

    private static let microGlyphs: [Character: [String]] = [
        "A": [".#.", "#.#", "###", "#.#", "#.#"],
        "B": ["##.", "#.#", "##.", "#.#", "##."],
        "C": [".##", "#..", "#..", "#..", ".##"],
        "D": ["##.", "#.#", "#.#", "#.#", "##."],
        "E": ["###", "#..", "##.", "#..", "###"],
        "F": ["###", "#..", "##.", "#..", "#.."],
        "G": [".##", "#..", "#.#", "#.#", ".##"],
        "H": ["#.#", "#.#", "###", "#.#", "#.#"],
        "I": ["###", ".#.", ".#.", ".#.", "###"],
        "J": ["..#", "..#", "..#", "#.#", ".#."],
        "K": ["#.#", "#.#", "##.", "#.#", "#.#"],
        "L": ["#..", "#..", "#..", "#..", "###"],
        "M": ["#...#", "##.##", "#.#.#", "#...#", "#...#"],
        "N": ["###", "#.#", "#.#", "#.#", "#.#"],
        "O": [".#.", "#.#", "#.#", "#.#", ".#."],
        "P": ["##.", "#.#", "##.", "#..", "#.."],
        "Q": [".#.", "#.#", "#.#", ".##", "..#"],
        "R": ["##.", "#.#", "##.", "#.#", "#.#"],
        "S": [".##", "#..", ".#.", "..#", "##."],
        "T": ["###", ".#.", ".#.", ".#.", ".#."],
        "U": ["#.#", "#.#", "#.#", "#.#", "###"],
        "V": ["#.#", "#.#", "#.#", "#.#", ".#."],
        "W": ["#...#", "#...#", "#.#.#", "##.##", "#...#"],
        "X": ["#.#", "#.#", ".#.", "#.#", "#.#"],
        "Y": ["#.#", "#.#", ".#.", ".#.", ".#."],
        "Z": ["###", "..#", ".#.", "#..", "###"],
        "0": ["###", "#.#", "#.#", "#.#", "###"],
        "1": [".#.", "##.", ".#.", ".#.", "###"],
        "2": ["##.", "..#", ".#.", "#..", "###"],
        "3": ["##.", "..#", ".#.", "..#", "##."],
        "4": ["#.#", "#.#", "###", "..#", "..#"],
        "5": ["###", "#..", "##.", "..#", "##."],
        "6": [".##", "#..", "###", "#.#", "###"],
        "7": ["###", "..#", ".#.", ".#.", ".#."],
        "8": ["###", "#.#", "###", "#.#", "###"],
        "9": ["###", "#.#", "###", "..#", "##."],
        "-": ["...", "...", "###", "...", "..."],
        ".": [".", ".", ".", ".", "#"],
        " ": ["..", "..", "..", "..", ".."],
    ]

    private static func formatLedTag(_ raw: String) -> String {
        let filtered = raw.uppercased().filter { microGlyphs[$0] != nil }
        let trimmed = filtered.trimmingCharacters(in: .whitespaces)
        if trimmed.count >= 2 { return String(trimmed.prefix(7)) }
        return trimmed.isEmpty ? "DECK" : trimmed
    }

    private static func drawGlyphString(
        _ text: String,
        cx: Int,
        topY: Int,
        table: [Character: [String]],
        color: RGB,
        gap: Int,
        put: (Int, Int, RGB) -> Void
    ) {
        let chars = Array(text)
        var totalW = 0
        for (i, ch) in chars.enumerated() {
            let g = table[ch] ?? table[" "] ?? [".."]
            totalW += g[0].count
            if i < chars.count - 1 { totalW += gap }
        }
        var cursorX = cx - totalW / 2
        for ch in chars {
            let g = table[ch] ?? table[" "] ?? [".."]
            for (gy, row) in g.enumerated() {
                for (gx, px) in row.enumerated() where px == "#" {
                    put(cursorX + gx, topY + gy, color)
                }
            }
            cursorX += g[0].count + gap
        }
    }
}
