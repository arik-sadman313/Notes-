import SwiftUI

struct NotebookCoverView: View {
    let title: String
    let cover: CoverStyle

    var body: some View {
        ZStack(alignment: .leading) {
            LinearGradient(
                colors: [
                    Color(UIColor(hex: cover.primaryHex)),
                    Color(UIColor(hex: cover.secondaryHex))
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if cover.pattern == "classic" || cover.pattern == "composition" {
                Rectangle()
                    .fill(Color.black.opacity(0.28))
                    .frame(width: 20)
                Rectangle()
                    .fill(Color.white.opacity(0.18))
                    .frame(width: 2)
                    .padding(.leading, 20)
            } else if cover.pattern == "stripe" {
                HStack(spacing: 12) {
                    Spacer()
                    Rectangle()
                        .fill(Color.white.opacity(0.18))
                        .frame(width: 14)
                    Rectangle()
                        .fill(Color.white.opacity(0.1))
                        .frame(width: 6)
                }
                .padding(.trailing, 18)
            } else if cover.pattern == "ribbon" {
                HStack {
                    Spacer()
                    VStack(spacing: 0) {
                        Rectangle()
                            .fill(Color.white.opacity(0.26))
                            .frame(width: 14, height: 68)
                        Spacer()
                    }
                    .padding(.trailing, 20)
                }
            } else if cover.pattern == "blueprint" {
                Canvas { ctx, size in
                    let step: CGFloat = 20
                    var path = Path()
                    var x: CGFloat = step
                    while x < size.width {
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: size.height))
                        x += step
                    }
                    var y: CGFloat = step
                    while y < size.height {
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: size.width, y: y))
                        y += step
                    }
                    ctx.stroke(path, with: .color(.white.opacity(0.14)), lineWidth: 0.75)
                }
            } else if cover.pattern == "geometric" {
                Canvas { ctx, size in
                    var tri = Path()
                    tri.move(to: CGPoint(x: size.width * 0.4, y: 0))
                    tri.addLine(to: CGPoint(x: size.width, y: 0))
                    tri.addLine(to: CGPoint(x: size.width, y: size.height * 0.55))
                    tri.closeSubpath()
                    ctx.fill(tri, with: .color(.white.opacity(0.14)))
                }
            }

            if cover.pattern == "composition" {
                VStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.white.opacity(0.9))
                        .frame(width: 86, height: 42)
                        .overlay(
                            VStack(spacing: 5) {
                                Rectangle().fill(Color.gray.opacity(0.4)).frame(height: 1)
                                Rectangle().fill(Color.gray.opacity(0.4)).frame(height: 1)
                            }
                            .padding(.horizontal, 10)
                        )
                        .padding(.top, 20)
                        .padding(.leading, 18)
                    Spacer()
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Spacer()
                Text(title)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(3)
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.white.opacity(0.6))
                    .frame(width: 36, height: 3)
            }
            .padding(16)
            .padding(.leading, (cover.pattern == "classic" || cover.pattern == "composition") ? 14 : 0)
        }
    }
}

struct CoverPickerSheet: View {
    let note: NoteMetadata
    let onSelect: (CoverStyle?) -> Void

    @Environment(\.dismiss) private var dismiss

    private let columns = [
        GridItem(.adaptive(minimum: 110, maximum: 150), spacing: 14)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 16) {
                    Button {
                        onSelect(nil)
                        dismiss()
                    } label: {
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 10)
                                .fill(Color(.secondarySystemBackground))
                                .frame(height: 145)
                                .overlay {
                                    VStack(spacing: 6) {
                                        Image(systemName: "doc.text.image")
                                            .font(.title2)
                                        Text("Page Preview")
                                            .font(.caption.weight(.medium))
                                    }
                                    .foregroundStyle(.secondary)
                                }
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(note.coverStyle == nil ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: note.coverStyle == nil ? 2.5 : 1)
                                )

                            Text("No Cover")
                                .font(.caption)
                                .foregroundStyle(.primary)
                        }
                    }
                    .buttonStyle(.plain)

                    ForEach(CoverStyle.presets) { preset in
                        Button {
                            onSelect(preset)
                            dismiss()
                        } label: {
                            VStack(spacing: 6) {
                                NotebookCoverView(title: note.title, cover: preset)
                                    .frame(height: 145)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10)
                                            .stroke(note.coverStyle?.id == preset.id ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: note.coverStyle?.id == preset.id ? 2.5 : 1)
                                    )

                                Text(preset.name)
                                    .font(.caption)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(20)
            }
            .navigationTitle("Choose Cover")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
