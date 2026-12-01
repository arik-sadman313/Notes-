import SwiftUI
import PencilKit

// MARK: - Floating Scratchpad / Draft Paper

struct ScratchpadOverlayView: View {
    @Binding var isPresented: Bool
    @State private var canvasView = PKCanvasView()
    @State private var selectedColor: UIColor = .label

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Draft Scratchpad", systemImage: "scribble.variable")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("Clear") {
                    canvasView.drawing = PKDrawing()
                }
                .font(.caption.weight(.semibold))
                Button {
                    isPresented = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(.tertiarySystemBackground))

            Divider()

            ScratchpadCanvasRepresentable(canvasView: $canvasView, inkColor: selectedColor)
                .frame(width: 320, height: 240)
                .background(Color(.systemBackground))

            Divider()

            HStack(spacing: 12) {
                ForEach([UIColor.label, .systemBlue, .systemRed, .systemGreen], id: \.self) { color in
                    Button {
                        selectedColor = color
                    } label: {
                        Circle()
                            .fill(Color(color))
                            .frame(width: 20, height: 20)
                            .overlay(Circle().stroke(selectedColor == color ? Color.accentColor : Color.clear, lineWidth: 2))
                    }
                }
                Spacer()
                Button {
                    canvasView.undoManager?.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(.tertiarySystemBackground))
        }
        .frame(width: 320)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.2), radius: 14, y: 6)
    }
}

private struct ScratchpadCanvasRepresentable: UIViewRepresentable {
    @Binding var canvasView: PKCanvasView
    let inkColor: UIColor

    func makeUIView(context: Context) -> PKCanvasView {
        canvasView.drawingPolicy = .anyInput
        canvasView.backgroundColor = .clear
        canvasView.tool = PKInkingTool(.pen, color: inkColor, width: 3)
        return canvasView
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        uiView.tool = PKInkingTool(.pen, color: inkColor, width: 3)
    }
}

// MARK: - Floating Calculator

struct CalculatorOverlayView: View {
    @Binding var isPresented: Bool

    @State private var display = "0"
    @State private var storedValue: Double?
    @State private var pendingOp: String?
    @State private var resetOnNextDigit = false

    private let rows: [[String]] = [
        ["C", "√", "x²", "÷"],
        ["7", "8", "9", "×"],
        ["4", "5", "6", "−"],
        ["1", "2", "3", "+"],
        ["0", ".", "±", "="]
    ]

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Label("Calculator", systemImage: "plus.forwardslash.minus")
                    .font(.subheadline.weight(.semibold))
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
                    .font(.system(size: 28, weight: .semibold, design: .rounded).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .padding(10)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))

            ForEach(rows, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { key in
                        Button {
                            handleKey(key)
                        } label: {
                            Text(key)
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(buttonColor(key), in: RoundedRectangle(cornerRadius: 9))
                                .foregroundStyle(isAccentKey(key) ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 260)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.primary.opacity(0.1), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.2), radius: 14, y: 6)
    }

    private func isAccentKey(_ key: String) -> Bool {
        ["÷", "×", "−", "+", "="].contains(key)
    }

    private func buttonColor(_ key: String) -> Color {
        if isAccentKey(key) { return Color.accentColor }
        if ["C", "√", "x²", "±"].contains(key) { return Color(.tertiarySystemFill) }
        return Color(.secondarySystemBackground)
    }

    private func handleKey(_ key: String) {
        switch key {
        case "C":
            display = "0"
            storedValue = nil
            pendingOp = nil
            resetOnNextDigit = false
        case "±":
            if let val = Double(display) {
                display = formatNumber(-val)
            }
        case "√":
            if let val = Double(display), val >= 0 {
                display = formatNumber(sqrt(val))
                resetOnNextDigit = true
            }
        case "x²":
            if let val = Double(display) {
                display = formatNumber(val * val)
                resetOnNextDigit = true
            }
        case "÷", "×", "−", "+":
            computePending()
            storedValue = Double(display)
            pendingOp = key
            resetOnNextDigit = true
        case "=":
            computePending()
            pendingOp = nil
            resetOnNextDigit = true
        case ".":
            if resetOnNextDigit {
                display = "0."
                resetOnNextDigit = false
            } else if !display.contains(".") {
                display += "."
            }
        default:
            if resetOnNextDigit || display == "0" {
                display = key
                resetOnNextDigit = false
            } else {
                display += key
            }
        }
    }

    private func computePending() {
        guard let op = pendingOp, let lhs = storedValue, let rhs = Double(display) else { return }
        let res: Double
        switch op {
        case "+": res = lhs + rhs
        case "−": res = lhs - rhs
        case "×": res = lhs * rhs
        case "÷": res = rhs == 0 ? 0 : lhs / rhs
        default: res = rhs
        }
        display = formatNumber(res)
        storedValue = res
    }

    private func formatNumber(_ val: Double) -> String {
        if val.rounded() == val && abs(val) < 1e12 {
            return String(Int(val))
        }
        return String(format: "%.6g", val)
    }
}

// MARK: - Study Timer / Stopwatch Overlay

struct TimerOverlayView: View {
    @Binding var isPresented: Bool

    @State private var mode = 0 // 0 = Countdown, 1 = Stopwatch
    @State private var presetMinutes = 25
    @State private var remainingSeconds = 25 * 60
    @State private var elapsedSeconds = 0
    @State private var isRunning = false

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Label("Study Timer", systemImage: "timer")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button {
                    isPresented = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
            }

            Picker("Mode", selection: $mode) {
                Text("Timer").tag(0)
                Text("Stopwatch").tag(1)
            }
            .pickerStyle(.segmented)
            .onChange(of: mode) { _, _ in
                isRunning = false
            }

            Text(formatSeconds(mode == 0 ? remainingSeconds : elapsedSeconds))
                .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())

            if mode == 0 && !isRunning {
                HStack(spacing: 8) {
                    ForEach([5, 15, 25, 45], id: \.self) { mins in
                        Button("\(mins)m") {
                            presetMinutes = mins
                            remainingSeconds = mins * 60
                        }
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(presetMinutes == mins ? Color.accentColor.opacity(0.2) : Color(.secondarySystemBackground), in: Capsule())
                    }
                }
            }

            HStack(spacing: 14) {
                Button {
                    isRunning.toggle()
                } label: {
                    Label(isRunning ? "Pause" : "Start", systemImage: isRunning ? "pause.fill" : "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    isRunning = false
                    if mode == 0 {
                        remainingSeconds = presetMinutes * 60
                    } else {
                        elapsedSeconds = 0
                    }
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(14)
        .frame(width: 250)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.primary.opacity(0.1), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.2), radius: 14, y: 6)
        .onReceive(ticker) { _ in
            guard isRunning else { return }
            if mode == 0 {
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

    private func formatSeconds(_ total: Int) -> String {
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}

// MARK: - Notebook Audio Bar & Recordings Sheet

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
                    .font(.subheadline.weight(.semibold))
                Spacer()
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
                    Label(
                        audio.isRecording ? "Stop (\(formatDuration(audio.currentTime)))" : "Record",
                        systemImage: audio.isRecording ? "stop.circle.fill" : "mic.circle.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(audio.isRecording ? .red : .accentColor)

                Spacer()

                Menu("\(String(format: "%.2gx", audio.playbackRate))") {
                    ForEach([Float(0.75), 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                        Button("\(String(format: "%.2gx", rate))") {
                            audio.setRate(rate)
                        }
                    }
                }
                .font(.caption.weight(.semibold))
            }

            if recordings.isEmpty {
                Text("No recordings in this note yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(recordings) { item in
                            HStack {
                                Button {
                                    let url = store.recordingURL(filename: item.filename, in: noteID)
                                    audio.togglePlayback(recording: item, url: url)
                                } label: {
                                    Image(systemName: (audio.isPlaying && audio.playingRecordingID == item.id) ? "pause.fill" : "play.fill")
                                        .frame(width: 24)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                    Text(formatDuration(item.duration))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button(role: .destructive) {
                                    let url = store.recordingURL(filename: item.filename, in: noteID)
                                    try? FileManager.default.removeItem(at: url)
                                    recordings.removeAll { $0.id == item.id }
                                    store.saveRecordings(recordings, for: noteID)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
                .frame(maxHeight: 160)
            }
        }
        .padding(14)
        .frame(width: 300)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.primary.opacity(0.1), lineWidth: 1)
        )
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
