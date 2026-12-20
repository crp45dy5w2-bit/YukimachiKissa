import SwiftUI

/// 昼と夜で変わる色をまとめたもの
struct Palette {
    let night: Bool

    // 空
    static let nightSkyTop = Color(red: 0.05, green: 0.07, blue: 0.13)
    static let nightSkyBottom = Color(red: 0.14, green: 0.17, blue: 0.28)

    // 文字（AppKit のテキスト欄用）
    var textColor: NSColor { night ? NSColor(red: 0.87, green: 0.88, blue: 0.92, alpha: 1) : NSColor(white: 0.18, alpha: 1) }
    var caretColor: NSColor { night ? NSColor(white: 0.78, alpha: 1) : NSColor(white: 0.45, alpha: 1) }
    var selectionColor: NSColor {
        night ? NSColor(calibratedRed: 0.26, green: 0.31, blue: 0.45, alpha: 1)
              : NSColor(calibratedRed: 0.85, green: 0.89, blue: 0.95, alpha: 1)
    }

    // 雪と雨
    var snow: Color { night ? Color(red: 0.93, green: 0.95, blue: 1.0) : Color(red: 0.62, green: 0.68, blue: 0.78) }
    var rain: Color { night ? Color(red: 0.70, green: 0.77, blue: 0.90) : Color(red: 0.55, green: 0.62, blue: 0.72) }

    // 右下のボタン
    var panel: Color { night ? Color(red: 0.13, green: 0.15, blue: 0.22).opacity(0.88) : Color.white.opacity(0.9) }
    var panelStroke: Color { night ? Color.white.opacity(0.10) : Color.black.opacity(0.08) }
    var divider: Color { night ? Color.white.opacity(0.14) : Color.black.opacity(0.10) }
    var selectedFill: Color { night ? Color.white.opacity(0.12) : Color.black.opacity(0.07) }
    var iconStrong: Color { night ? Color(white: 0.95) : Color(white: 0.25) }
    var icon: Color { night ? Color(white: 0.78) : Color(white: 0.45) }
    var iconWeak: Color { night ? Color(white: 0.52) : Color(white: 0.60) }

    // 角の「 」と、範囲の点線
    var handle: Color { night ? Color(white: 0.48) : Color(white: 0.62) }
    var handleHover: Color { night ? Color(white: 0.85) : Color(white: 0.30) }
    var outline: Color { night ? Color(white: 0.45) : Color(white: 0.60) }
}

private struct NightKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var night: Bool {
        get { self[NightKey.self] }
        set { self[NightKey.self] = newValue }
    }
}
