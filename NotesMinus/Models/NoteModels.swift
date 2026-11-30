import Foundation
import CoreGraphics

enum PaperTemplate: String, Codable, CaseIterable, Identifiable {
    case blank
    case lined
    case grid
    case dotted
    case cornell

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .blank: return "Blank"
        case .lined: return "Lined"
        case .grid: return "Grid"
        case .dotted: return "Dotted"
        case .cornell: return "Cornell"
        }
    }

    var systemImage: String {
        switch self {
        case .blank: return "doc"
        case .lined: return "line.3.horizontal"
        case .grid: return "squareshape.split.3x3"
        case .dotted: return "circle.grid.3x3"
        case .cornell: return "rectangle.split.2x1"
        }
    }
}

enum PaperTheme: String, Codable, CaseIterable, Identifiable {
    case white
    case cream
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .white: return "White"
        case .cream: return "Cream"
        case .dark: return "Dark"
        }
    }

    var backgroundHex: String {
        switch self {
        case .white: return "#FFFFFF"
        case .cream: return "#FAF6EC"
        case .dark: return "#1C1C1E"
        }
    }

    var lineHex: String {
        switch self {
        case .white: return "#D9E1EC"
        case .cream: return "#DFD6C3"
        case .dark: return "#3A3A3C"
        }
    }
}

enum PageOrientation: String, Codable, CaseIterable, Identifiable {
    case portrait
    case landscape

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .portrait: return "Portrait"
        case .landscape: return "Landscape"
        }
    }

    var pageSize: CGSize {
        switch self {
        case .portrait: return CGSize(width: 768, height: 994) // US Letter scaled to 768pt width
        case .landscape: return CGSize(width: 994, height: 768)
        }
    }
}

struct Folder: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var colorHex: String
    var createdAt: Date

    init(id: UUID = UUID(), name: String, colorHex: String = "#007AFF", createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.createdAt = createdAt
    }
}

struct NoteMetadata: Codable, Identifiable, Hashable {
    var id: UUID
    var title: String
    var folderID: UUID?
    var isFavorite: Bool
    var hasPDF: Bool
    var pageCount: Int
    var defaultTemplate: PaperTemplate
    var defaultTheme: PaperTheme
    var createdAt: Date
    var modifiedAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        folderID: UUID? = nil,
        isFavorite: Bool = false,
        hasPDF: Bool = false,
        pageCount: Int = 1,
        defaultTemplate: PaperTemplate = .lined,
        defaultTheme: PaperTheme = .white,
        createdAt: Date = Date(),
        modifiedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.folderID = folderID
        self.isFavorite = isFavorite
        self.hasPDF = hasPDF
        self.pageCount = pageCount
        self.defaultTemplate = defaultTemplate
        self.defaultTheme = defaultTheme
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
    }
}

struct LibraryIndex: Codable {
    var folders: [Folder]
    var notes: [NoteMetadata]

    init(folders: [Folder] = [], notes: [NoteMetadata] = []) {
        self.folders = folders
        self.notes = notes
    }
}

struct TextBoxAnnotation: Codable, Identifiable, Hashable {
    var id: UUID
    var text: String
    var x: CGFloat
    var y: CGFloat
    var width: CGFloat
    var height: CGFloat
    var fontSize: CGFloat
    var colorHex: String

    init(
        id: UUID = UUID(),
        text: String = "Tap to edit",
        x: CGFloat,
        y: CGFloat,
        width: CGFloat = 240,
        height: CGFloat = 80,
        fontSize: CGFloat = 18,
        colorHex: String = "#1C1C1E"
    ) {
        self.id = id
        self.text = text
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.fontSize = fontSize
        self.colorHex = colorHex
    }

    var frame: CGRect {
        get { CGRect(x: x, y: y, width: width, height: height) }
        set {
            x = newValue.origin.x
            y = newValue.origin.y
            width = max(80, newValue.size.width)
            height = max(44, newValue.size.height)
        }
    }
}

struct ImageAnnotation: Codable, Identifiable, Hashable {
    var id: UUID
    var filename: String
    var x: CGFloat
    var y: CGFloat
    var width: CGFloat
    var height: CGFloat

    init(
        id: UUID = UUID(),
        filename: String,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat = 240,
        height: CGFloat = 180
    ) {
        self.id = id
        self.filename = filename
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    var frame: CGRect {
        get { CGRect(x: x, y: y, width: width, height: height) }
        set {
            x = newValue.origin.x
            y = newValue.origin.y
            width = max(48, newValue.size.width)
            height = max(48, newValue.size.height)
        }
    }
}

enum PageKind: Codable, Hashable {
    case note(template: PaperTemplate, theme: PaperTheme)
    case pdf(pdfFilename: String, pageIndex: Int)
}

struct NotePage: Codable, Identifiable, Hashable {
    var id: UUID
    var kind: PageKind
    var width: CGFloat
    var height: CGFloat
    var drawingFilename: String
    var textBoxes: [TextBoxAnnotation]
    var images: [ImageAnnotation]

    init(
        id: UUID = UUID(),
        kind: PageKind,
        width: CGFloat,
        height: CGFloat,
        drawingFilename: String? = nil,
        textBoxes: [TextBoxAnnotation] = [],
        images: [ImageAnnotation] = []
    ) {
        self.id = id
        self.kind = kind
        self.width = width
        self.height = height
        self.drawingFilename = drawingFilename ?? "drawing_\(id.uuidString).pkdrawing"
        self.textBoxes = textBoxes
        self.images = images
    }

    var size: CGSize {
        CGSize(width: width, height: height)
    }
}

enum EditorToolMode: String, CaseIterable, Identifiable {
    case draw
    case pan
    case text

    var id: String { rawValue }

    var label: String {
        switch self {
        case .draw: return "Draw"
        case .pan: return "Pan"
        case .text: return "Text"
        }
    }

    var systemImage: String {
        switch self {
        case .draw: return "pencil.tip"
        case .pan: return "hand.draw"
        case .text: return "textbox"
        }
    }
}

enum LibraryFilter: Hashable {
    case all
    case favorites
    case pdfs
    case folder(UUID)
}

enum SortOption: String, CaseIterable, Identifiable {
    case modifiedDesc
    case createdDesc
    case titleAsc

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .modifiedDesc: return "Last Modified"
        case .createdDesc: return "Date Created"
        case .titleAsc: return "Title (A–Z)"
        }
    }
}
