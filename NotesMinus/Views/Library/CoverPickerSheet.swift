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

            if cover.pattern == "classic" {
                Rectangle()
                    .fill(Color.black.opacity(0.22))
                    .frame(width: 18)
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
            .padding(.leading, cover.pattern == "classic" ? 14 : 0)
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
