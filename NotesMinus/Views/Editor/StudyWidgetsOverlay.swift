import SwiftUI
import PencilKit
import UIKit
import AudioToolbox

// MARK: - 1. Floating Draft Scratchpad

struct ScratchpadOverlayView: View {
    @Binding var isPresented: Bool
    var onInsertToPage: ((UIImage) -> Void)? = nil

    @State private var canvasView: PKCanvasView = IsolatedPKCanvasView()
    @State private var canvasResetID = UUID()
    @State private var selectedHex: String = "#1C1C1E"
    @State private var isDarkPaper: Bool = false
    @State private var isEraserActive: Bool = false
    @State private var penWidth: CGFloat = 3.0

    private let colors = ["#1C1C1E", "#007AFF", "#FF3B30", "#34C759"]
    private let widthSteps: [CGFloat] = [2.0, 3.5, 6.0]

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Label("Scratchpad", systemImage: "scribble.variable")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)

                Spacer(minLength: 4)

                HStack(spacing: 5) {
                    ForEach(colors, id: \.self) { hex in
                        Button {
                            selectedHex = hex
                            isEraserActive = false
                        } label: {
                            Circle()
                                .fill(Color(UIColor(hex: hex)))
                                .frame(width: 14, height: 14)
                                .overlay(
                                    Circle().stroke(
                                        (!isEraserActive && selectedHex == hex) ? Color.accentColor : Color.primary.opacity(0.35),
                                        lineWidth: (!isEraserActive && selectedHex == hex) ? 2.2 : 1
                                    )
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Button {
                    isEraserActive.toggle()
                } label: {
                    Image(systemName: "eraser.line.dashed")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isEraserActive ? Color.white : Color.primary)
                        .padding(4)
                        .background(
                            RoundedRectangle(cornerRadius: 5)
                                .fill(isEraserActive ? Color.accentColor : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .help("Toggle Scratchpad Eraser")
                .accessibilityIdentifier("scratchpad.eraser")

                Button {
                    let nextIdx = ((widthSteps.firstIndex(where: { abs($0 - penWidth) < 0.3 }) ?? 1) + 1) % widthSteps.count
                    penWidth = widthSteps[nextIdx]
                    isEraserActive = false
                } label: {
                    Circle()
                        .fill(Color.primary)
                        .frame(width: max(5, penWidth * 1.8), height: max(5, penWidth * 1.8))
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.plain)
                .help("Cycle Stroke Thickness")

                Button {
                    canvasView.undoManager?.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Undo")
                .accessibilityIdentifier("scratchpad.undo")

                Button {
                    isDarkPaper.toggle()
                    if isDarkPaper && selectedHex == "#1C1C1E" {
                        selectedHex = "#FFFFFF"
                    } else if !isDarkPaper && selectedHex == "#FFFFFF" {
                        selectedHex = "#1C1C1E"
                    }
                } label: {
                    Image(systemName: isDarkPaper ? "sun.max.fill" : "moon.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Toggle Paper Light / Dark")

                if let onInsertToPage {
                    Button {
                        let bounds = canvasView.drawing.bounds
                        if !bounds.isEmpty {
                            let img = canvasView.drawing.image(from: bounds.insetBy(dx: -8, dy: -8), scale: 2.0)
                            onInsertToPage(img)
                        }
                    } label: {
                        Image(systemName: "arrow.down.doc")
                            .font(.caption)
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    .help("Insert Sketch onto Page")
                }

                Button {
                    (canvasView as? IsolatedPKCanvasView)?.clearUndoHistory()
                    canvasView.undoManager?.removeAllActions()
                    canvasView = IsolatedPKCanvasView()
                    canvasResetID = UUID()
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear Scratchpad")
                .accessibilityIdentifier("scratchpad.clear")

                Button {
                    isPresented = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(isDarkPaper ? Color(white: 0.14) : Color(red: 0.99, green: 0.985, blue: 0.96))

                VStack(spacing: 22) {
                    ForEach(0..<8, id: \.self) { _ in
                        Rectangle()
                            .fill((isDarkPaper ? Color.white : Color.blue).opacity(0.12))
                            .frame(height: 1)
                    }
                }
                .padding(.horizontal, 8)
                .allowsHitTesting(false)

                ScratchpadCanvasRepresentable(
                    canvasView: $canvasView,
                    inkColor: UIColor(hex: selectedHex),
                    penWidth: penWidth,
                    isEraser: isEraserActive,
                    isDarkPaper: isDarkPaper
                )
                .id(canvasResetID)
            }
            .frame(height: 210)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.15)))
        }
        .padding(12)
        .frame(width: 310)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
    }
}

private struct ScratchpadCanvasRepresentable: UIViewRepresentable {
    @Binding var canvasView: PKCanvasView
    let inkColor: UIColor
    let penWidth: CGFloat
    let isEraser: Bool
    let isDarkPaper: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> PKCanvasView {
        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
        canvasView.isScrollEnabled = false
        canvasView.showsVerticalScrollIndicator = false
        canvasView.showsHorizontalScrollIndicator = false
        canvasView.alwaysBounceVertical = false
        canvasView.alwaysBounceHorizontal = false
        canvasView.drawingPolicy = .anyInput
        canvasView.overrideUserInterfaceStyle = isDarkPaper ? .dark : .light
        canvasView.tool = currentTool()
        context.coordinator.lastToolKey = toolSignature()
        return canvasView
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        uiView.isScrollEnabled = false
        uiView.drawingPolicy = .anyInput
        let targetStyle: UIUserInterfaceStyle = isDarkPaper ? .dark : .light
        if uiView.overrideUserInterfaceStyle != targetStyle {
            uiView.overrideUserInterfaceStyle = targetStyle
        }
        let key = toolSignature()
        if context.coordinator.lastToolKey != key {
            uiView.tool = currentTool()
            context.coordinator.lastToolKey = key
        }
    }

    private func toolSignature() -> String {
        "\(isEraser)|\(penWidth)|\(inkColor.hexString)"
    }

    private func currentTool() -> PKTool {
        if isEraser {
            return PKEraserTool(.vector, width: max(12, penWidth * 4))
        }
        return PKInkingTool(.pen, color: inkColor, width: penWidth)
    }

    final class Coordinator {
        var lastToolKey: String?
    }
}

// MARK: - 2. Floating Scientific Calculator

struct CalculatorOverlayView: View {
    @Binding var isPresented: Bool

    @State private var display = "0"
    @State private var storedValue: Double?
    @State private var pendingOp: String?
    @State private var resetNextInput = false

    private let scientificRow: [String] = ["√", "x²", "π", "⌫"]
    private let rows: [[String]] = [
        ["C", "±", "%", "÷"],
        ["7", "8", "9", "×"],
        ["4", "5", "6", "−"],
        ["1", "2", "3", "+"],
        ["0", "00", ".", "="]
    ]

    private var expressionHint: String {
        guard let lhs = storedValue, let op = pendingOp else { return "" }
        return "\(formatNumber(lhs)) \(op)"
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Label("Calculator", systemImage: "plus.forwardslash.minus")
                    .font(.caption.weight(.semibold))
                Spacer()
                Button {
                    isPresented = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            VStack(alignment: .trailing, spacing: 2) {
                Text(expressionHint.isEmpty ? " " : expressionHint)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                HStack {
                    Spacer()
                    Text(display)
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.45)
                        .accessibilityIdentifier("calc.display")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.1), lineWidth: 1))

            HStack(spacing: 6) {
                ForEach(scientificRow, id: \.self) { key in
                    Button {
                        handleKey(key)
                    } label: {
                        Text(key)
                            .font(.system(size: 13, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 28)
                            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 7))
                            .foregroundStyle(key == "⌫" ? Color.orange : Color.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("calc.key.\(key)")
                }
            }

            ForEach(rows, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(row, id: \.self) { key in
                        Button {
                            handleKey(key)
                        } label: {
                            Text(key)
                                .font(.system(size: 16, weight: .semibold))
                                .frame(maxWidth: .infinity, minHeight: 33)
                                .background(buttonColor(for: key), in: RoundedRectangle(cornerRadius: 8))
                                .foregroundStyle(isOperator(key) ? Color.white : Color.primary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("calc.key.\(key)")
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 248)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.2), radius: 14, y: 6)
    }

    private func isOperator(_ key: String) -> Bool {
        ["÷", "×", "−", "+", "="].contains(key)
    }

    private func buttonColor(for key: String) -> Color {
        if key == "=" { return .accentColor }
        if isOperator(key) { return .orange }
        if ["C", "±", "%"].contains(key) { return Color(.tertiarySystemFill) }
        return Color(.secondarySystemBackground)
    }

    private func handleKey(_ key: String) {
        switch key {
        case "C":
            display = "0"
            storedValue = nil
            pendingOp = nil
            resetNextInput = false
        case "⌫":
            if display == "Error" || resetNextInput {
                display = "0"
                resetNextInput = false
            } else if display.count <= 1 || (display.count == 2 && display.hasPrefix("-")) {
                display = "0"
            } else {
                display.removeLast()
            }
        case "±":
            if let val = Double(display) {
                display = formatNumber(-val)
            }
        case "√":
            if let val = Double(display) {
                display = val >= 0 ? formatNumber(sqrt(val)) : "Error"
                resetNextInput = true
            }
        case "x²":
            if let val = Double(display) {
                display = formatNumber(val * val)
                resetNextInput = true
            }
        case "π":
            display = formatNumber(Double.pi)
            resetNextInput = true
        case "%":
            if let val = Double(display) {
                display = formatNumber(val / 100.0)
                resetNextInput = true
            }
        case "+", "−", "×", "÷":
            if pendingOp != nil && !resetNextInput {
                computeResult()
            } else if let current = Double(display) {
                storedValue = current
            }
            pendingOp = key
            resetNextInput = true
        case "=":
            computeResult()
            pendingOp = nil
            storedValue = nil
            resetNextInput = true
        case ".":
            if resetNextInput || display == "Error" {
                display = "0."
                resetNextInput = false
            } else if !display.contains(".") {
                display += "."
            }
        case "00":
            if resetNextInput || display == "0" || display == "Error" {
                display = "0"
                resetNextInput = false
            } else {
                display += "00"
            }
        default:
            if resetNextInput || display == "0" || display == "Error" {
                display = key
                resetNextInput = false
            } else {
                display += key
            }
        }
    }

    private func computeResult() {
        guard let op = pendingOp, let lhs = storedValue, let rhs = Double(display) else { return }
        let res: Double
        switch op {
        case "+": res = lhs + rhs
        case "−": res = lhs - rhs
        case "×": res = lhs * rhs
        case "÷": res = rhs == 0 ? Double.nan : lhs / rhs
        default: res = rhs
        }
        storedValue = res.isNaN || res.isInfinite ? nil : res
        display = formatNumber(res)
    }

    private func formatNumber(_ value: Double) -> String {
        if value.isNaN || value.isInfinite { return "Error" }
        if abs(value) < 1e14 && abs(value.rounded() - value) < 1e-9 {
            return String(Int64(value.rounded()))
        }
        return String(format: "%.7g", value)
    }
}

// MARK: - 3. Floating Study Timer / Pomodoro / Stopwatch

struct TimerOverlayView: View {
    @Binding var isPresented: Bool

    @State private var isCountdown = true
    @State private var presetMinutes = 25
    @State private var remainingSeconds = 25 * 60
    @State private var elapsedSeconds = 0
    @State private var isRunning = false
    @State private var didComplete = false

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var countdownProgress: Double {
        let total = max(1, presetMinutes * 60)
        return max(0, min(1, Double(remainingSeconds) / Double(total)))
    }

    var body: some View {
        VStack(spacing: 9) {
            HStack {
                Label("Study Timer", systemImage: "timer")
                    .font(.caption.weight(.semibold))
                Spacer()
                Button {
                    isPresented = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Picker("Mode", selection: $isCountdown) {
                Text("Focus").tag(true)
                Text("Stopwatch").tag(false)
            }
            .pickerStyle(.segmented)
            .onChange(of: isCountdown) { _, _ in
                isRunning = false
                didComplete = false
            }

            VStack(spacing: 4) {
                Text(formattedTime)
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(didComplete || (isCountdown && remainingSeconds == 0) ? .red : .primary)
                    .accessibilityIdentifier("timer.display")

                if didComplete {
                    Text("Session Complete!")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.red)
                } else if isCountdown {
                    ProgressView(value: countdownProgress)
                        .tint(remainingSeconds < 60 ? .orange : .accentColor)
                }
            }

            if isCountdown {
                HStack(spacing: 5) {
                    ForEach([1, 5, 15, 25, 45], id: \.self) { mins in
                        Button("\(mins)m") {
                            isRunning = false
                            didComplete = false
                            presetMinutes = mins
                            remainingSeconds = mins * 60
                        }
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(
                            presetMinutes == mins ? Color.accentColor.opacity(0.22) : Color(.secondarySystemBackground),
                            in: Capsule()
                        )
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 10) {
                Button {
                    if isCountdown && remainingSeconds <= 0 {
                        remainingSeconds = presetMinutes * 60
                    }
                    didComplete = false
                    isRunning.toggle()
                } label: {
                    Label(isRunning ? "Pause" : "Start", systemImage: isRunning ? "pause.fill" : "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .accessibilityIdentifier("timer.startPause")

                Button {
                    isRunning = false
                    didComplete = false
                    if isCountdown {
                        remainingSeconds = presetMinutes * 60
                    } else {
                        elapsedSeconds = 0
                    }
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("timer.reset")
            }
        }
        .padding(12)
        .frame(width: 244)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.2), radius: 14, y: 6)
        .onReceive(ticker) { _ in
            guard isRunning else { return }
            if isCountdown {
                if remainingSeconds > 1 {
                    remainingSeconds -= 1
                } else {
                    remainingSeconds = 0
                    isRunning = false
                    didComplete = true
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    AudioServicesPlaySystemSound(1005)
                }
            } else {
                elapsedSeconds += 1
            }
        }
    }

    private var formattedTime: String {
        let total = isCountdown ? remainingSeconds : elapsedSeconds
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}

// MARK: - 4. Voice Recording & Playback Bar

struct AudioBarOverlayView: View {
    let noteID: UUID
    let store: LibraryStore
    @ObservedObject var audio: AudioRecorderManager
    @Binding var recordings: [AudioRecordingItem]
    @Binding var isPresented: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Voice Notes", systemImage: "waveform")
                    .font(.caption.weight(.semibold))
                Spacer()
                if audio.isRecording {
                    Text(formatDuration(audio.currentTime))
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(.red)
                }
                Button {
                    isPresented = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 10) {
                Button {
                    let url = store.newRecordingURL(for: noteID)
                    audio.toggleRecording(outputURL: url)
                } label: {
                    Label(audio.isRecording ? "Stop Recording" : "Record", systemImage: audio.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(audio.isRecording ? .red : .accentColor)
                .controlSize(.small)

                Spacer()

                Menu {
                    ForEach([Float(0.75), 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                        Button("\(String(format: "%.2gx", rate))") {
                            audio.setRate(rate)
                        }
                    }
                } label: {
                    Text("\(String(format: "%.2gx", audio.playbackRate))")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(.secondarySystemBackground), in: Capsule())
                }
            }

            if let err = audio.errorMessage {
                Text(err)
                    .font(.caption2)
                    .foregroundStyle(.red)
            }

            if !recordings.isEmpty {
                Divider()
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(recordings) { item in
                            let isThisPlaying = audio.playingRecordingID == item.id && audio.isPlaying
                            HStack(spacing: 8) {
                                Button {
                                    let url = store.recordingURL(filename: item.filename, in: noteID)
                                    audio.togglePlayback(recording: item, url: url)
                                } label: {
                                    Image(systemName: isThisPlaying ? "pause.circle.fill" : "play.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(Color.accentColor)
                                }
                                .buttonStyle(.plain)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.title)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                    Text(audio.playingRecordingID == item.id
                                         ? "\(formatDuration(audio.currentTime)) / \(formatDuration(item.duration))"
                                         : formatDuration(item.duration))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(audio.playingRecordingID == item.id ? Color.accentColor : Color.secondary)
                                }

                                Spacer()

                                Button {
                                    if audio.playingRecordingID == item.id {
                                        audio.stopPlayback()
                                    }
                                    recordings.removeAll { $0.id == item.id }
                                    store.saveRecordings(recordings, for: noteID)
                                    try? FileManager.default.removeItem(at: store.recordingURL(filename: item.filename, in: noteID))
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                .frame(maxHeight: 140)
            }
        }
        .padding(12)
        .frame(width: 280)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.1), lineWidth: 1))
        .shadow(color: .black.opacity(0.2), radius: 14, y: 6)
    }

    private func formatDuration(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}

struct DraggableStudyWidget<Content: View>: View {
    let initialOffset: CGSize
    @ViewBuilder let content: () -> Content

    @State private var offset: CGSize
    @GestureState private var dragDelta: CGSize = .zero

    init(initialOffset: CGSize = .zero, @ViewBuilder content: @escaping () -> Content) {
        self.initialOffset = initialOffset
        self.content = content
        _offset = State(initialValue: initialOffset)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                Capsule()
                    .fill(Color.secondary.opacity(0.55))
                    .frame(width: 44, height: 5)
                Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary.opacity(0.8))
            }
            .frame(width: 136, height: 28)
            .background(
                Capsule()
                    .fill(.ultraThickMaterial)
                    .overlay(Capsule().stroke(Color.primary.opacity(0.16), lineWidth: 1))
            )
            .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
            .padding(.bottom, 5)
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("studyWidget.dragHandle")
            .accessibilityLabel("Drag Study Widget")
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .updating($dragDelta) { value, state, _ in
                        state = value.translation
                    }
                    .onEnded { value in
                        offset.width += value.translation.width
                        offset.height += value.translation.height
                    }
            )
            .onTapGesture(count: 2) {
                withAnimation(.spring(response: 0.25)) {
                    offset = initialOffset
                }
            }

            content()
        }
        .offset(
            x: offset.width + dragDelta.width,
            y: offset.height + dragDelta.height
        )
    }
}
