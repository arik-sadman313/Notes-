import SwiftUI

struct StampPickerSheet: View {
    let defaultColorHex: String
    var onDarkPaper: Bool = false
    let onSelectStamp: (StampKind, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedColorHex: String = "#1C1C1E"

    private let colorPalette: [(name: String, hex: String)] = [
        ("White", "#FFFFFF"),
        ("Black", "#1C1C1E"),
        ("Blue", "#007AFF"),
        ("Crimson", "#FF3B30"),
        ("Emerald", "#34C759"),
        ("Indigo", "#5856D6"),
        ("Amber", "#FF9500")
    ]

    private let categories = ["Tables", "Math & Geometry", "Chemistry", "Callouts & Badges"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Stroke Color")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(colorPalette, id: \.hex) { item in
                                    Button {
                                        selectedColorHex = item.hex
                                    } label: {
                                        Circle()
                                            .fill(Color(UIColor(hex: item.hex)))
                                            .frame(width: 28, height: 28)
                                            .overlay(
                                                Circle()
                                                    .stroke(selectedColorHex == item.hex ? Color.accentColor : Color.primary.opacity(0.28), lineWidth: selectedColorHex == item.hex ? 3 : 1)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(.horizontal)

                    ForEach(categories, id: \.self) { category in
                        let items = StampKind.allCases.filter { $0.category == category }
                        if !items.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(category)
                                    .font(.headline)
                                    .padding(.horizontal)

                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 112, maximum: 145), spacing: 12)], spacing: 12) {
                                    ForEach(items) { kind in
                                        Button {
                                            onSelectStamp(kind, selectedColorHex)
                                            dismiss()
                                        } label: {
                                            VStack(spacing: 8) {
                                                StampPreviewThumbnail(
                                                    kind: kind,
                                                    colorHex: selectedColorHex,
                                                    useDarkAdaptive: (colorScheme == .dark)
                                                )
                                                .frame(width: 78, height: 62)

                                                Text(kind.displayName)
                                                    .font(.caption.weight(.medium))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                            }
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 12)
                                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }
                }
                .padding(.vertical)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Shapes, Tables & Diagrams")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                if onDarkPaper && UIColor(hex: defaultColorHex).perceivedLuminance < 0.16 {
                    selectedColorHex = "#FFFFFF"
                } else {
                    selectedColorHex = defaultColorHex
                }
            }
        }
    }
}

private struct StampPreviewThumbnail: View {
    let kind: StampKind
    let colorHex: String
    let useDarkAdaptive: Bool

    var body: some View {
        Image(uiImage: renderThumbnail())
            .resizable()
            .scaledToFit()
    }

    private func renderThumbnail() -> UIImage {
        let size = CGSize(width: 96, height: 74)
        let stamp = StampAnnotation(kind: kind, x: 0, y: 0, width: size.width, height: size.height, colorHex: colorHex, lineWidth: 2.4)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 8, dy: 6)
            StampRenderer.draw(stamp, in: rect, context: ctx.cgContext, onDarkPaper: useDarkAdaptive)
        }
    }
}
