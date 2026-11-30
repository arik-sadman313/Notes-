import SwiftUI

struct NoteCardView: View {
    let note: NoteMetadata
    let thumbnailURL: URL

    @State private var thumbnailImage: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let thumbnailImage {
                        Image(uiImage: thumbnailImage)
                            .resizable()
                            .scaledToFill()
                    } else {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color(.secondarySystemBackground))
                            .overlay {
                                Image(systemName: note.hasPDF ? "doc.richtext" : "note.text")
                                    .font(.largeTitle)
                                    .foregroundStyle(.secondary)
                            }
                    }
                }
                .frame(height: 190)
                .frame(maxWidth: .infinity)
                .clipped()
                .background(Color.white)
                .cornerRadius(10)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.06), radius: 4, x: 0, y: 2)

                HStack(spacing: 6) {
                    if note.hasPDF {
                        Text("PDF")
                            .font(.caption2.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.ultraThickMaterial, in: Capsule())
                    }
                    if note.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                            .padding(5)
                            .background(.ultraThickMaterial, in: Circle())
                    }
                }
                .padding(8)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(note.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .foregroundStyle(.primary)

                HStack(spacing: 6) {
                    Text("\(note.pageCount) \(note.pageCount == 1 ? "page" : "pages")")
                    Text("·")
                    Text(note.modifiedAt, style: .date)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .task(id: note.modifiedAt) {
            if let data = try? Data(contentsOf: thumbnailURL),
               let img = UIImage(data: data) {
                thumbnailImage = img
            }
        }
    }
}
