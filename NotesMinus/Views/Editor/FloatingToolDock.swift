import SwiftUI

struct FloatingToolDock: View {
    @Binding var dockState: ToolDockState
    @Binding var isRulerActive: Bool
    @Binding var isCollapsed: Bool
    var showQuickColorBar: Bool = true
    var onInsertTextBox: (() -> Void)? = nil
    var onInsertStickyNote: (() -> Void)? = nil
    var onOpenStamps: (() -> Void)? = nil
    var onInsertPhoto: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @State private var showingStylePopover = false
    @State private var showingSettingsPopover = false

    private let quickColors = [
        "#1C1C1E", "#FFFFFF", "#007AFF", "#FF3B30",
        "#34C759", "#FF9500", "#AF52DE", "#FFD60A"
    ]

    private let quickWidths: [CGFloat] = [2.0, 4.0, 8.0, 15.0]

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
        if colorScheme == .dark && ui.perceivedLuminance < 0.16 {
            return .white
        }
        if colorScheme == .light && ui.perceivedLuminance > 0.92 {
            return .black
        }
        return Color(ui)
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
                    Image(systemName: "chevron.up")
                        .font(.caption2)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(.ultraThickMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
            }
            .buttonStyle(.plain)
        } else {
            VStack(spacing: 6) {
                // Quick 1-Tap Color Swatch + Stroke Thickness Bar
                if showQuickColorBar && dockState.selectedSlot.kind.supportsColorAndWidth {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 9) {
                            ForEach(quickColors.prefix(7), id: \.self) { hex in
                                let isSelected = dockState.selectedSlot.colorHex.uppercased() == hex.uppercased()
                                Button {
                                    if let idx = dockState.slots.firstIndex(where: { $0.id == dockState.selectedSlot.id }) {
                                        dockState.slots[idx].colorHex = hex
                                    }
                                } label: {
                                    Circle()
                                        .fill(visibleSwatchColor(for: hex))
                                        .frame(width: 21, height: 21)
                                        .overlay(
                                            Circle()
                                                .stroke(
                                                    isSelected ? Color.accentColor : Color.primary.opacity(0.32),
                                                    lineWidth: isSelected ? 2.8 : 1
                                                )
                                        )
                                }
                                .buttonStyle(.plain)
                            }

                            ColorPicker("", selection: activeColorBinding, supportsOpacity: false)
                                .labelsHidden()
                                .frame(width: 24, height: 24)

                            Divider()
                                .frame(height: 18)

                            ForEach(quickWidths, id: \.self) { width in
                                let isMatch = abs(dockState.selectedSlot.width - width) < 1.2
                                Button {
                                    if let idx = dockState.slots.firstIndex(where: { $0.id == dockState.selectedSlot.id }) {
                                        dockState.slots[idx].width = width
                                    }
                                } label: {
                                    ZStack {
                                        Circle()
                                            .fill(isMatch ? Color.accentColor.opacity(0.24) : Color.clear)
                                            .frame(width: 26, height: 26)
                                        Circle()
                                            .fill(visibleIconColor(for: dockState.selectedSlot.colorHex))
                                            .frame(width: max(4, min(14, width * 0.9)), height: max(4, min(14, width * 0.9)))
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                    }
                    .background(.ultraThickMaterial, in: Capsule())
                    .overlay(Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 1))
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                }

                // Main Tool Bar
                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(dockState.slots) { slot in
                                ToolSlotButton(
                                    slot: slot,
                                    isSelected: slot.id == dockState.selectedSlotID,
                                    iconColor: slot.kind.supportsColorAndWidth
                                        ? visibleIconColor(for: slot.colorHex)
                                        : (slot.id == dockState.selectedSlotID ? Color.accentColor : Color.primary)
                                ) {
                                    if dockState.selectedSlotID == slot.id, slot.kind.supportsColorAndWidth {
                                        showingStylePopover.toggle()
                                    } else {
                                        dockState.selectedSlotID = slot.id
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 6)
                    }

                    Divider()
                        .frame(height: 28)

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

                    if dockState.selectedSlot.kind.supportsColorAndWidth {
                        Button {
                            showingStylePopover.toggle()
                        } label: {
                            Circle()
                                .fill(visibleSwatchColor(for: dockState.selectedSlot.colorHex))
                                .frame(width: 22, height: 22)
                                .overlay(Circle().stroke(Color.primary.opacity(0.32), lineWidth: 1.5))
                                .frame(width: 32, height: 32)
                        }
                        .buttonStyle(.plain)
                        .popover(isPresented: $showingStylePopover) {
                            ToolStylePopover(
                                slot: selectedSlotBinding,
                                quickColors: quickColors,
                                vanishDuration: $dockState.vanishDuration
                            )
                        }
                    }

                    Button {
                        showingSettingsPopover.toggle()
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showingSettingsPopover) {
                        ToolBehaviorPopover(dockState: $dockState)
                    }

                    Button {
                        withAnimation(.spring(response: 0.25)) {
                            isCollapsed = true
                        }
                    } label: {
                        Image(systemName: "chevron.down")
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
            .frame(maxWidth: 820)
        }
    }
}

private struct ToolSlotButton: View {
    let slot: DockToolSlot
    let isSelected: Bool
    let iconColor: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06))
                        .frame(width: 42, height: 34)

                    Image(systemName: slot.kind.systemImage)
                        .font(.system(size: 16, weight: isSelected ? .bold : .medium))
                        .foregroundStyle(iconColor)
                }

                Text(slot.kind.displayName)
                    .font(.system(size: 9.5, weight: isSelected ? .bold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
            }
            .frame(width: 58)
            .padding(.vertical, 2)
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
    }
}

private struct ToolStylePopover: View {
    @Binding var slot: DockToolSlot
    let quickColors: [String]
    @Binding var vanishDuration: Double

    private var colorBinding: Binding<Color> {
        Binding(
            get: { Color(UIColor(hex: slot.colorHex)) },
            set: { newColor in
                slot.colorHex = UIColor(newColor).hexString
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(slot.kind.displayName)
                .font(.headline)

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
                                    .stroke(slot.colorHex == hex ? Color.accentColor : Color.primary.opacity(0.28), lineWidth: slot.colorHex == hex ? 2.5 : 1)
                            )
                    }
                    .buttonStyle(.plain)
                }

                ColorPicker("", selection: colorBinding, supportsOpacity: false)
                    .labelsHidden()
                    .frame(width: 28, height: 28)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Thickness")
                        .font(.caption.weight(.medium))
                    Spacer()
                    Text("\(String(format: "%.1f", slot.width)) pt")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $slot.width, in: 1...30, step: 0.5)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Pen & Tool Settings")
                .font(.headline)

            Toggle("Hold-to-Snap Auto-Shape", isOn: $dockState.autoShapeEnabled)
            Text("Pause still (~0.3s) at the end of a line, circle, or box before lifting to snap cleanly without affecting handwriting.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            Toggle("Return to Pen After Eraser", isOn: $dockState.returnToPenAfterEraser)

            Divider()

            Toggle("Use Apple System Tool Picker", isOn: $dockState.useSystemToolPicker)
            Text("Switch between Notes- custom pens (Wavy, Double, Laser, Revealer) and Apple's built-in palette.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            Button(role: .destructive) {
                dockState = ToolDockState()
            } label: {
                Label("Reset All Pens to Default", systemImage: "arrow.counterclockwise")
                    .font(.subheadline)
            }
        }
        .padding(16)
        .frame(width: 290)
        .presentationCompactAdaptation(.popover)
    }
}
