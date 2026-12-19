import SwiftUI

struct DYRailSlot {
    enum Glyph { case symbol(String), fit(inward: Bool) }
    let id: String
    let glyph: Glyph
    var text: String = ""
    let tint: Color
    var label: String? = nil
    var reservesText = false
    var iconScale: CGFloat = 1
    /// tint 是功能色（点赞红/收藏黄等）时为 true，坐在白玻璃上也保留；
    /// 普通白 tint 坐在白玻璃上自动换 textPrimary，保证看得清。
    var tintIsActive = false
    let action: () -> Void

    init(id: String, icon: String, text: String = "", tint: Color, label: String? = nil, reservesText: Bool = false,
         iconScale: CGFloat = 1, tintIsActive: Bool = false, action: @escaping () -> Void) {
        self.id = id; glyph = .symbol(icon); self.text = text; self.tint = tint; self.label = label
        self.reservesText = reservesText; self.iconScale = iconScale; self.tintIsActive = tintIsActive; self.action = action
    }
    init(id: String, glyph: Glyph, text: String = "", tint: Color, label: String? = nil, action: @escaping () -> Void) {
        self.id = id; self.glyph = glyph; self.text = text; self.tint = tint; self.label = label; self.action = action
    }

    static func fit(fill: Bool, tint: Color, id: String = "douyin.fit", action: @escaping () -> Void) -> DYRailSlot {
        DYRailSlot(id: id, glyph: .fit(inward: !fill), tint: tint, label: fill ? "还原画面" : "铺满全屏", action: action)
    }
}

struct DYRailCapsule: View {
    let slots: [DYRailSlot]
    var blocksTap: () -> Bool = { false }
    var boost: DYBoostControl? = nil
    /// 概念模式的按钮列：胶囊底跟设置「按钮胶囊」走
    var concept = false
    /// 胶囊末尾追加的控件（如「更多」菜单），与功能项同在一根胶囊里
    var trailing: AnyView? = nil
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    @Environment(\.dyOnSystemGlass) private var onGlass
    static let columnWidth: CGFloat = DDCapsule.columnWidth
    static let width: CGFloat = DDCapsule.width
    static func width(_ hSize: UserInterfaceSizeClass?) -> CGFloat { width }

    private var railWidth: CGFloat { Self.width(hSize) }
    /// 横屏矮屏（外屏横放等）：收紧行距和带数字的行高，整列不顶出屏幕上沿
    private var short: Bool { vSize == .compact }

    var body: some View {
        VStack(spacing: short ? 4 : theme.media.actionItemSpacing) {
            ForEach(slots.indices, id: \.self) { i in item(slots[i]) }
            if let trailing { trailing }
        }
        .padding(.vertical, short ? 6 : DDCapsule.verticalPadding)
        .frame(width: railWidth)
        .modifier(DYRailCapsuleBackground(concept: concept))
        .frame(width: Self.columnWidth)
    }

    /// 坐在清透白玻璃上：普通图标换 textPrimary 高对比，功能色保留；
    /// 没玻璃底（概念关胶囊）时保持原来的压视频白图标。
    private func iconTint(_ slot: DYRailSlot) -> Color {
        onGlass && !slot.tintIsActive ? DDPalette.textPrimary : slot.tint
    }

    @ViewBuilder
    private func item(_ slot: DYRailSlot) -> some View {
        let button = Button(action: { if !blocksTap() { slot.action() } }) {
            VStack(spacing: 2) {
                Group {
                    switch slot.glyph {
                    case .fit(let inward):
                        DYFitCornerGlyph(inward: inward)
                            .stroke(iconTint(slot), style: StrokeStyle(lineWidth: theme.media.actionGlyphStroke, lineCap: .round, lineJoin: .round))
                            .frame(width: theme.media.actionGlyphSize, height: theme.media.actionGlyphSize)
                    case .symbol(let name):
                        Image(systemName: name)
                            .font(.system(size: theme.media.actionGlyphSize * slot.iconScale, weight: .regular, design: .rounded))
                            .foregroundStyle(iconTint(slot))
                    }
                }
                .frame(width: DDCapsule.iconFrame, height: DDCapsule.iconFrame)
                if !slot.text.isEmpty {
                    Text(slot.text).font(.caption2.weight(.medium)).monospacedDigit()
                        .foregroundStyle(onGlass ? DDPalette.textSecondary
                                                  : theme.media.onMediaSecondary.color(for: scheme))
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .frame(width: railWidth, height: slot.text.isEmpty && !slot.reservesText ? 36 : (short ? 46 : 50), alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(slot.id)
        if let boost {
            button.modifier(DYHoldBoost(control: boost)).modifier(DYRailSlotLabel(label: slot.label))
        } else {
            button.modifier(DYRailSlotLabel(label: slot.label))
        }
    }
}

private struct DYRailSlotLabel: ViewModifier {
    let label: String?
    func body(content: Content) -> some View {
        if let label { content.accessibilityLabel(label) } else { content }
    }
}

struct DYRailMoreLabel: View {
    let tint: Color
    @Environment(\.appTheme) private var theme
    @Environment(\.horizontalSizeClass) private var hSize
    var body: some View {
        let d = DYRailCapsule.width(hSize)
        Image(systemName: "ellipsis")
            .font(.system(size: theme.media.moreGlyphSize, weight: .regular, design: .rounded))
            .foregroundStyle(DDPalette.textPrimary)
            .frame(width: d, height: d)
            .contentShape(Circle())
            .ddMediaGlassCircle()
            .frame(width: DYRailCapsule.columnWidth)
    }
}

/// 第十四轮：沉浸功能区默认态——右下角搜索圆钮（放大镜），点开向上展开全部功能
struct DYRailSearchLabel: View {
    let tint: Color
    @Environment(\.appTheme) private var theme
    @Environment(\.horizontalSizeClass) private var hSize
    var body: some View {
        let d = DYRailCapsule.width(hSize)
        Image(systemName: "magnifyingglass")
            .font(.system(size: theme.media.moreGlyphSize, weight: .semibold, design: .rounded))
            .foregroundStyle(DDPalette.textPrimary)
            .frame(width: d, height: d)
            .contentShape(Circle())
            .ddMediaGlassCircle()
            .frame(width: DYRailCapsule.columnWidth)
    }
}

struct DYRailColumn<MoreMenu: View>: View {
    let slots: [DYRailSlot]
    let tint: Color
    let moreID: String
    @ViewBuilder let more: () -> MoreMenu
    @Environment(\.appTheme) private var theme
    var body: some View {
        VStack(spacing: theme.media.actionGroupSpacing) {
            DYRailCapsule(slots: slots)
            Menu { more() } label: { DYRailMoreLabel(tint: tint) }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .accessibilityIdentifier(moreID)
        }
        .themeShadow(.mediaLabel)
    }
}

private struct DYRailCapsuleBackground: ViewModifier {
    let concept: Bool
    func body(content: Content) -> some View {
        if concept { content.ddConceptRailBackground() } else { content.ddMediaGlassCapsule() }
    }
}
