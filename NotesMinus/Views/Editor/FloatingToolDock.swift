import SwiftUI

struct FloatingToolDock: View {
    @Binding var dockState: ToolDockState
    @Binding var isRulerActive: Bool
    @Binding var isCollapsed: Bool
    @Binding var dockPosition: DockPosition
    @Binding var favoriteColors: [String]
    var showQuickColorBar: Bool = true
    var onToolActivated: (() -> Void)? = nil
    var onInsertTextBox: (() -> Void)? = nil
    var onInsertStickyNote: (() -> Void)? = nil
    var onOpenStamps: (() -> Void)? = nil
    var onInsertPhoto: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @State private var showingStylePopover = false
    @State private var showingSettingsPopover = false

    private let quickWidths: [CGFloat] = [2.0, 4.0, 8.0, 15.0]

    private var quickColors: [String] {
        favoriteColors.isEmpty ? AppPreferences.defaultFavoriteColors : favoriteColors
    }

    private var visibleSlots: [DockToolSlot] {
        let filtered = dockState.slots.filter {
            !dockState.hiddenTools.contains($0.kind) || $0.id == dockState.selectedSlotID
        }
        return filtered.isEmpty ? dockState.slots : filtered
    }

    private var selectedSlotBinding: Binding<DockToolSlot> {
        Binding(
            get: { dockState.selectedSlot },
            set: { updated in
                if let idx = dockState.slots.firstIndex(where: { $0.id == updated.id }) {
                    dockState.slots[idx] = updated
                }
            }
        )
    }

    private var activeColorBinding: Binding<Color> {
        Binding(
            get: { Color(UIColor(hex: dockState.selectedSlot.colorHex)) },
            set: { newColor in
                if let idx = dockState.slots.firstIndex(where: { $0.id == dockState.selectedSlot.id }) {
                    dockState.slots[idx].colorHex = UIColor(newColor).hexString
                }
            }
        )
    }

    private func visibleSwatchColor(for hex: String) -> Color {
        Color(UIColor(hex: hex))
    }

    private func visibleIconColor(for hex: String) -> Color {
        let ui = UIColor(hex: hex)
        if colorScheme == .dark {
            if ui.perceivedLuminance < 0.24 {
                return Color(white: 0.94)
            }
            if ui.perceivedLuminance < 0.42 {
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
                ui.getRed(&r, green: &g, blue: &b, alpha: &a)
                return Color(
                    red: min(1.0, r * 1.35 + 0.16),
                    green: min(1.0, g * 1.35 + 0.16),
                    blue: min(1.0, b * 1.35 + 0.16)
                )
            }
        } else if ui.perceivedLuminance > 0.90 {
            return Color(white: 0.15)
        }
        return Color(ui)
    }

    private func swatchStrokeColor(isSelected: Bool) -> Color {
        if isSelected {
            return colorScheme == .dark ? .white : Color.accentColor
        }
        return colorScheme == .dark ? Color.white.opacity(0.32) : Color.black.opacity(0.26)
    }

    var body: some View {
        if dockState.useSystemToolPicker {
            HStack(spacing: 8) {
                Button {
                    dockState.useSystemToolPicker = false
                } label: {
                    Label("Switch to Notes- Pens", systemImage: "wand.and.stars")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.ultraThickMaterial, in: Capsule())
                        .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
                }
                .buttonStyle(.plain)
            }
        } else if isCollapsed {
            Button {
                withAnimation(.spring(response: 0.25)) {
                    isCollapsed = false
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: dockState.selectedSlot.kind.systemImage)
                        .foregroundStyle(visibleIconColor(for: dockState.selectedSlot.colorHex))
                    Text(dockState.selectedSlot.kind.displayName)
                        .font(.caption.weight(.semibold))
                    Image(systemName: dockPosition == .top ? "chevron.down" : "chevron.up")
                        .font(.caption2)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(.ultraThickMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
            }
            .buttonStyle(.plain)
        } else if dockPosition.isVertical {
            verticalRailDock
        } else {
            VStack(spacing: 6) {
                if dockPosition == .top {
                    mainHorizontalBar
                    horizontalAccessoryStrip
                } else {
                    horizontalAccessoryStrip
                    mainHorizontalBar
                }
            }
            .frame(maxWidth: 860)
        }
    }

    @ViewBuilder
    private var horizontalAccessoryStrip: some View {
        if showQuickColorBar && dockState.selectedSlot.kind.supportsWidth {
            quickColorAndWidthPill
        }
    }

    private var activeQuickWidths: [CGFloat] {
        dockState.selectedSlot.kind.isEraser ? [8.0, 16.0, 26.0, 36.0] : quickWidths
    }

    private var quickColorAndWidthPill: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 9) {
                if dockState.selectedSlot.kind.supportsColor {
                    ForEach(quickColors.prefix(8), id: \.self) { hex in
                        let isSelected = dockState.selectedSlot.colorHex.uppercased() == hex.uppercased()
                        Button {
                            if let idx = dockState.slots.firstIndex(where: { $0.id == dockState.selectedSlot.id }) {
                                dockState.slots[idx].colorHex = hex
                            }
                            onToolActivated?()
                        } label: {
                            Circle()
                                .fill(visibleSwatchColor(for: hex))
                                .frame(width: 21, height: 21)
                                .overlay(
                                    Circle()
                                        .stroke(swatchStrokeColor(isSelected: isSelected), lineWidth: isSelected ? 2.8 : 1.2)
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    ColorPicker("", selection: activeColorBinding, supportsOpacity: false)
                        .labelsHidden()
                        .frame(width: 24, height: 24)

                    Divider()
                        .frame(height: 18)
                } else {
                    Label("Eraser Size", systemImage: dockState.selectedSlot.kind.systemImage)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary.opacity(0.85))
                }

                ForEach(activeQuickWidths, id: \.self) { width in
                    let isMatch = abs(dockState.selectedSlot.width - width) < (dockState.selectedSlot.kind.isEraser ? 3.5 : 1.2)
                    Button {
                        if let idx = dockState.slots.firstIndex(where: { $0.id == dockState.selectedSlot.id }) {
                            dockState.slots[idx].width = width
                        }
                        onToolActivated?()
                    } label: {
                        let dotSize = dockState.selectedSlot.kind.isEraser
                            ? max(6, min(18, width * 0.45))
                            : max(4, min(14, width * 0.9))
                        ZStack {
                            Circle()
                                .fill(isMatch ? Color.accentColor.opacity(0.28) : Color.clear)
                                .frame(width: 26, height: 26)
                            Circle()
                                .fill(dockState.selectedSlot.kind.supportsColor ? visibleIconColor(for: dockState.selectedSlot.colorHex) : Color.primary)
                                .frame(width: dotSize, height: dotSize)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(.ultraThickMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.16), lineWidth: 1))
        .shadow(color: .black.opacity(0.14), radius: 8, y: 2)
    }

    private var mainHorizontalBar: some View {
        HStack(spacing: 8) {
            ScrollViewReader { scrollProxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(visibleSlots) { slot in
                            ToolSlotButton(
                                slot: slot,
                                isSelected: slot.id == dockState.selectedSlotID,
                                iconColor: slot.kind.supportsColorAndWidth
                                    ? visibleIconColor(for: slot.colorHex)
                                    : (slot.id == dockState.selectedSlotID ? Color.accentColor : Color.primary),
                                compact: false
                            ) {
                                if dockState.selectedSlotID == slot.id, slot.kind.supportsWidth {
                                    showingStylePopover.toggle()
                                } else {
                                    dockState.selectedSlotID = slot.id
                                }
                                onToolActivated?()
                            }
                            .id(slot.id)
                        }
                    }
                    .padding(.horizontal, 6)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("dock.toolsScroll")
                .onAppear {
                    scrollProxy.scrollTo(dockState.selectedSlotID, anchor: .center)
                }
                .onChange(of: dockState.selectedSlotID) { _, newID in
                    withAnimation(.easeInOut(duration: 0.2)) {
                        scrollProxy.scrollTo(newID, anchor: .center)
                    }
                }
            }

            Divider()
                .frame(height: 28)

            insertMenuButton
            rulerButton
            styleButton
            dockPositionButton
            settingsButton

            Button {
                withAnimation(.spring(response: 0.25)) {
                    isCollapsed = true
                }
            } label: {
                Image(systemName: dockPosition == .top ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold))
                    .frame(width: 26, height: 32)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 5)
    }

    private var verticalRailDock: some View {
        HStack(alignment: .center, spacing: 6) {
            if dockPosition == .right && showQuickColorBar && dockState.selectedSlot.kind.supportsWidth {
                verticalQuickColorPill
            }

            VStack(spacing: 8) {
                ScrollViewReader { scrollProxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 6) {
                            ForEach(visibleSlots) { slot in
                                ToolSlotButton(
                                    slot: slot,
                                    isSelected: slot.id == dockState.selectedSlotID,
                                    iconColor: slot.kind.supportsColorAndWidth
                                        ? visibleIconColor(for: slot.colorHex)
                                        : (slot.id == dockState.selectedSlotID ? (colorScheme == .dark ? .white : Color.accentColor) : .primary),
                                    compact: true
                                ) {
                                    if dockState.selectedSlotID == slot.id, slot.kind.supportsWidth {
                                        showingStylePopover.toggle()
                                    } else {
                                        dockState.selectedSlotID = slot.id
                                    }
                                    onToolActivated?()
                                }
                                .id(slot.id)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(maxHeight: 420)
                    .accessibilityIdentifier("dock.toolsScroll")
                    .onAppear {
                        scrollProxy.scrollTo(dockState.selectedSlotID, anchor: .center)
                    }
                    .onChange(of: dockState.selectedSlotID) { _, newID in
                        withAnimation(.easeInOut(duration: 0.2)) {
                            scrollProxy.scrollTo(newID, anchor: .center)
                        }
                    }
                }

                Divider()
                    .frame(width: 34)

                insertMenuButton
                rulerButton
                styleButton
                dockPositionButton
                settingsButton

                Button {
                    withAnimation(.spring(response: 0.25)) {
                        isCollapsed = true
                    }
                } label: {
                    Image(systemName: dockPosition == .left ? "chevron.left" : "chevron.right")
                        .font(.caption.weight(.semibold))
                        .frame(width: 32, height: 24)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
            .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.primary.opacity(0.16), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.18), radius: 14, y: 5)

            if dockPosition == .left && showQuickColorBar && dockState.selectedSlot.kind.supportsWidth {
                verticalQuickColorPill
            }
        }
    }

    private var verticalQuickColorPill: some View {
        VStack(spacing: 8) {
            if dockState.selectedSlot.kind.supportsColor {
                ForEach(quickColors.prefix(5), id: \.self) { hex in
                    let isSelected = dockState.selectedSlot.colorHex.uppercased() == hex.uppercased()
                    Button {
                        if let idx = dockState.slots.firstIndex(where: { $0.id == dockState.selectedSlot.id }) {
                            dockState.slots[idx].colorHex = hex
                        }
                        onToolActivated?()
                    } label: {
                        Circle()
                            .fill(visibleSwatchColor(for: hex))
                            .frame(width: 19, height: 19)
                            .overlay(
                                Circle().stroke(swatchStrokeColor(isSelected: isSelected), lineWidth: isSelected ? 2.6 : 1.2)
                            )
                    }
                    .buttonStyle(.plain)
                }

                ColorPicker("", selection: activeColorBinding, supportsOpacity: false)
                    .labelsHidden()
                    .frame(width: 22, height: 22)

                Divider().frame(width: 18)
            }

            let vertWidths: [CGFloat] = dockState.selectedSlot.kind.isEraser ? [10.0, 20.0, 34.0] : [2.0, 6.0, 14.0]
            ForEach(vertWidths, id: \.self) { width in
                let isMatch = abs(dockState.selectedSlot.width - width) < (dockState.selectedSlot.kind.isEraser ? 4.0 : 1.6)
                Button {
                    if let idx = dockState.slots.firstIndex(where: { $0.id == dockState.selectedSlot.id }) {
                        dockState.slots[idx].width = width
                    }
                    onToolActivated?()
                } label: {
                    let dotSize = dockState.selectedSlot.kind.isEraser
                        ? max(6, min(16, width * 0.44))
                        : max(4, min(13, width * 0.9))
                    ZStack {
                        Circle()
                            .fill(isMatch ? Color.accentColor.opacity(0.28) : Color.clear)
                            .frame(width: 24, height: 24)
                        Circle()
                            .fill(dockState.selectedSlot.kind.supportsColor ? visibleIconColor(for: dockState.selectedSlot.colorHex) : Color.primary)
                            .frame(width: dotSize, height: dotSize)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 10)
        .background(.ultraThickMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.16), lineWidth: 1))
        .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
    }

    private var dockPositionButton: some View {
        Menu {
            ForEach(DockPosition.allCases) { pos in
                Button {
                    withAnimation(.spring(response: 0.25)) {
                        dockPosition = pos
                    }
                } label: {
                    Label(
                        pos.displayName,
                        systemImage: dockPosition == pos ? "checkmark" : pos.systemImage
                    )
                }
            }
        } label: {
            Image(systemName: dockPosition.systemImage)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 32, height: 32)
                .foregroundStyle(.primary)
        }
        .help("Move Toolbar (Top / Bottom / Left / Right)")
        .accessibilityIdentifier("dock.positionMenu")
    }

    private var insertMenuButton: some View {
        Menu {
            if let onInsertTextBox {
                Button {
                    onInsertTextBox()
                } label: {
                    Label("Text Box", systemImage: "textbox")
                }
            }
            if let onInsertStickyNote {
                Button {
                    onInsertStickyNote()
                } label: {
                    Label("Sticky Note", systemImage: "note.text")
                }
            }
            if let onOpenStamps {
                Button {
                    onOpenStamps()
                } label: {
                    Label("Shapes, Tables & Math...", systemImage: "square.on.circle")
                }
            }
            if let onInsertPhoto {
                Button {
                    onInsertPhoto()
                } label: {
                    Label("Insert Photo...", systemImage: "photo.badge.plus")
                }
            }
        } label: {
            Image(systemName: "plus.circle.fill")
                .font(.system(size: 19, weight: .semibold))
                .frame(width: 32, height: 32)
                .foregroundStyle(Color.accentColor)
        }
        .help("Insert Objects")
        .accessibilityIdentifier("dock.insertMenu")
    }

    private var rulerButton: some View {
        Button {
            isRulerActive.toggle()
        } label: {
            Image(systemName: "ruler")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 32, height: 32)
                .background(isRulerActive ? Color.accentColor.opacity(0.22) : Color.clear, in: Circle())
                .foregroundStyle(isRulerActive ? Color.accentColor : .primary)
        }
        .buttonStyle(.plain)
        .help("Toggle Ruler")
    }

    @ViewBuilder
    private var styleButton: some View {
        if dockState.selectedSlot.kind.supportsWidth {
            Button {
                showingStylePopover.toggle()
            } label: {
                if dockState.selectedSlot.kind.supportsColor {
                    Circle()
                        .fill(visibleSwatchColor(for: dockState.selectedSlot.colorHex))
                        .frame(width: 22, height: 22)
                        .overlay(Circle().stroke(Color.primary.opacity(0.4), lineWidth: 1.5))
                        .frame(width: 32, height: 32)
                } else {
                    Image(systemName: "circle.dashed")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 32, height: 32)
                }
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showingStylePopover) {
                ToolStylePopover(
                    slot: selectedSlotBinding,
                    quickColors: quickColors,
                    favoriteColors: $favoriteColors,
                    vanishDuration: $dockState.vanishDuration
                )
            }
        }
    }

    private var settingsButton: some View {
        Button {
            showingSettingsPopover.toggle()
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 32, height: 32)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showingSettingsPopover) {
            ToolBehaviorPopover(
                dockState: $dockState,
                dockPosition: $dockPosition,
                favoriteColors: $favoriteColors
            )
        }
        .accessibilityIdentifier("dock.settingsButton")
    }
}

private struct ToolSlotButton: View {
    let slot: DockToolSlot
    let isSelected: Bool
    let iconColor: Color
    var compact: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: compact ? 2 : 3) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isSelected ? Color.accentColor.opacity(0.24) : Color.primary.opacity(0.10))
                        .frame(width: compact ? 38 : 42, height: compact ? 32 : 34)

                    Image(systemName: slot.kind.systemImage)
                        .font(.system(size: compact ? 15 : 16, weight: isSelected ? .bold : .medium))
                        .foregroundStyle(iconColor)
                }

                if !compact {
                    Text(slot.kind.displayName)
                        .font(.system(size: 9.5, weight: isSelected ? .bold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(isSelected ? Color.accentColor : Color.primary.opacity(0.78))
                }
            }
            .frame(width: compact ? 44 : 58)
            .padding(.vertical, 2)
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(isSelected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isSelected ? 1.8 : 0.5)
            )
        }
        .buttonStyle(.plain)
        .help(slot.kind.displayName)
        .accessibilityIdentifier("dock.tool.\(slot.kind.rawValue)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct ToolStylePopover: View {
    @Binding var slot: DockToolSlot
    let quickColors: [String]
    @Binding var favoriteColors: [String]
    @Binding var vanishDuration: Double

    private var colorBinding: Binding<Color> {
        Binding(
            get: { Color(UIColor(hex: slot.colorHex)) },
            set: { newColor in
                slot.colorHex = UIColor(newColor).hexString
            }
        )
    }

    private var isColorSavedInFavorites: Bool {
        favoriteColors.contains { $0.uppercased() == slot.colorHex.uppercased() }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(slot.kind.displayName)
                    .font(.headline)
                Spacer()
                if slot.kind.supportsColor && !isColorSavedInFavorites {
                    Button {
                        if favoriteColors.count >= 8 {
                            favoriteColors.removeLast()
                        }
                        favoriteColors.insert(slot.colorHex.uppercased(), at: 0)
                    } label: {
                        Label("Save Swatch", systemImage: "pin.fill")
                            .font(.caption2.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            if slot.kind.supportsColor {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(32), spacing: 10), count: 5), spacing: 10) {
                    ForEach(quickColors, id: \.self) { hex in
                        Button {
                            slot.colorHex = hex
                        } label: {
                            Circle()
                                .fill(Color(UIColor(hex: hex)))
                                .frame(width: 28, height: 28)
                                .overlay(
                                    Circle()
                                        .stroke(slot.colorHex.uppercased() == hex.uppercased() ? Color.accentColor : Color.primary.opacity(0.45), lineWidth: slot.colorHex.uppercased() == hex.uppercased() ? 2.8 : 1.2)
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    ColorPicker("", selection: colorBinding, supportsOpacity: false)
                        .labelsHidden()
                        .frame(width: 28, height: 28)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(slot.kind.isEraser ? "Eraser Size" : "Thickness")
                        .font(.caption.weight(.medium))
                    Spacer()
                    Text("\(String(format: "%.1f", slot.width)) pt")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $slot.width, in: slot.kind.isEraser ? 4...44 : 1...30, step: 0.5)
            }

            if slot.kind == .highlighter || slot.kind == .watercolor || slot.kind.customStrokeStyle != nil || slot.kind == .revealer {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Opacity")
                            .font(.caption.weight(.medium))
                        Spacer()
                        Text("\(Int(round(slot.opacity * 100)))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $slot.opacity, in: 0.15...1.0, step: 0.05)
                }
            }

            if slot.kind == .vanishLaser {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Vanish Delay")
                            .font(.caption.weight(.medium))
                        Spacer()
                        Text("\(String(format: "%.1f", vanishDuration))s")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $vanishDuration, in: 0.8...5.0, step: 0.2)
                }
            }
        }
        .padding(16)
        .frame(width: 245)
        .presentationCompactAdaptation(.popover)
    }
}

private struct ToolBehaviorPopover: View {
    @Binding var dockState: ToolDockState
    @Binding var dockPosition: DockPosition
    @Binding var favoriteColors: [String]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Customize Dock & Tools")
                    .font(.headline)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Toolbar Position")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Picker("Dock Position", selection: $dockPosition) {
                        ForEach(DockPosition.allCases) { pos in
                            Label(pos.displayName, systemImage: pos.systemImage).tag(pos)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("Lasso Selection")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Toggle("Rectangle Marquee Mode", isOn: $dockState.lassoRectMode)
                    Toggle("Select Text, Stamps & Images", isOn: $dockState.lassoIncludesAnnotations)
                }

                Divider()

                Toggle("Hold-to-Snap Auto-Shape", isOn: $dockState.autoShapeEnabled)
                Text("Pause still (~0.3s) at the end of a line, circle, or box before lifting to snap cleanly without affecting handwriting.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Auto-Return to Pen After Eraser Stroke", isOn: $dockState.returnToPenAfterEraser)

                Toggle("Use Apple System Tool Picker", isOn: $dockState.useSystemToolPicker)

                Divider()

                DisclosureGroup("Show / Hide Dock Tools") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(DockToolKind.allCases) { kind in
                            let isShown = !dockState.hiddenTools.contains(kind)
                            Toggle(isOn: Binding(
                                get: { isShown },
                                set: { show in
                                    if show {
                                        dockState.hiddenTools.removeAll { $0 == kind }
                                    } else {
                                        // Always keep at least 3 tools visible
                                        let visibleCount = dockState.slots.filter { !dockState.hiddenTools.contains($0.kind) }.count
                                        if visibleCount > 3 && dockState.selectedSlot.kind != kind {
                                            dockState.hiddenTools.append(kind)
                                        }
                                    }
                                }
                            )) {
                                Label(kind.displayName, systemImage: kind.systemImage)
                                    .font(.subheadline)
                            }
                        }
                    }
                    .padding(.top, 6)
                }

                Divider()

                HStack {
                    Button {
                        favoriteColors = AppPreferences.defaultFavoriteColors
                    } label: {
                        Text("Reset Colors")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)

                    Spacer()

                    Button(role: .destructive) {
                        dockState = ToolDockState()
                    } label: {
                        Label("Reset All Tools", systemImage: "arrow.counterclockwise")
                            .font(.caption.weight(.medium))
                    }
                }
            }
            .padding(16)
        }
        .frame(width: 315)
        .frame(maxHeight: 500)
        .presentationCompactAdaptation(.popover)
    }
}
