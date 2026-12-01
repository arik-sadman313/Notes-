import SwiftUI

struct FloatingToolDock: View {
    @Binding var dockState: ToolDockState
    @Binding var isRulerActive: Bool
    @Binding var isCollapsed: Bool

    @State private var showingStylePopover = false
    @State private var showingSettingsPopover = false

    private let quickColors = [
        "#1C1C1E", "#636366", "#007AFF", "#FF3B30",
        "#34C759", "#FF9500", "#AF52DE", "#FFD60A"
    ]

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

    var body: some View {
        if isCollapsed {
            Button {
                withAnimation(.spring(response: 0.25)) {
                    isCollapsed = false
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: dockState.selectedSlot.kind.systemImage)
                        .foregroundStyle(Color(UIColor(hex: dockState.selectedSlot.colorHex)))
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
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(dockState.slots) { slot in
                                ToolSlotButton(
                                    slot: slot,
                                    isSelected: slot.id == dockState.selectedSlotID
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

                    Button {
                        isRulerActive.toggle()
                    } label: {
                        Image(systemName: "ruler")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 34, height: 34)
                            .background(isRulerActive ? Color.accentColor.opacity(0.2) : Color.clear, in: Circle())
                            .foregroundStyle(isRulerActive ? Color.accentColor : .primary)
                    }
                    .buttonStyle(.plain)
                    .help("Toggle Ruler")

                    if dockState.selectedSlot.kind.supportsColorAndWidth {
                        Button {
                            showingStylePopover.toggle()
                        } label: {
                            Circle()
                                .fill(Color(UIColor(hex: dockState.selectedSlot.colorHex)))
                                .frame(width: 24, height: 24)
                                .overlay(Circle().stroke(Color.primary.opacity(0.25), lineWidth: 1.5))
                                .frame(width: 34, height: 34)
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
                            .frame(width: 34, height: 34)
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
                            .frame(width: 28, height: 34)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.16), radius: 14, y: 5)
            }
            .frame(maxWidth: 760)
        }
    }
}

private struct ToolSlotButton: View {
    let slot: DockToolSlot
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.04))
                        .frame(width: 40, height: 34)

                    Image(systemName: slot.kind.systemImage)
                        .font(.system(size: 16, weight: isSelected ? .bold : .regular))
                        .foregroundStyle(
                            slot.kind.supportsColorAndWidth
                            ? Color(UIColor(hex: slot.colorHex))
                            : (isSelected ? Color.accentColor : Color.primary)
                        )
                }

                Text(slot.kind.displayName)
                    .font(.system(size: 9, weight: isSelected ? .bold : .medium))
                    .lineLimit(1)
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
            }
            .frame(width: 52)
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
                                    .stroke(slot.colorHex == hex ? Color.accentColor : Color.primary.opacity(0.2), lineWidth: slot.colorHex == hex ? 2.5 : 1)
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

            Toggle("Auto-Shape Hold-to-Snap", isOn: $dockState.autoShapeEnabled)
            Text("Hold still at the end of a stroke to snap into a straight line, circle, oval, or rectangle.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            Toggle("Return to Pen After Eraser", isOn: $dockState.returnToPenAfterEraser)

            Divider()

            Toggle("Use Apple System Tool Picker", isOn: $dockState.useSystemToolPicker)
            Text("Switch between Notes- custom pens (Wavy, Double, Laser, Revealer) and Apple's built-in palette.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 280)
        .presentationCompactAdaptation(.popover)
    }
}
