import AppKit
import SwiftUI

enum AppAppearanceMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return L("跟随系统", "System")
        case .light: return L("浅色", "Light")
        case .dark: return L("深色", "Dark")
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

enum SeasonalParticleKind: Equatable, Sendable {
    case none
    case sakura
    case firefly
    case maple
    case snow
    case christmasSnow
}

enum AppThemeKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case native
    case springSakura
    case summerBreeze
    case autumnMaple
    case winterSnow
    case winterChristmas
    case midnightGraphite

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .native: return L("原生极简", "Native macOS")
        case .springSakura: return L("春日樱花", "Spring Sakura")
        case .summerBreeze: return L("夏日海风", "Summer Breeze")
        case .autumnMaple: return L("秋日枫林", "Autumn Maple")
        case .winterSnow: return L("静谧冬雪", "Winter Snow")
        case .winterChristmas: return L("冬日圣诞", "Winter Christmas")
        case .midnightGraphite: return L("午夜曜石", "Midnight Graphite")
        }
    }

    var symbol: String {
        switch self {
        case .native: return "macwindow"
        case .springSakura: return "camera.macro"
        case .summerBreeze: return "sun.max"
        case .autumnMaple: return "leaf"
        case .winterSnow: return "snowflake"
        case .winterChristmas: return "sparkles"
        case .midnightGraphite: return "moon.stars"
        }
    }

    var particle: SeasonalParticleKind {
        switch self {
        case .native, .midnightGraphite: return .none
        case .springSakura: return .sakura
        case .summerBreeze: return .firefly
        case .autumnMaple: return .maple
        case .winterSnow: return .snow
        case .winterChristmas: return .christmasSnow
        }
    }

    var accentColor: Color {
        switch self {
        case .native: return .accentColor
        case .springSakura: return Color(red: 0.90, green: 0.45, blue: 0.62)
        case .summerBreeze: return Color(red: 0.14, green: 0.64, blue: 0.78)
        case .autumnMaple: return Color(red: 0.84, green: 0.42, blue: 0.16)
        case .winterSnow: return Color(red: 0.30, green: 0.62, blue: 0.92)
        case .winterChristmas: return Color(red: 0.16, green: 0.56, blue: 0.38)
        case .midnightGraphite: return Color(red: 0.48, green: 0.52, blue: 0.96)
        }
    }

    var badgeAccent: Color {
        switch self {
        case .winterChristmas: return Color(red: 0.84, green: 0.24, blue: 0.26)
        default: return accentColor
        }
    }

    var topAmbientColors: [Color] {
        switch self {
        case .native:
            return [.clear, .clear]
        case .springSakura:
            return [Color(red: 0.98, green: 0.72, blue: 0.82).opacity(0.16), .clear]
        case .summerBreeze:
            return [Color(red: 0.30, green: 0.80, blue: 0.92).opacity(0.14), .clear]
        case .autumnMaple:
            return [Color(red: 0.94, green: 0.56, blue: 0.24).opacity(0.15), .clear]
        case .winterSnow:
            return [Color(red: 0.58, green: 0.80, blue: 0.98).opacity(0.16), .clear]
        case .winterChristmas:
            return [
                Color(red: 0.18, green: 0.54, blue: 0.38).opacity(0.14),
                Color(red: 0.86, green: 0.26, blue: 0.26).opacity(0.06),
                .clear,
            ]
        case .midnightGraphite:
            return [Color(red: 0.34, green: 0.38, blue: 0.78).opacity(0.14), .clear]
        }
    }

    var topHairlineColors: [Color] {
        switch self {
        case .native:
            return [.clear, .clear]
        case .springSakura:
            return [
                Color(red: 0.96, green: 0.56, blue: 0.72).opacity(0.75),
                Color(red: 1.0, green: 0.80, blue: 0.88).opacity(0.85),
                Color(red: 0.90, green: 0.45, blue: 0.62).opacity(0.75),
            ]
        case .summerBreeze:
            return [
                Color(red: 0.12, green: 0.68, blue: 0.84).opacity(0.75),
                Color(red: 0.36, green: 0.88, blue: 0.92).opacity(0.85),
                Color(red: 0.16, green: 0.58, blue: 0.86).opacity(0.75),
            ]
        case .autumnMaple:
            return [
                Color(red: 0.92, green: 0.62, blue: 0.20).opacity(0.80),
                Color(red: 0.86, green: 0.38, blue: 0.14).opacity(0.85),
                Color(red: 0.72, green: 0.24, blue: 0.14).opacity(0.75),
            ]
        case .winterSnow:
            return [
                Color(red: 0.36, green: 0.68, blue: 0.96).opacity(0.75),
                Color(red: 0.78, green: 0.90, blue: 1.0).opacity(0.88),
                Color(red: 0.30, green: 0.62, blue: 0.92).opacity(0.75),
            ]
        case .winterChristmas:
            return [
                Color(red: 0.16, green: 0.60, blue: 0.40).opacity(0.85),
                Color(red: 0.96, green: 0.76, blue: 0.24).opacity(0.90),
                Color(red: 0.86, green: 0.24, blue: 0.26).opacity(0.85),
                Color(red: 0.34, green: 0.68, blue: 0.94).opacity(0.75),
            ]
        case .midnightGraphite:
            return [
                Color(red: 0.42, green: 0.44, blue: 0.94).opacity(0.80),
                Color(red: 0.62, green: 0.48, blue: 0.98).opacity(0.85),
                Color(red: 0.34, green: 0.56, blue: 0.96).opacity(0.75),
            ]
        }
    }

    var activePaneTintOpacity: Double {
        switch self {
        case .native: return 0.04
        case .midnightGraphite: return 0.07
        default: return 0.055
        }
    }
}

enum AppThemeSelection: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto
    case native
    case springSakura
    case summerBreeze
    case autumnMaple
    case winterSnow
    case winterChristmas
    case midnightGraphite

    var id: String { rawValue }

    var menuTitle: String {
        switch self {
        case .auto: return L("自动跟随季节", "Auto (Seasonal)")
        case .native: return AppThemeKind.native.displayName
        case .springSakura: return AppThemeKind.springSakura.displayName
        case .summerBreeze: return AppThemeKind.summerBreeze.displayName
        case .autumnMaple: return AppThemeKind.autumnMaple.displayName
        case .winterSnow: return AppThemeKind.winterSnow.displayName
        case .winterChristmas: return AppThemeKind.winterChristmas.displayName
        case .midnightGraphite: return AppThemeKind.midnightGraphite.displayName
        }
    }

    func resolvedTheme(on date: Date = Date(), calendar: Calendar = .current) -> AppThemeKind {
        switch self {
        case .auto: return AppThemeStore.seasonalTheme(for: date, calendar: calendar)
        case .native: return .native
        case .springSakura: return .springSakura
        case .summerBreeze: return .summerBreeze
        case .autumnMaple: return .autumnMaple
        case .winterSnow: return .winterSnow
        case .winterChristmas: return .winterChristmas
        case .midnightGraphite: return .midnightGraphite
        }
    }
}

@MainActor
final class AppThemeStore: ObservableObject {
    static let shared = AppThemeStore()

    @Published var selection: AppThemeSelection {
        didSet { defaults.set(selection.rawValue, forKey: selectionKey) }
    }
    @Published var appearance: AppAppearanceMode {
        didSet {
            defaults.set(appearance.rawValue, forKey: appearanceKey)
            applyAppAppearance()
        }
    }
    @Published var effectsEnabled: Bool {
        didSet { defaults.set(effectsEnabled, forKey: effectsKey) }
    }
    @Published private(set) var christmasEggToken: UUID?
    private var eggDismissTask: Task<Void, Never>?

    func triggerChristmasEasterEgg() {
        eggDismissTask?.cancel()
        let token = UUID()
        christmasEggToken = token
        eggDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_800_000_000)
            guard !Task.isCancelled, let self, self.christmasEggToken == token else { return }
            self.christmasEggToken = nil
        }
    }

    private let defaults: UserDefaults
    private let selectionKey: String
    private let appearanceKey: String
    private let effectsKey: String
    private let syncNSAppAppearance: Bool

    init(
        defaults: UserDefaults = .standard,
        selectionKey: String = "xfinder.theme.selection",
        appearanceKey: String = "xfinder.theme.appearance",
        effectsKey: String = "xfinder.theme.effects",
        syncNSAppAppearance: Bool = true
    ) {
        self.defaults = defaults
        self.selectionKey = selectionKey
        self.appearanceKey = appearanceKey
        self.effectsKey = effectsKey
        self.syncNSAppAppearance = syncNSAppAppearance

        if let raw = defaults.string(forKey: selectionKey),
           let parsed = AppThemeSelection(rawValue: raw) {
            self.selection = parsed
        } else {
            self.selection = .auto
        }

        if let raw = defaults.string(forKey: appearanceKey),
           let parsed = AppAppearanceMode(rawValue: raw) {
            self.appearance = parsed
        } else {
            self.appearance = .system
        }

        if defaults.object(forKey: effectsKey) != nil {
            self.effectsEnabled = defaults.bool(forKey: effectsKey)
        } else {
            self.effectsEnabled = true
        }
        applyAppAppearance()
    }

    func applyAppAppearance() {
        guard syncNSAppAppearance else { return }
        NSApp?.appearance = appearance.nsAppearance
    }

    var activeTheme: AppThemeKind {
        selection.resolvedTheme()
    }

    nonisolated static func seasonalTheme(for date: Date = Date(), calendar: Calendar = .current) -> AppThemeKind {
        let comps = calendar.dateComponents([.month, .day], from: date)
        let month = comps.month ?? 1
        let day = comps.day ?? 1
        switch month {
        case 3, 4, 5:
            return .springSakura
        case 6, 7, 8:
            return .summerBreeze
        case 9, 10, 11:
            return .autumnMaple
        case 12:
            return day >= 15 ? .winterChristmas : .winterSnow
        default:
            return .winterSnow
        }
    }

    nonisolated static func shouldAnimateEffects(
        particle: SeasonalParticleKind,
        effectsEnabled: Bool,
        reduceMotion: Bool,
        lowPowerMode: Bool,
        isWindowActive: Bool
    ) -> Bool {
        particle != .none && effectsEnabled && !reduceMotion && !lowPowerMode && isWindowActive
    }
}
