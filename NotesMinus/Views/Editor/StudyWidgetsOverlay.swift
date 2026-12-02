import SwiftUI
import PencilKit

// MARK: - 1. Floating Draft Scratchpad

struct ScratchpadOverlayView: View {
    @Binding var isPresented: Bool
    var onInsertToPage: ((UIImage) -> Void)? = nil

    @State private var canvasView = PKCanvasView()
    @State private var selectedHex: String = "#1C1C1E"
    @State private var isDarkPaper: Bool = false

    private let colors = ["#1C1C1E", "#007AFF", "#FF3B30", "#34C759"]

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Label("Scratchpad", systemImage: "scribble.variable")
                    .font(.caption.weight(.semibold))

                Spacer()

                HStack(spacing: 6) {
                    ForEach(colors, id: \.self) { hex in
                        Button {
                            selectedHex = hex
                        } label: {
                            Circle()
                                .fill(Color(UIColor(hex: hex)))
                                .frame(width: 15, height: 15)
                                .overlay(
                                    Circle().stroke(
                                        selectedHex == hex ? Color.accentColor : Color.primary.opacity(0.35),
                                        lineWidth: selectedHex == hex ? 2.2 : 1
                                    )
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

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
                    .help("Insert Sketch onto Page")
                }

                Button {
                    canvasView.drawing = PKDrawing()
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Button {
                    isPresented = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
            }

            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(isDarkPaper ? Color(white: 0.14) : Color(red: 0.99, green: 0.985, blue: 0.96))

                VStack(spacing: 22) {
                    ForEach(0..<7, id: \.self) { _ in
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
                    isDarkPaper: isDarkPaper
                )
            }
            .frame(height: 190)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.15)))
        }
        .padding(12)
        .frame(width: 290)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
    }
}

private struct ScratchpadCanvasRepresentable: UIViewRepresentable {
    @Binding var canvasView: PKCanvasView
    let inkColor: UIColor
    let isDarkPaper: Bool

    func makeUIView(context: Context) -> PKCanvasView {
        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
        canvasView.drawingPolicy = .anyInput
        canvasView.overrideUserInterfaceStyle = isDarkPaper ? .dark : .light
        canvasView.tool = PKInkingTool(.pen, color: inkColor, width: 3.0)
        return canvasView
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        uiView.drawingPolicy = .anyInput
        uiView.overrideUserInterfaceStyle = isDarkPaper ? .dark : .light
        uiView.tool = PKInkingTool(.pen, color: inkColor, width: 3.0)
    }
}

// MARK: - 2. Floating Scientific Calculator

struct CalculatorOverlayView: View {
    @Binding var isPresented: Bool

    @State private var display = "0"
    @State private var storedValue: Double?
    @State private var pendingOp: String?
    @State private var resetNextInput = false

    private let rows: [[String]] = [
        ["C", "±", "%", "÷"],
        ["7", "8", "9", "×"],
        ["4", "5", "6", "−"],
        ["1", "2", "3", "+"],
        ["0", ".", "√", "="]
    ]

    var body: some View {
        VStack(spacing: 8) {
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
            }

            HStack {
                Spacer()
                Text(display)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 10))

            ForEach(rows, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(row, id: \.self) { key in
                        Button {
                            handleKey(key)
                        } label: {
                            Text(key)
                                .font(.system(size: 16, weight: .semibold))
                                .frame(maxWidth: .infinity, minHeight: 34)
                                .background(buttonColor(for: key), in: RoundedRectangle(cornerRadius: 8))
                                .foregroundStyle(isOperator(key) ? Color.white : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 240)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.1), lineWidth: 1))
        .shadow(color: .black.opacity(0.2), radius: 14, y: 6)
    }

    private func isOperator(_ key: String) -> Bool {
        ["÷", "×", "−", "+", "="].contains(key)
    }

    private func buttonColor(for key: String) -> Color {
        if key == "=" { return .accentColor }
        if isOperator(key) { return .orange }
        if ["C", "±", "%", "√"].contains(key) { return Color(.tertiarySystemFill) }
        return Color(.secondarySystemBackground)
    }

    private func handleKey(_ key: String) {
        switch key {
        case "C":
            display = "0"
            storedValue = nil
            pendingOp = nil
            resetNextInput = false
        case "±":
            if let val = Double(display) {
                display = formatNumber(-val)
            }
        case "√":
            if let val = Double(display), val >= 0 {
                display = formatNumber(sqrt(val))
                resetNextInput = true
            }
        case "%":
            if let val = Double(display) {
                display = formatNumber(val / 100.0)
                resetNextInput = true
            }
        case "+", "−", "×", "÷":
            if let current = Double(display) {
                storedValue = current
                pendingOp = key
                resetNextInput = true
            }
        case "=":
            computeResult()
            pendingOp = nil
            resetNextInput = true
        case ".":
            if resetNextInput {
                display = "0."
                resetNextInput = false
            } else if !display.contains(".") {
                display += "."
            }
        default:
            if resetNextInput || display == "0" {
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
        case "÷": res = rhs == 0 ? 0 : lhs / rhs
        default: res = rhs
        }
        storedValue = res
        display = formatNumber(res)
    }

    private func formatNumber(_ value: Double) -> String {
        if value.isNaN || value.isInfinite { return "Error" }
        if abs(value.rounded() - value) < 1e-9 {
            return String(Int(value.rounded()))
        }
        return String(format: "%.6g", value)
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

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 10) {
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
            }

            Picker("Mode", selection: $isCountdown) {
                Text("Focus").tag(true)
                Text("Stopwatch").tag(false)
            }
            .pickerStyle(.segmented)

            Text(formattedTime)
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isCountdown && remainingSeconds == 0 ? .red : .primary)

            if isCountdown {
                HStack(spacing: 6) {
                    ForEach([5, 15, 25, 45], id: \.self) { mins in
                        Button("\(mins)m") {
                            isRunning = false
                            presetMinutes = mins
                            remainingSeconds = mins * 60
                        }
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            presetMinutes == mins ? Color.accentColor.opacity(0.2) : Color(.secondarySystemBackground),
                            in: Capsule()
                        )
                    }
                }
            }

            HStack(spacing: 10) {
                Button {
                    isRunning.toggle()
                } label: {
                    Label(isRunning ? "Pause" : "Start", systemImage: isRunning ? "pause.fill" : "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button {
                    isRunning = false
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
            }
        }
        .padding(12)
        .frame(width: 235)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.1), lineWidth: 1))
        .shadow(color: .black.opacity(0.2), radius: 14, y: 6)
        .onReceive(ticker) { _ in
            guard isRunning else { return }
            if isCountdown {
                if remainingSeconds > 0 {
                    remainingSeconds -= 1
                } else {
                    isRunning = false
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
                                    Text(formatDuration(item.duration))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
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
    @ViewBuilder let content: () -> Content

    @State private var offset: CGSize = .zero
    @GestureState private var dragDelta: CGSize = .zero

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Color.clear
                    .frame(height: 18)
                    .contentShape(Rectangle())
                Capsule()
                    .fill(Color.secondary.opacity(0.45))
                    .frame(width: 42, height: 4)
            }
            .gesture(
                DragGesture()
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
                    offset = .zero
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
