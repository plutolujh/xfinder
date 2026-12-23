import AppKit
import QuartzCore
import SwiftUI

@MainActor
struct AmbientEffectOverlay: NSViewRepresentable {
    let particle: SeasonalParticleKind
    let enabled: Bool
    let appearance: AppAppearanceMode

    func makeNSView(context: Context) -> AmbientParticleNSView {
        let view = AmbientParticleNSView()
        view.configure(particle: particle, enabled: enabled, appearance: appearance)
        return view
    }

    func updateNSView(_ nsView: AmbientParticleNSView, context: Context) {
        nsView.configure(particle: particle, enabled: enabled, appearance: appearance)
    }
}

@MainActor
final class AmbientParticleNSView: NSView {
    private let emitter = CAEmitterLayer()
    private var currentParticle: SeasonalParticleKind = .none
    private var currentIsDark: Bool?
    private var effectsEnabled = true
    private var observers: [NSObjectProtocol] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        emitter.masksToBounds = true
        emitter.renderMode = .unordered
        layer?.addSublayer(emitter)
        installPowerObservers()
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    // 100% click-through so particles never intercept file selection or dragging
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        emitter.frame = bounds
        if currentParticle == .firefly {
            emitter.emitterPosition = CGPoint(x: bounds.midX, y: 12)
            emitter.emitterSize = CGSize(width: max(1, bounds.width), height: 1)
        } else {
            emitter.emitterPosition = CGPoint(x: bounds.midX, y: bounds.height + 6)
            emitter.emitterSize = CGSize(width: max(1, bounds.width), height: 1)
        }
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        rebuildCellsIfAppearanceChanged()
        updatePlaybackState()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        rebuildCellsIfAppearanceChanged()
    }

    private func resolvedIsDark(override appearance: AppAppearanceMode? = nil) -> Bool {
        if let appearance {
            switch appearance {
            case .dark: return true
            case .light: return false
            case .system: break
            }
        }
        return effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private func rebuildCellsIfAppearanceChanged(override appearance: AppAppearanceMode? = nil) {
        let isDark = resolvedIsDark(override: appearance)
        guard currentIsDark != isDark else { return }
        currentIsDark = isDark
        emitter.emitterCells = Self.makeCells(for: currentParticle, isDark: isDark)
    }

    func configure(particle: SeasonalParticleKind, enabled: Bool, appearance: AppAppearanceMode) {
        let isDark = resolvedIsDark(override: appearance)
        let needsRebuild = (currentParticle != particle) || (currentIsDark != isDark)
        currentParticle = particle
        currentIsDark = isDark
        effectsEnabled = enabled

        if needsRebuild {
            emitter.emitterShape = .line
            emitter.emitterCells = Self.makeCells(for: particle, isDark: isDark)
            needsLayout = true
        }
        updatePlaybackState()
    }

    private func installPowerObservers() {
        let nc = NotificationCenter.default
        let wnc = NSWorkspace.shared.notificationCenter
        let trigger: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updatePlaybackState()
            }
        }
        observers.append(nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main, using: trigger))
        observers.append(nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main, using: trigger))
        observers.append(nc.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main, using: trigger))
        observers.append(nc.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main, using: trigger))
        observers.append(wnc.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main, using: trigger))
    }

    private func updatePlaybackState() {
        let isVisible = window?.occlusionState.contains(.visible) ?? true
        let isAppActive = NSApp.isActive
        let shouldRun = AppThemeStore.shouldAnimateEffects(
            particle: currentParticle,
            effectsEnabled: effectsEnabled,
            reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            isWindowActive: isAppActive && isVisible
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if shouldRun {
            isHidden = false
            emitter.birthRate = 1.0
            emitter.speed = 1.0
        } else {
            emitter.birthRate = 0.0
            emitter.speed = 0.0
            if currentParticle == .none || !effectsEnabled {
                isHidden = true
            }
        }
        CATransaction.commit()
    }

    private static var spriteCache: [String: CGImage] = [:]

    private static func makeCells(for particle: SeasonalParticleKind, isDark: Bool) -> [CAEmitterCell] {
        switch particle {
        case .none:
            return []
        case .snow:
            let crystalColor = isDark
                ? NSColor(calibratedRed: 0.86, green: 0.94, blue: 1.0, alpha: 0.64)
                : NSColor(calibratedRed: 0.34, green: 0.60, blue: 0.90, alpha: 0.68)
            let dotColor = isDark
                ? NSColor(calibratedWhite: 1.0, alpha: 0.45)
                : NSColor(calibratedRed: 0.48, green: 0.72, blue: 0.95, alpha: 0.50)
            return [
                fallingCell(
                    sprite: cachedSprite("snow-crystal", size: 22, draw: drawSnowflake),
                    birthRate: 2.2,
                    lifetime: 14,
                    velocity: 26,
                    velocityRange: 14,
                    scale: 0.38,
                    scaleRange: 0.24,
                    spin: 0.35,
                    xAcceleration: 4,
                    color: crystalColor
                ),
                fallingCell(
                    sprite: cachedSprite("soft-dot", size: 14, draw: drawSoftDot),
                    birthRate: 2.0,
                    lifetime: 16,
                    velocity: 18,
                    velocityRange: 10,
                    scale: 0.28,
                    scaleRange: 0.16,
                    spin: 0,
                    xAcceleration: -3,
                    color: dotColor
                ),
            ]
        case .christmasSnow:
            let crystalColor = isDark
                ? NSColor(calibratedRed: 0.90, green: 0.96, blue: 1.0, alpha: 0.70)
                : NSColor(calibratedRed: 0.34, green: 0.60, blue: 0.90, alpha: 0.70)
            let dotColor = isDark
                ? NSColor(calibratedWhite: 1.0, alpha: 0.48)
                : NSColor(calibratedRed: 0.48, green: 0.72, blue: 0.95, alpha: 0.52)
            return [
                fallingCell(
                    sprite: cachedSprite("snow-crystal", size: 22, draw: drawSnowflake),
                    birthRate: 2.5,
                    lifetime: 14,
                    velocity: 26,
                    velocityRange: 14,
                    scale: 0.40,
                    scaleRange: 0.24,
                    spin: 0.35,
                    xAcceleration: 4,
                    color: crystalColor
                ),
                fallingCell(
                    sprite: cachedSprite("soft-dot", size: 14, draw: drawSoftDot),
                    birthRate: 2.0,
                    lifetime: 16,
                    velocity: 18,
                    velocityRange: 10,
                    scale: 0.28,
                    scaleRange: 0.16,
                    spin: 0,
                    xAcceleration: -3,
                    color: dotColor
                ),
            ]
        case .sakura:
            return [
                fallingCell(
                    sprite: cachedSprite("sakura-petal", size: 20, draw: drawPetal),
                    birthRate: 1.8,
                    lifetime: 14,
                    velocity: 24,
                    velocityRange: 12,
                    scale: 0.42,
                    scaleRange: 0.20,
                    spin: 0.7,
                    xAcceleration: 8,
                    color: isDark
                        ? NSColor(calibratedRed: 0.98, green: 0.72, blue: 0.82, alpha: 0.58)
                        : NSColor(calibratedRed: 0.92, green: 0.46, blue: 0.64, alpha: 0.55)
                ),
            ]
        case .maple:
            return [
                fallingCell(
                    sprite: cachedSprite("maple-leaf", size: 22, draw: drawLeaf),
                    birthRate: 1.4,
                    lifetime: 14,
                    velocity: 28,
                    velocityRange: 12,
                    scale: 0.46,
                    scaleRange: 0.20,
                    spin: 0.8,
                    xAcceleration: 10,
                    color: NSColor(calibratedRed: 0.88, green: 0.42, blue: 0.14, alpha: isDark ? 0.54 : 0.58)
                ),
            ]
        case .firefly:
            let cell = CAEmitterCell()
            cell.contents = cachedSprite("soft-dot", size: 16, draw: drawSoftDot)
            cell.birthRate = 1.2
            cell.lifetime = 12
            cell.lifetimeRange = 4
            cell.velocity = 18
            cell.velocityRange = 10
            cell.emissionLongitude = .pi / 2 // Gently float upward
            cell.emissionRange = .pi / 4
            cell.scale = 0.36
            cell.scaleRange = 0.22
            cell.alphaSpeed = -0.05
            cell.color = (isDark
                ? NSColor(calibratedRed: 0.40, green: 0.88, blue: 0.96, alpha: 0.48)
                : NSColor(calibratedRed: 0.14, green: 0.66, blue: 0.82, alpha: 0.50)).cgColor
            return [cell]
        }
    }

    private static func fallingCell(
        sprite: CGImage?,
        birthRate: Float,
        lifetime: Float,
        velocity: CGFloat,
        velocityRange: CGFloat,
        scale: CGFloat,
        scaleRange: CGFloat,
        spin: CGFloat,
        xAcceleration: CGFloat,
        color: NSColor
    ) -> CAEmitterCell {
        let cell = CAEmitterCell()
        cell.contents = sprite
        cell.birthRate = birthRate
        cell.lifetime = lifetime
        cell.lifetimeRange = 4
        cell.velocity = velocity
        cell.velocityRange = velocityRange
        cell.emissionLongitude = -.pi / 2 // Fall downward in AppKit non-flipped coordinates
        cell.emissionRange = .pi / 6
        cell.xAcceleration = xAcceleration
        cell.scale = scale
        cell.scaleRange = scaleRange
        cell.spin = spin
        cell.spinRange = spin
        cell.alphaSpeed = -0.025
        cell.color = color.cgColor
        return cell
    }

    private static func cachedSprite(_ key: String, size: CGFloat, draw: (CGContext, CGRect) -> Void) -> CGImage? {
        if let existing = spriteCache[key] { return existing }
        let px = Int(size * 2)
        guard let ctx = CGContext(
            data: nil,
            width: px,
            height: px,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.scaleBy(x: 2, y: 2)
        draw(ctx, CGRect(x: 0, y: 0, width: size, height: size))
        guard let image = ctx.makeImage() else { return nil }
        spriteCache[key] = image
        return image
    }

    private static func drawSoftDot(_ ctx: CGContext, rect: CGRect) {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) * 0.45
        let colors = [NSColor.white.cgColor, NSColor.white.withAlphaComponent(0).cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0]) {
            ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
        }
    }

    private static func drawSnowflake(_ ctx: CGContext, rect: CGRect) {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) * 0.42
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(1.4)
        ctx.setLineCap(.round)
        for i in 0..<6 {
            let angle = CGFloat(i) * (.pi / 3)
            let dx = cos(angle) * r
            let dy = sin(angle) * r
            ctx.move(to: center)
            ctx.addLine(to: CGPoint(x: center.x + dx, y: center.y + dy))
            // Tiny crystal branches
            let midX = center.x + dx * 0.62
            let midY = center.y + dy * 0.62
            let branchLen = r * 0.28
            for sign in [-1.0, 1.0] as [CGFloat] {
                let bAngle = angle + sign * (.pi / 4)
                ctx.move(to: CGPoint(x: midX, y: midY))
                ctx.addLine(to: CGPoint(x: midX + cos(bAngle) * branchLen, y: midY + sin(bAngle) * branchLen))
            }
        }
        ctx.strokePath()
    }

    private static func drawFourPointStar(_ ctx: CGContext, rect: CGRect) {
        let cx = rect.midX, cy = rect.midY
        let outer = min(rect.width, rect.height) * 0.44
        let inner = outer * 0.28
        ctx.beginPath()
        for i in 0..<8 {
            let radius = i.isMultiple(of: 2) ? outer : inner
            let angle = CGFloat(i) * (.pi / 4)
            let pt = CGPoint(x: cx + cos(angle) * radius, y: cy + sin(angle) * radius)
            if i == 0 { ctx.move(to: pt) } else { ctx.addLine(to: pt) }
        }
        ctx.closePath()
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillPath()
    }

    private static func drawPetal(_ ctx: CGContext, rect: CGRect) {
        let inset = rect.insetBy(dx: 3, dy: 2)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.addEllipse(in: inset)
        ctx.fillPath()
    }

    private static func drawLeaf(_ ctx: CGContext, rect: CGRect) {
        let cx = rect.midX, cy = rect.midY
        let r = min(rect.width, rect.height) * 0.42
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx, y: cy + r))
        ctx.addQuadCurve(to: CGPoint(x: cx + r * 0.85, y: cy), control: CGPoint(x: cx + r * 0.7, y: cy + r * 0.7))
        ctx.addQuadCurve(to: CGPoint(x: cx, y: cy - r), control: CGPoint(x: cx + r * 0.5, y: cy - r * 0.7))
        ctx.addQuadCurve(to: CGPoint(x: cx - r * 0.85, y: cy), control: CGPoint(x: cx - r * 0.5, y: cy - r * 0.7))
        ctx.addQuadCurve(to: CGPoint(x: cx, y: cy + r), control: CGPoint(x: cx - r * 0.7, y: cy + r * 0.7))
        ctx.closePath()
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillPath()
    }

    // MARK: - Crisp Pre-rendered Christmas Corner Badges (@2x NSImage)

    static func christmasBadgeImage(name: String, size: CGFloat, draw: (CGContext, CGRect) -> Void) -> NSImage {
        if let cg = cachedSprite("corner-\(name)-\(Int(size))", size: size, draw: draw) {
            return NSImage(cgImage: cg, size: NSSize(width: size, height: size))
        }
        return NSImage(size: NSSize(width: size, height: size))
    }

    static func drawChristmasTree(_ ctx: CGContext, rect: CGRect) {
        let w = rect.width, h = rect.height
        let cx = rect.midX

        // Warm wood trunk
        ctx.setFillColor(NSColor(calibratedRed: 0.48, green: 0.30, blue: 0.18, alpha: 1).cgColor)
        ctx.fill(CGRect(x: cx - w * 0.08, y: h * 0.10, width: w * 0.16, height: h * 0.14))

        // Three layered pine tiers (deep emerald -> bright pine)
        let tiers: [(bottomY: CGFloat, topY: CGFloat, halfW: CGFloat, color: NSColor)] = [
            (0.22, 0.54, 0.38, NSColor(calibratedRed: 0.10, green: 0.46, blue: 0.30, alpha: 1)),
            (0.42, 0.72, 0.30, NSColor(calibratedRed: 0.14, green: 0.54, blue: 0.35, alpha: 1)),
            (0.60, 0.86, 0.21, NSColor(calibratedRed: 0.18, green: 0.62, blue: 0.40, alpha: 1)),
        ]
        for tier in tiers {
            ctx.beginPath()
            ctx.move(to: CGPoint(x: cx, y: h * tier.topY))
            ctx.addLine(to: CGPoint(x: cx + w * tier.halfW, y: h * tier.bottomY))
            ctx.addQuadCurve(
                to: CGPoint(x: cx - w * tier.halfW, y: h * tier.bottomY),
                control: CGPoint(x: cx, y: h * (tier.bottomY - 0.04))
            )
            ctx.closePath()
            ctx.setFillColor(tier.color.cgColor)
            ctx.fillPath()
        }

        // Delicate ornaments (crimson & warm gold)
        let ornaments: [(CGFloat, CGFloat, NSColor)] = [
            (0.42, 0.34, NSColor(calibratedRed: 0.90, green: 0.24, blue: 0.26, alpha: 1)),
            (0.60, 0.44, NSColor(calibratedRed: 0.98, green: 0.80, blue: 0.28, alpha: 1)),
            (0.46, 0.58, NSColor(calibratedRed: 0.98, green: 0.80, blue: 0.28, alpha: 1)),
            (0.56, 0.68, NSColor(calibratedRed: 0.90, green: 0.24, blue: 0.26, alpha: 1)),
        ]
        for (ox, oy, color) in ornaments {
            ctx.setFillColor(color.cgColor)
            ctx.fillEllipse(in: CGRect(x: w * ox - 1.5, y: h * oy - 1.5, width: 3.0, height: 3.0))
        }

        // Golden star on top
        ctx.saveGState()
        ctx.translateBy(x: cx - 4.5, y: h * 0.86 - 4.5)
        ctx.setFillColor(NSColor(calibratedRed: 0.99, green: 0.82, blue: 0.26, alpha: 1).cgColor)
        let starRect = CGRect(x: 0, y: 0, width: 9, height: 9)
        let scx = starRect.midX, scy = starRect.midY
        ctx.beginPath()
        for i in 0..<10 {
            let r: CGFloat = i.isMultiple(of: 2) ? 4.2 : 1.8
            let a = CGFloat(i) * (.pi / 5) + (.pi / 2)
            let p = CGPoint(x: scx + cos(a) * r, y: scy + sin(a) * r)
            if i == 0 { ctx.move(to: p) } else { ctx.addLine(to: p) }
        }
        ctx.closePath()
        ctx.fillPath()
        ctx.restoreGState()
    }

    static func drawSantaHat(_ ctx: CGContext, rect: CGRect) {
        let w = rect.width, h = rect.height

        // Plush crimson hat body curving gracefully to the right
        ctx.beginPath()
        ctx.move(to: CGPoint(x: w * 0.16, y: h * 0.30))
        ctx.addCurve(
            to: CGPoint(x: w * 0.78, y: h * 0.56),
            control1: CGPoint(x: w * 0.24, y: h * 0.86),
            control2: CGPoint(x: w * 0.64, y: h * 0.88)
        )
        ctx.addQuadCurve(
            to: CGPoint(x: w * 0.72, y: h * 0.30),
            control: CGPoint(x: w * 0.62, y: h * 0.48)
        )
        ctx.closePath()
        ctx.setFillColor(NSColor(calibratedRed: 0.86, green: 0.18, blue: 0.22, alpha: 1).cgColor)
        ctx.fillPath()

        // Soft highlight fold on hat
        ctx.beginPath()
        ctx.move(to: CGPoint(x: w * 0.26, y: h * 0.40))
        ctx.addQuadCurve(to: CGPoint(x: w * 0.56, y: h * 0.68), control: CGPoint(x: w * 0.34, y: h * 0.68))
        ctx.setStrokeColor(NSColor(calibratedRed: 1.0, green: 0.55, blue: 0.55, alpha: 0.45).cgColor)
        ctx.setLineWidth(1.4)
        ctx.setLineCap(.round)
        ctx.strokePath()

        // Fluffy white fur brim
        let brimRect = CGRect(x: w * 0.12, y: h * 0.18, width: w * 0.64, height: h * 0.18)
        let brimPath = CGPath(roundedRect: brimRect, cornerWidth: brimRect.height / 2, cornerHeight: brimRect.height / 2, transform: nil)
        ctx.setFillColor(NSColor(calibratedWhite: 0.98, alpha: 1).cgColor)
        ctx.addPath(brimPath)
        ctx.fillPath()

        // Fluffy white pom-pom
        ctx.setFillColor(NSColor(calibratedWhite: 0.99, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: w * 0.72, y: h * 0.46, width: w * 0.18, height: w * 0.18))
    }

    static func drawSantaFace(_ ctx: CGContext, rect: CGRect) {
        let w = rect.width, h = rect.height
        let cx = rect.midX

        // Warm rosy face
        ctx.setFillColor(NSColor(calibratedRed: 0.99, green: 0.83, blue: 0.72, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - w * 0.24, y: h * 0.34, width: w * 0.48, height: h * 0.38))

        // Fluffy white beard
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx - w * 0.26, y: h * 0.46))
        ctx.addCurve(
            to: CGPoint(x: cx + w * 0.26, y: h * 0.46),
            control1: CGPoint(x: cx - w * 0.28, y: h * 0.08),
            control2: CGPoint(x: cx + w * 0.28, y: h * 0.08)
        )
        ctx.closePath()
        ctx.setFillColor(NSColor(calibratedWhite: 0.98, alpha: 1).cgColor)
        ctx.fillPath()

        // Mustache puffs
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - w * 0.16, y: h * 0.35, width: w * 0.16, height: h * 0.10))
        ctx.fillEllipse(in: CGRect(x: cx, y: h * 0.35, width: w * 0.16, height: h * 0.10))

        // Rosy cheeks & eyes
        ctx.setFillColor(NSColor(calibratedRed: 0.94, green: 0.46, blue: 0.48, alpha: 0.55).cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - w * 0.18, y: h * 0.44, width: 3.4, height: 2.6))
        ctx.fillEllipse(in: CGRect(x: cx + w * 0.18 - 3.4, y: h * 0.44, width: 3.4, height: 2.6))
        ctx.setFillColor(NSColor(calibratedWhite: 0.18, alpha: 0.9).cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - w * 0.10, y: h * 0.52, width: 2.2, height: 2.2))
        ctx.fillEllipse(in: CGRect(x: cx + w * 0.10 - 2.2, y: h * 0.52, width: 2.2, height: 2.2))

        // Little crimson hat on top
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx - w * 0.25, y: h * 0.62))
        ctx.addQuadCurve(to: CGPoint(x: cx + w * 0.28, y: h * 0.80), control: CGPoint(x: cx - w * 0.02, y: h * 0.96))
        ctx.addLine(to: CGPoint(x: cx + w * 0.25, y: h * 0.62))
        ctx.closePath()
        ctx.setFillColor(NSColor(calibratedRed: 0.86, green: 0.18, blue: 0.22, alpha: 1).cgColor)
        ctx.fillPath()

        // White hat trim + pom-pom
        let trim = CGRect(x: cx - w * 0.27, y: h * 0.58, width: w * 0.54, height: h * 0.10)
        ctx.setFillColor(NSColor(calibratedWhite: 0.98, alpha: 1).cgColor)
        ctx.addPath(CGPath(roundedRect: trim, cornerWidth: 2, cornerHeight: 2, transform: nil))
        ctx.fillPath()
        ctx.fillEllipse(in: CGRect(x: cx + w * 0.23, y: h * 0.74, width: 4.5, height: 4.5))
    }

    static func drawChristmasSleigh(_ ctx: CGContext, rect: CGRect) {
        let w = rect.width, h = rect.height

        // Gift sack & wrapped boxes tucked inside the sleigh
        ctx.setFillColor(NSColor(calibratedRed: 0.16, green: 0.58, blue: 0.38, alpha: 1).cgColor)
        ctx.fill(CGRect(x: w * 0.24, y: h * 0.44, width: w * 0.20, height: h * 0.22))
        ctx.setFillColor(NSColor(calibratedRed: 0.98, green: 0.78, blue: 0.24, alpha: 1).cgColor)
        ctx.fill(CGRect(x: w * 0.33, y: h * 0.44, width: 1.8, height: h * 0.22))
        ctx.fill(CGRect(x: w * 0.42, y: h * 0.44, width: w * 0.16, height: h * 0.16))

        // Curved crimson sleigh body
        ctx.beginPath()
        ctx.move(to: CGPoint(x: w * 0.14, y: h * 0.56))
        ctx.addQuadCurve(to: CGPoint(x: w * 0.32, y: h * 0.34), control: CGPoint(x: w * 0.14, y: h * 0.36))
        ctx.addLine(to: CGPoint(x: w * 0.72, y: h * 0.34))
        ctx.addQuadCurve(to: CGPoint(x: w * 0.84, y: h * 0.52), control: CGPoint(x: w * 0.82, y: h * 0.36))
        ctx.addQuadCurve(to: CGPoint(x: w * 0.62, y: h * 0.44), control: CGPoint(x: w * 0.72, y: h * 0.52))
        ctx.addLine(to: CGPoint(x: w * 0.26, y: h * 0.44))
        ctx.addQuadCurve(to: CGPoint(x: w * 0.14, y: h * 0.56), control: CGPoint(x: w * 0.22, y: h * 0.54))
        ctx.closePath()
        ctx.setFillColor(NSColor(calibratedRed: 0.84, green: 0.18, blue: 0.22, alpha: 1).cgColor)
        ctx.fillPath()

        // Golden sleigh runner with curled front tip
        ctx.setStrokeColor(NSColor(calibratedRed: 0.96, green: 0.76, blue: 0.26, alpha: 1).cgColor)
        ctx.setLineWidth(1.8)
        ctx.setLineCap(.round)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: w * 0.16, y: h * 0.22))
        ctx.addLine(to: CGPoint(x: w * 0.76, y: h * 0.22))
        ctx.addQuadCurve(to: CGPoint(x: w * 0.88, y: h * 0.36), control: CGPoint(x: w * 0.90, y: h * 0.22))
        // Two struts connecting body to runner
        ctx.move(to: CGPoint(x: w * 0.30, y: h * 0.34))
        ctx.addLine(to: CGPoint(x: w * 0.30, y: h * 0.22))
        ctx.move(to: CGPoint(x: w * 0.64, y: h * 0.34))
        ctx.addLine(to: CGPoint(x: w * 0.64, y: h * 0.22))
        ctx.strokePath()
    }
}

@MainActor
struct WinterSnowFrameOverlay: View {
    let bottomInset: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = (colorScheme == .dark)
        let backSnow = isDark
            ? Color(red: 0.72, green: 0.86, blue: 0.98).opacity(0.32)
            : Color(red: 0.56, green: 0.76, blue: 0.96).opacity(0.36)
        let frontSnowTop = isDark
            ? Color(red: 0.95, green: 0.98, blue: 1.0).opacity(0.62)
            : Color(red: 0.84, green: 0.93, blue: 1.0).opacity(0.72)
        let frontSnowBottom = isDark
            ? Color(red: 0.84, green: 0.92, blue: 1.0).opacity(0.42)
            : Color(red: 0.72, green: 0.86, blue: 0.98).opacity(0.55)
        let highlightStroke = isDark
            ? Color.white.opacity(0.55)
            : Color(red: 0.52, green: 0.74, blue: 0.96).opacity(0.50)

        Canvas { context, size in
            let w = size.width
            let baseY = size.height - bottomInset
            guard w > 40, baseY > 40 else { return }

            // Back layer: softer, taller snow hills for depth
            var backDrift = Path()
            backDrift.move(to: CGPoint(x: 0, y: baseY))
            backDrift.addLine(to: CGPoint(x: 0, y: baseY - 14))
            let backSteps = max(5, Int(w / 140))
            for i in 0..<backSteps {
                let x0 = w * CGFloat(i) / CGFloat(backSteps)
                let x1 = w * CGFloat(i + 1) / CGFloat(backSteps)
                let midX = (x0 + x1) * 0.5
                let crest: CGFloat = i.isMultiple(of: 2) ? 26 : 19
                backDrift.addQuadCurve(
                    to: CGPoint(x: x1, y: baseY - 13),
                    control: CGPoint(x: midX, y: baseY - crest)
                )
            }
            backDrift.addLine(to: CGPoint(x: w, y: baseY))
            backDrift.closeSubpath()
            context.fill(backDrift, with: .color(backSnow))

            // Front layer: thicker, fluffier snow blanket along the bottom edge
            var frontDrift = Path()
            frontDrift.move(to: CGPoint(x: 0, y: baseY))
            frontDrift.addLine(to: CGPoint(x: 0, y: baseY - 12))
            let frontSteps = max(6, Int(w / 110))
            var ridgeLine = Path()
            ridgeLine.move(to: CGPoint(x: 0, y: baseY - 12))
            for i in 0..<frontSteps {
                let x0 = w * CGFloat(i) / CGFloat(frontSteps)
                let x1 = w * CGFloat(i + 1) / CGFloat(frontSteps)
                let midX = (x0 + x1) * 0.5
                let crest: CGFloat = i.isMultiple(of: 2) ? 20 : 25
                let endY: CGFloat = baseY - (i.isMultiple(of: 2) ? 11 : 13)
                frontDrift.addQuadCurve(to: CGPoint(x: x1, y: endY), control: CGPoint(x: midX, y: baseY - crest))
                ridgeLine.addQuadCurve(to: CGPoint(x: x1, y: endY), control: CGPoint(x: midX, y: baseY - crest))
            }
            frontDrift.addLine(to: CGPoint(x: w, y: baseY))
            frontDrift.closeSubpath()

            context.fill(
                frontDrift,
                with: .linearGradient(
                    Gradient(colors: [frontSnowTop, frontSnowBottom]),
                    startPoint: CGPoint(x: 0, y: baseY - 25),
                    endPoint: CGPoint(x: 0, y: baseY)
                )
            )
            context.stroke(ridgeLine, with: .color(highlightStroke), lineWidth: 1.2)
        }
        .allowsHitTesting(false)
    }
}

@MainActor
struct ChristmasEasterEggOverlay: View {
    let triggerToken: UUID?
    let bottomInset: CGFloat

    @State private var cornersVisible = false
    @State private var sleighProgress: CGFloat = 0
    @State private var showSleigh = false

    private var hatImage: NSImage {
        AmbientParticleNSView.christmasBadgeImage(name: "hat", size: 40, draw: AmbientParticleNSView.drawSantaHat)
    }
    private var santaImage: NSImage {
        AmbientParticleNSView.christmasBadgeImage(name: "santa", size: 42, draw: AmbientParticleNSView.drawSantaFace)
    }
    private var treeImage: NSImage {
        AmbientParticleNSView.christmasBadgeImage(name: "tree", size: 48, draw: AmbientParticleNSView.drawChristmasTree)
    }
    private var sleighImage: NSImage {
        AmbientParticleNSView.christmasBadgeImage(name: "sleigh", size: 54, draw: AmbientParticleNSView.drawChristmasSleigh)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Four-corner spring peek-in charms
                VStack(spacing: 0) {
                    HStack(alignment: .top) {
                        Image(nsImage: hatImage)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 38, height: 38)
                            .rotationEffect(.degrees(cornersVisible ? -12 : -36))
                            .scaleEffect(cornersVisible ? 1.0 : 0.25)
                            .opacity(cornersVisible ? 0.96 : 0)
                            .shadow(color: .black.opacity(0.22), radius: 4, y: 2)
                            .padding(.leading, 10)
                            .padding(.top, 6)

                        Spacer(minLength: 0)

                        Image(nsImage: santaImage)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 40, height: 40)
                            .scaleEffect(cornersVisible ? 1.0 : 0.25)
                            .offset(y: cornersVisible ? 0 : -18)
                            .opacity(cornersVisible ? 0.96 : 0)
                            .shadow(color: .black.opacity(0.22), radius: 4, y: 2)
                            .padding(.trailing, 12)
                            .padding(.top, 6)
                    }

                    Spacer(minLength: 0)

                    HStack(alignment: .bottom) {
                        Image(nsImage: treeImage)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 48, height: 48)
                            .scaleEffect(cornersVisible ? 1.0 : 0.25, anchor: .bottom)
                            .opacity(cornersVisible ? 0.96 : 0)
                            .shadow(color: .black.opacity(0.22), radius: 5, y: 2)
                            .padding(.leading, 12)
                            .padding(.bottom, bottomInset + 8)

                        Spacer(minLength: 0)

                        Image(nsImage: sleighImage)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 52, height: 52)
                            .scaleEffect(cornersVisible ? 1.0 : 0.25, anchor: .bottomTrailing)
                            .opacity(cornersVisible ? 0.96 : 0)
                            .shadow(color: .black.opacity(0.22), radius: 5, y: 2)
                            .padding(.trailing, 14)
                            .padding(.bottom, bottomInset + 6)
                    }
                }

                // Gliding sleigh across the bottom edge
                if showSleigh {
                    HStack(spacing: 3) {
                        Circle()
                            .fill(Color(red: 0.98, green: 0.82, blue: 0.30).opacity(0.45))
                            .frame(width: 4, height: 4)
                        Circle()
                            .fill(Color(red: 0.98, green: 0.82, blue: 0.30).opacity(0.70))
                            .frame(width: 6, height: 6)
                        Image(nsImage: sleighImage)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 46, height: 46)
                            .shadow(color: .black.opacity(0.22), radius: 4, y: 2)
                    }
                    .position(
                        x: -40 + (geo.size.width + 100) * sleighProgress,
                        y: geo.size.height - bottomInset - 26 - sin(sleighProgress * .pi) * 24
                    )
                    .opacity(sleighProgress > 0.05 && sleighProgress < 0.95 ? 0.95 : 0)
                }
            }
        }
        .allowsHitTesting(false)
        .onChange(of: triggerToken) { token in
            guard token != nil else {
                withAnimation(.easeOut(duration: 0.45)) {
                    cornersVisible = false
                }
                showSleigh = false
                return
            }
            sleighProgress = 0
            showSleigh = true
            withAnimation(.spring(response: 0.45, dampingFraction: 0.68)) {
                cornersVisible = true
            }
            withAnimation(.easeInOut(duration: 3.6)) {
                sleighProgress = 1
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 3_700_000_000)
                guard triggerToken == token else { return }
                withAnimation(.easeOut(duration: 0.5)) {
                    cornersVisible = false
                }
                showSleigh = false
            }
        }
    }
}

@MainActor
struct ThemePickerPopover: View {
    @ObservedObject var themeStore: AppThemeStore

    var body: some View {
        let active = themeStore.activeTheme
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: active.symbol)
                    .foregroundStyle(active.badgeAccent)
                Text(L("外观皮肤", "Appearance & Theme"))
                    .font(.headline)
                Spacer()
                if themeStore.selection == .auto {
                    Text(active.displayName)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(active.accentColor.opacity(0.15), in: Capsule())
                        .foregroundStyle(active.accentColor)
                }
            }

            Picker(L("明暗外观", "Appearance"), selection: $themeStore.appearance) {
                ForEach(AppAppearanceMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            VStack(spacing: 2) {
                ForEach(AppThemeSelection.allCases) { option in
                    let isSelected = (themeStore.selection == option)
                    let resolved = option.resolvedTheme()
                    Button {
                        themeStore.selection = option
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: option == .auto ? "calendar.badge.clock" : resolved.symbol)
                                .frame(width: 16)
                                .foregroundStyle(isSelected ? Color.white : resolved.badgeAccent)
                            Text(option.menuTitle)
                                .font(.system(size: 12.5))
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            isSelected ? resolved.accentColor : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            Toggle(isOn: $themeStore.effectsEnabled) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(L("动态季节氛围特效", "Seasonal Ambient Effects"))
                        .font(.caption.weight(.medium))
                    Text(L("GPU 硬件加速，失焦或低电量时自动暂停", "GPU-accelerated, auto-pauses when inactive or in Low Power Mode"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            if active == .winterChristmas {
                Button {
                    themeStore.triggerChristmasEasterEgg()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "gift.fill")
                            .foregroundStyle(Color(red: 0.86, green: 0.24, blue: 0.26))
                        Text(L("拆开圣诞彩蛋", "Open Christmas Surprise"))
                            .font(.caption.weight(.medium))
                        Spacer()
                        Text("🎄")
                            .font(.caption)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color(red: 0.86, green: 0.24, blue: 0.26).opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .frame(width: 268)
    }
}
