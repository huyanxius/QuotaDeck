import SwiftUI

/// Native CoreGraphics/SwiftUI recreation of Quota Deck's signature 64x64 circular pixel LED display ("电子牌").
/// Renders a milled anodized studio bezel, recessed obsidian glass face, true 64x64 circular dot-matrix LED cells
/// with outer weekly ring, inner 5h ring, hand-aligned 7x11 / 5x9 / 3x5 pixel bitmap numerals, and subtle studio Fresnel.
public struct PixelLedDialView: View {
    public let weeklyPercent: Double?
    public let fiveHourPercent: Double?
    public let tag: String
    public let estimated: Bool
    public let size: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    public init(
        weeklyPercent: Double?,
        fiveHourPercent: Double? = nil,
        tag: String = "AGY",
        estimated: Bool = false,
        size: CGFloat = 148
    ) {
        self.weeklyPercent = weeklyPercent
        self.fiveHourPercent = fiveHourPercent
        self.tag = tag
        self.estimated = estimated
        self.size = size
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        // Machined anodized dark-titanium bezel in BOTH light & dark modes (matches AGY WebGL stage puck)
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

        let bezelThickness = max(5.5, size * 0.066)

        ZStack {
            // Grounded studio contact shadow beneath the anodized hardware puck
            Circle()
                .fill(Color.black.opacity(isDark ? 0.62 : 0.24))
                .frame(width: size * 0.90, height: size * 0.90)
                .blur(radius: size * 0.09)
                .offset(x: -size * 0.025, y: size * 0.06)

            // Outer milled anodized titanium housing
            Circle()
                .fill(bezelOuterGrad)
                .frame(width: size, height: size)
                .overlay(
                    Circle()
                        .stroke(
                            LinearGradient(
                                colors: [Color.white.opacity(isDark ? 0.18 : 0.34), Color.black.opacity(0.45)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.0
                        )
                )

            // Recessed machined step
            Circle()
                .fill(bezelInnerRim)
                .frame(width: size - bezelThickness * 1.12, height: size - bezelThickness * 1.12)

            // Deep obsidian LED faceplate + 64x64 dot matrix
            ZStack {
                Circle()
                    .fill(Color(red: 0.032, green: 0.036, blue: 0.044))

                Canvas(opaque: false, rendersAsynchronously: false) { ctx, canvasSize in
                    Self.drawLedMatrix(
                        in: &ctx,
                        canvasSize: canvasSize,
                        weeklyPercent: weeklyPercent,
                        fiveHourPercent: fiveHourPercent,
                        tag: tag,
                        estimated: estimated
                    )
                }

                // Subtle curved studio glass Fresnel sheen across top-left face
                Circle()
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(isDark ? 0.075 : 0.10), location: 0.0),
                                .init(color: Color.white.opacity(0.022), location: 0.34),
                                .init(color: Color.clear, location: 0.56),
                                .init(color: Color.white.opacity(0.028), location: 1.0),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                // Inner dark vignette rim so the glass sits physically recessed
                Circle()
                    .stroke(Color.black.opacity(0.72), lineWidth: max(1.5, size * 0.02))
            }
            .frame(width: size - bezelThickness * 2.0, height: size - bezelThickness * 2.0)
            .clipShape(Circle())
        }
        .frame(width: size, height: size)
    }

    // MARK: - 64x64 Dot-Matrix Rasterizer (matches agy-plugin/stage-src/pixel-font.mjs & led-shader.mjs)

    private struct RGB {
        let r: Double
        let g: Double
        let b: Double
        let intensity: Double
    }

    private static let gridSize = 64

    private static func drawLedMatrix(
        in ctx: inout GraphicsContext,
        canvasSize: CGSize,
        weeklyPercent: Double?,
        fiveHourPercent: Double?,
        tag: String,
        estimated: Bool
    ) {
        let N = gridSize
        let pad = canvasSize.width * 0.03
        let usable = canvasSize.width - pad * 2
        let step = usable / CGFloat(N)
        let center = Double(N) * 0.5
        let discRadius = 30.6

        // 1. Build 64x64 pixel color buffer
        var pixels = [RGB?](repeating: nil, count: N * N)

        let weeklyFrac = weeklyPercent.map { min(1.0, max(0.0, $0 / 100.0)) }
        let fiveFrac = fiveHourPercent.map { min(1.0, max(0.0, $0 / 100.0)) }

        let weeklyLed: RGB = {
            guard let pct = weeklyPercent else {
                return RGB(r: 0.25, g: 0.28, b: 0.34, intensity: 0.35)
            }
            if pct <= 15 { return RGB(r: 0.97, g: 0.30, b: 0.27, intensity: 1.0) } // Google Red LED
            if pct <= 40 { return RGB(r: 0.99, g: 0.72, b: 0.12, intensity: 1.0) } // Google Amber LED
            return RGB(r: 0.28, g: 0.56, b: 1.00, intensity: 1.0)                // Google Blue LED
        }()

        let fiveLed: RGB = {
            guard let pct = fiveHourPercent else {
                return RGB(r: 0.25, g: 0.28, b: 0.34, intensity: 0.3)
            }
            if pct <= 15 { return RGB(r: 0.97, g: 0.32, b: 0.28, intensity: 0.95) }
            if pct <= 40 { return RGB(r: 0.99, g: 0.75, b: 0.20, intensity: 0.92) }
            return RGB(r: 0.85, g: 0.89, b: 0.96, intensity: 0.86)
        }()

        let trackDot = RGB(r: 0.14, g: 0.16, b: 0.20, intensity: 0.45)

        // Outer weekly ring (r = 25.0 ... 29.2) & inner 5h ring (r = 21.1 ... 22.6)
        for y in 0..<N {
            for x in 0..<N {
                let dx = Double(x) + 0.5 - center
                let dy = Double(y) + 0.5 - center
                let r = sqrt(dx * dx + dy * dy)
                if r > discRadius { continue }

                // Angle clockwise from 12 o'clock (0 .. 1)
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
                            pixels[y * N + x] = RGB(r: 0.12, g: 0.14, b: 0.18, intensity: 0.36)
                        }
                    }
                }
            }
        }

        // 2. Rasterize crisp bitmap percentage inside center
        let valueStr: String = {
            guard let pct = weeklyPercent else { return "--" }
            let rounded = Int(round(min(100, max(0, pct))))
            return "\(rounded)%"
        }()
        let useCompact = valueStr.count >= 4 // "100%"
        let mainInk = RGB(r: 0.95, g: 0.97, b: 1.00, intensity: 1.0)
        let subInk = estimated
            ? RGB(r: 0.45, g: 0.69, b: 1.00, intensity: 0.95)
            : RGB(r: 0.62, g: 0.67, b: 0.74, intensity: 0.85)

        let putPixel: (Int, Int, RGB) -> Void = { px, py, col in
            guard px >= 0 && px < N && py >= 0 && py < N else { return }
            pixels[py * N + px] = col
        }

        let wkInk = RGB(r: 0.62, g: 0.67, b: 0.74, intensity: 0.80)
        drawGlyphString("WK", cx: 32, topY: 16, table: microGlyphs, color: wkInk, gap: 1, put: putPixel)

        if useCompact {
            drawGlyphString(valueStr, cx: 32, topY: 26, table: compactBigGlyphs, color: mainInk, gap: 1, put: putPixel)
        } else {
            drawGlyphString(valueStr, cx: 32, topY: 24, table: bigGlyphs, color: mainInk, gap: 1, put: putPixel)
        }

        let cleanTag = formatLedTag(tag)
        if !cleanTag.isEmpty {
            drawGlyphString(cleanTag, cx: 32, topY: 39, table: microGlyphs, color: subInk, gap: 1, put: putPixel)
        }

        // 3. Render every cell inside circular disc as a physical LED lens dot (off lens + lit core + subtle halo)
        let offDotColor = Color(red: 0.085, green: 0.095, blue: 0.115)
        let dotDiameter = step * 0.78
        let dotOffset = (step - dotDiameter) * 0.5
        let coreDiameter = step * 0.42
        let coreOffset = (step - coreDiameter) * 0.5

        for y in 0..<N {
            for x in 0..<N {
                let dx = Double(x) + 0.5 - center
                let dy = Double(y) + 0.5 - center
                if dx * dx + dy * dy > discRadius * discRadius { continue }

                let cellX = pad + CGFloat(x) * step
                let cellY = pad + CGFloat(y) * step

                if let led = pixels[y * N + x] {
                    // Subtle colored lens halo on bright LEDs
                    if led.intensity >= 0.8 {
                        let haloDia = step * 1.18
                        let haloOff = (step - haloDia) * 0.5
                        let haloRect = CGRect(x: cellX + haloOff, y: cellY + haloOff, width: haloDia, height: haloDia)
                        ctx.fill(
                            Path(ellipseIn: haloRect),
                            with: .color(Color(red: led.r, green: led.g, blue: led.b).opacity(0.24 * led.intensity))
                        )
                    }

                    // Main LED lens dot
                    let dotRect = CGRect(x: cellX + dotOffset, y: cellY + dotOffset, width: dotDiameter, height: dotDiameter)
                    ctx.fill(
                        Path(ellipseIn: dotRect),
                        with: .color(Color(red: led.r, green: led.g, blue: led.b).opacity(min(1.0, 0.35 + 0.65 * led.intensity)))
                    )

                    // Overexposed hot core on lit LEDs (matches led-shader.mjs specular core)
                    if led.intensity >= 0.85 {
                        let coreRect = CGRect(x: cellX + coreOffset, y: cellY + coreOffset, width: coreDiameter, height: coreDiameter)
                        let hotR = min(1.0, led.r + 0.32)
                        let hotG = min(1.0, led.g + 0.32)
                        let hotB = min(1.0, led.b + 0.32)
                        ctx.fill(
                            Path(ellipseIn: coreRect),
                            with: .color(Color(red: hotR, green: hotG, blue: hotB).opacity(0.75))
                        )
                    }
                } else {
                    // Unlit recessed physical LED dome
                    let dotRect = CGRect(x: cellX + dotOffset, y: cellY + dotOffset, width: dotDiameter, height: dotDiameter)
                    ctx.fill(Path(ellipseIn: dotRect), with: .color(offDotColor))
                }
            }
        }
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
