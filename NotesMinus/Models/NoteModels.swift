import Foundation
import CoreGraphics

enum PaperTemplate: String, Codable, CaseIterable, Identifiable {
    case blank
    case lined
    case wideLined
    case grid
    case largeGrid
    case dotted
    case cornell
    case musicStaff
    case isometric
    case twoColumn
    case checklist
    case dailyPlanner

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .blank: return "Blank"
        case .lined: return "College Ruled"
        case .wideLined: return "Wide Ruled"
        case .grid: return "Small Grid"
        case .largeGrid: return "Large Grid"
        case .dotted: return "Dotted"
        case .cornell: return "Cornell Notes"
        case .musicStaff: return "Music Staff"
        case .isometric: return "Isometric 3D"
        case .twoColumn: return "Two Column"
        case .checklist: return "Checklist"
        case .dailyPlanner: return "Daily Planner"
        }
    }

    var systemImage: String {
        switch self {
        case .blank: return "doc"
        case .lined, .wideLined: return "line.3.horizontal"
        case .grid, .largeGrid: return "squareshape.split.3x3"
        case .dotted: return "circle.grid.3x3"
        case .cornell: return "rectangle.split.2x1"
        case .musicStaff: return "music.note.list"
        case .isometric: return "cube.transparent"
        case .twoColumn: return "rectangle.split.2x1.fill"
        case .checklist: return "checklist"
        case .dailyPlanner: return "calendar.day.timeline.left"
        }
    }
}

enum PaperTheme: String, Codable, CaseIterable, Identifiable {
    case white
    case cream
    case sepia
    case softBlue
    case dark
    case amoled

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .white: return "White"
        case .cream: return "Cream"
        case .sepia: return "Sepia"
        case .softBlue: return "Sky Paper"
        case .dark: return "Dark Slate"
        case .amoled: return "AMOLED Black"
        }
    }

    var backgroundHex: String {
        switch self {
        case .white: return "#FFFFFF"
        case .cream: return "#FAF6EC"
        case .sepia: return "#F4ECD8"
        case .softBlue: return "#EEF5FC"
        case .dark: return "#1C1C1E"
        case .amoled: return "#000000"
        }
    }

    var lineHex: String {
        switch self {
        case .white: return "#D4DFEC"
        case .cream: return "#DFD5C0"
        case .sepia: return "#D8C9AA"
        case .softBlue: return "#C6DAEE"
        case .dark: return "#3A3A3C"
        case .amoled: return "#2C2C2E"
        }
    }

    var isDark: Bool {
        self == .dark || self == .amoled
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
        case .portrait: return CGSize(width: 768, height: 994)
        case .landscape: return CGSize(width: 994, height: 768)
        }
    }
}

enum ScrollDirectionMode: String, Codable, CaseIterable, Identifiable {
    case vertical
    case horizontal

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .vertical: return "Vertical"
        case .horizontal: return "Horizontal"
        }
    }

    var systemImage: String {
        switch self {
        case .vertical: return "arrow.up.and.down"
        case .horizontal: return "arrow.left.and.right"
        }
    }
}

enum DockPosition: String, Codable, CaseIterable, Identifiable {
    case bottom
    case top
    case left
    case right

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .bottom: return "Bottom"
        case .top: return "Top"
        case .left: return "Left Rail"
        case .right: return "Right Rail"
        }
    }

    var systemImage: String {
        switch self {
        case .bottom: return "dock.rectangle"
        case .top: return "menubar.rectangle"
        case .left: return "sidebar.left"
        case .right: return "sidebar.right"
        }
    }

    var isVertical: Bool {
        self == .left || self == .right
    }
}

enum AppAccentTheme: String, Codable, CaseIterable, Identifiable {
    case blue
    case indigo
    case purple
    case teal
    case green
    case orange
    case pink

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .blue: return "Ocean Blue"
        case .indigo: return "Indigo"
        case .purple: return "Violet"
        case .teal: return "Teal"
        case .green: return "Emerald"
        case .orange: return "Amber"
        case .pink: return "Rose"
        }
    }

    var colorHex: String {
        switch self {
        case .blue: return "#0A84FF"
        case .indigo: return "#5E5CE6"
        case .purple: return "#BF5AF2"
        case .teal: return "#40C8E0"
        case .green: return "#30D158"
        case .orange: return "#FF9F0A"
        case .pink: return "#FF375F"
        }
    }
}

struct AppPreferences: Codable, Equatable {
    static let defaultFavoriteColors: [String] = [
        "#1C1C1E", "#FFFFFF", "#007AFF", "#FF3B30", "#34C759", "#FF9500", "#AF52DE"
    ]

    var defaultTemplate: PaperTemplate = .lined
    var defaultTheme: PaperTheme = .white
    var defaultOrientation: PageOrientation = .portrait
    // Enabled by default so finger, mouse/simulator, and Apple Pencil all write immediately
    var defaultAllowsFingerDrawing: Bool = true
    var scrollDirection: ScrollDirectionMode = .vertical
    var showQuickColorBar: Bool = true
    var dockPosition: DockPosition = .bottom
    var accentTheme: AppAccentTheme = .blue
    var favoriteColorHexes: [String] = AppPreferences.defaultFavoriteColors

    enum CodingKeys: String, CodingKey {
        case defaultTemplate, defaultTheme, defaultOrientation
        case defaultAllowsFingerDrawing, scrollDirection, showQuickColorBar
        case dockPosition, accentTheme, favoriteColorHexes
    }

    init(
        defaultTemplate: PaperTemplate = .lined,
        defaultTheme: PaperTheme = .white,
        defaultOrientation: PageOrientation = .portrait,
        defaultAllowsFingerDrawing: Bool = true,
        scrollDirection: ScrollDirectionMode = .vertical,
        showQuickColorBar: Bool = true,
        dockPosition: DockPosition = .bottom,
        accentTheme: AppAccentTheme = .blue,
        favoriteColorHexes: [String] = ["#1C1C1E", "#FFFFFF", "#007AFF", "#FF3B30", "#34C759", "#FF9500", "#AF52DE"]
    ) {
        self.defaultTemplate = defaultTemplate
        self.defaultTheme = defaultTheme
        self.defaultOrientation = defaultOrientation
        self.defaultAllowsFingerDrawing = defaultAllowsFingerDrawing
        self.scrollDirection = scrollDirection
        self.showQuickColorBar = showQuickColorBar
        self.dockPosition = dockPosition
        self.accentTheme = accentTheme
        self.favoriteColorHexes = favoriteColorHexes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        defaultTemplate = try c.decodeIfPresent(PaperTemplate.self, forKey: .defaultTemplate) ?? .lined
        defaultTheme = try c.decodeIfPresent(PaperTheme.self, forKey: .defaultTheme) ?? .white
        defaultOrientation = try c.decodeIfPresent(PageOrientation.self, forKey: .defaultOrientation) ?? .portrait
        defaultAllowsFingerDrawing = try c.decodeIfPresent(Bool.self, forKey: .defaultAllowsFingerDrawing) ?? true
        scrollDirection = try c.decodeIfPresent(ScrollDirectionMode.self, forKey: .scrollDirection) ?? .vertical
        showQuickColorBar = try c.decodeIfPresent(Bool.self, forKey: .showQuickColorBar) ?? true
        dockPosition = try c.decodeIfPresent(DockPosition.self, forKey: .dockPosition) ?? .bottom
        accentTheme = try c.decodeIfPresent(AppAccentTheme.self, forKey: .accentTheme) ?? .blue
        favoriteColorHexes = try c.decodeIfPresent([String].self, forKey: .favoriteColorHexes) ?? ["#1C1C1E", "#FFFFFF", "#007AFF", "#FF3B30", "#34C759", "#FF9500", "#AF52DE"]
    }

    // Bumped key v2 so previous broken false default does not lock out existing users
    private static let key = "NotesMinus.AppPreferences.v2"

    static func load() -> AppPreferences {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode(AppPreferences.self, from: data) else {
            return AppPreferences()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

enum DocumentKind: String, Codable, Hashable {
    case notebook
    case mindMap
}

struct CoverStyle: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var primaryHex: String
    var secondaryHex: String
    var pattern: String // "classic", "gradient", "minimal", "stripe", "composition", "ribbon", "blueprint", "geometric"

    static let presets: [CoverStyle] = [
        CoverStyle(id: "midnight", name: "Midnight Blue", primaryHex: "#1E3A5F", secondaryHex: "#3A6EA5", pattern: "classic"),
        CoverStyle(id: "forest", name: "Forest Green", primaryHex: "#1F4E3D", secondaryHex: "#3B7A57", pattern: "classic"),
        CoverStyle(id: "burgundy", name: "Crimson Wine", primaryHex: "#6E1D2A", secondaryHex: "#A4384A", pattern: "ribbon"),
        CoverStyle(id: "ochre", name: "Warm Amber", primaryHex: "#B5651D", secondaryHex: "#E09F3E", pattern: "gradient"),
        CoverStyle(id: "lavender", name: "Soft Lavender", primaryHex: "#6B5B95", secondaryHex: "#A29BFE", pattern: "gradient"),
        CoverStyle(id: "slate", name: "Slate Minimal", primaryHex: "#2C2C2E", secondaryHex: "#48484A", pattern: "minimal"),
        CoverStyle(id: "sage", name: "Sage Stripe", primaryHex: "#4A7C59", secondaryHex: "#8FC0A9", pattern: "stripe"),
        CoverStyle(id: "coral", name: "Coral Sunset", primaryHex: "#E05A47", secondaryHex: "#F4A261", pattern: "gradient"),
        CoverStyle(id: "composition", name: "Composition Black", primaryHex: "#212124", secondaryHex: "#E5E5EA", pattern: "composition"),
        CoverStyle(id: "blueprint", name: "Blueprint Indigo", primaryHex: "#123466", secondaryHex: "#4D8FAC", pattern: "blueprint"),
        CoverStyle(id: "terracotta", name: "Terracotta Geo", primaryHex: "#9E3B2B", secondaryHex: "#E79D7C", pattern: "geometric"),
        CoverStyle(id: "nordic", name: "Nordic Teal", primaryHex: "#155E63", secondaryHex: "#76B39D", pattern: "ribbon")
    ]
}

struct CodablePoint: Codable, Hashable {
    var x: CGFloat
    var y: CGFloat

    init(_ point: CGPoint) {
        self.x = point.x
        self.y = point.y
    }

    init(x: CGFloat, y: CGFloat) {
        self.x = x
        self.y = y
    }

    var cgPoint: CGPoint {
        CGPoint(x: x, y: y)
    }
}

enum CustomStrokeStyle: String, Codable, CaseIterable, Identifiable {
    case singleLine
    case dashedLine
    case doubleLine
    case tripleLine
    case wavyLine
    case doubleWavyLine

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .singleLine: return "Line Pen"
        case .dashedLine: return "Dotted"
        case .doubleLine: return "Double"
        case .tripleLine: return "Triple"
        case .wavyLine: return "Wavy"
        case .doubleWavyLine: return "2x Wavy"
        }
    }
}

enum VectorShapeKind: String, Codable, Hashable {
    case polyline
    case line
    case rectangle
    case oval
}

struct CustomStrokeAnnotation: Codable, Identifiable, Hashable {
    var id: UUID
    var style: CustomStrokeStyle
    var shapeKind: VectorShapeKind
    var points: [CodablePoint]
    var colorHex: String
    var lineWidth: CGFloat
    var opacity: CGFloat

    init(
        id: UUID = UUID(),
        style: CustomStrokeStyle,
        shapeKind: VectorShapeKind = .polyline,
        points: [CodablePoint],
        colorHex: String,
        lineWidth: CGFloat = 3.0,
        opacity: CGFloat = 1.0
    ) {
        self.id = id
        self.style = style
        self.shapeKind = shapeKind
        self.points = points
        self.colorHex = colorHex
        self.lineWidth = lineWidth
        self.opacity = opacity
    }
}

struct RevealerAnnotation: Codable, Identifiable, Hashable {
    var id: UUID
    var x: CGFloat
    var y: CGFloat
    var width: CGFloat
    var height: CGFloat
    var colorHex: String
    var isRevealed: Bool

    init(
        id: UUID = UUID(),
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        height: CGFloat,
        colorHex: String = "#3A86FF",
        isRevealed: Bool = false
    ) {
        self.id = id
        self.x = x
        self.y = y
        self.width = max(28, width)
        self.height = max(18, height)
        self.colorHex = colorHex
        self.isRevealed = isRevealed
    }

    var frame: CGRect {
        get { CGRect(x: x, y: y, width: width, height: height) }
        set {
            x = newValue.origin.x
            y = newValue.origin.y
            width = max(28, newValue.size.width)
            height = max(18, newValue.size.height)
        }
    }
}

enum StampKind: String, Codable, CaseIterable, Identifiable {
    case table3x3
    case table4x4
    case table2x5
    case coordinateAxes
    case numberLine
    case rightTriangle
    case equilateralTriangle
    case cube3D
    case cylinder3D
    case benzeneRing
    case hexagon
    case arrowRight
    case doubleArrow
    case calloutBubble
    case starBadge
    case checkmarkBadge

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .table3x3: return "3x3 Table"
        case .table4x4: return "4x4 Table"
        case .table2x5: return "2x5 Table"
        case .coordinateAxes: return "X-Y Axes"
        case .numberLine: return "Number Line"
        case .rightTriangle: return "Right Triangle"
        case .equilateralTriangle: return "Triangle"
        case .cube3D: return "3D Cube"
        case .cylinder3D: return "Cylinder"
        case .benzeneRing: return "Benzene Ring"
        case .hexagon: return "Hexagon"
        case .arrowRight: return "Arrow"
        case .doubleArrow: return "Two-Way Arrow"
        case .calloutBubble: return "Callout"
        case .starBadge: return "Star"
        case .checkmarkBadge: return "Check Badge"
        }
    }

    var category: String {
        switch self {
        case .table3x3, .table4x4, .table2x5:
            return "Tables"
        case .coordinateAxes, .numberLine, .rightTriangle, .equilateralTriangle, .cube3D, .cylinder3D:
            return "Math & Geometry"
        case .benzeneRing, .hexagon:
            return "Chemistry"
        case .arrowRight, .doubleArrow, .calloutBubble, .starBadge, .checkmarkBadge:
            return "Callouts & Badges"
        }
    }

    var defaultSize: CGSize {
        switch self {
        case .table3x3: return CGSize(width: 240, height: 160)
        case .table4x4: return CGSize(width: 280, height: 200)
        case .table2x5: return CGSize(width: 200, height: 220)
        case .coordinateAxes: return CGSize(width: 220, height: 220)
        case .numberLine: return CGSize(width: 260, height: 70)
        case .cube3D, .cylinder3D: return CGSize(width: 150, height: 150)
        case .arrowRight, .doubleArrow: return CGSize(width: 170, height: 56)
        case .calloutBubble: return CGSize(width: 200, height: 120)
        default: return CGSize(width: 140, height: 140)
        }
    }
}

struct StampAnnotation: Codable, Identifiable, Hashable {
    var id: UUID
    var kind: StampKind
    var x: CGFloat
    var y: CGFloat
    var width: CGFloat
    var height: CGFloat
    var colorHex: String
    var lineWidth: CGFloat

    init(
        id: UUID = UUID(),
        kind: StampKind,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat? = nil,
        height: CGFloat? = nil,
        colorHex: String = "#1C1C1E",
        lineWidth: CGFloat = 2.2
    ) {
        let def = kind.defaultSize
        self.id = id
        self.kind = kind
        self.x = x
        self.y = y
        self.width = max(44, width ?? def.width)
        self.height = max(40, height ?? def.height)
        self.colorHex = colorHex
        self.lineWidth = lineWidth
    }

    var frame: CGRect {
        get { CGRect(x: x, y: y, width: width, height: height) }
        set {
            x = newValue.origin.x
            y = newValue.origin.y
            width = max(44, newValue.size.width)
            height = max(40, newValue.size.height)
        }
    }
}

enum DockToolKind: String, Codable, CaseIterable, Identifiable {
    case pen
    case monoline
    case fountainPen
    case pencil
    case watercolor
    case crayon
    case highlighter
    case vectorEraser
    case pixelEraser
    case lasso

    case singleLine
    case dashedLine
    case doubleLine
    case tripleLine
    case wavyLine
    case doubleWavyLine
    case vanishLaser
    case revealer

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .pen: return "Pen"
        case .monoline: return "Monoline"
        case .fountainPen: return "Fountain"
        case .pencil: return "Pencil"
        case .watercolor: return "Watercolor"
        case .crayon: return "Crayon"
        case .highlighter: return "Highlighter"
        case .vectorEraser: return "Stroke Eraser"
        case .pixelEraser: return "Pixel Eraser"
        case .lasso: return "Lasso"
        case .singleLine: return "Single Line"
        case .dashedLine: return "Dotted Line"
        case .doubleLine: return "Double Line"
        case .tripleLine: return "Triple Line"
        case .wavyLine: return "Wavy Line"
        case .doubleWavyLine: return "Double Wavy"
        case .vanishLaser: return "Laser"
        case .revealer: return "Revealer"
        }
    }

    var systemImage: String {
        switch self {
        case .pen: return "pencil.tip"
        case .monoline: return "scribble"
        case .fountainPen: return "paintbrush.pointed"
        case .pencil: return "pencil"
        case .watercolor: return "drop.halffull"
        case .crayon: return "pencil.line"
        case .highlighter: return "highlighter"
        case .vectorEraser: return "eraser"
        case .pixelEraser: return "eraser.fill"
        case .lasso: return "lasso"
        case .singleLine: return "line.diagonal"
        case .dashedLine: return "line.horizontal.3.decrease"
        case .doubleLine: return "equal"
        case .tripleLine: return "line.3.horizontal"
        case .wavyLine: return "water.waves"
        case .doubleWavyLine: return "waveform.path"
        case .vanishLaser: return "laser.burst"
        case .revealer: return "rectangle.inset.filled"
        }
    }

    var isPencilKitTool: Bool {
        switch self {
        case .pen, .monoline, .fountainPen, .pencil, .watercolor, .crayon, .highlighter, .vectorEraser, .pixelEraser, .lasso:
            return true
        case .singleLine, .dashedLine, .doubleLine, .tripleLine, .wavyLine, .doubleWavyLine, .vanishLaser, .revealer:
            return false
        }
    }

    var isInkingPen: Bool {
        switch self {
        case .pen, .monoline, .fountainPen, .pencil, .watercolor, .crayon, .highlighter,
             .singleLine, .dashedLine, .doubleLine, .tripleLine, .wavyLine, .doubleWavyLine:
            return true
        case .vectorEraser, .pixelEraser, .lasso, .vanishLaser, .revealer:
            return false
        }
    }

    var isEraser: Bool {
        self == .vectorEraser || self == .pixelEraser
    }

    var supportsColor: Bool {
        switch self {
        case .vectorEraser, .pixelEraser, .lasso:
            return false
        default:
            return true
        }
    }

    var supportsWidth: Bool {
        self != .lasso
    }

    var supportsColorAndWidth: Bool {
        supportsColor
    }

    var customStrokeStyle: CustomStrokeStyle? {
        switch self {
        case .singleLine: return .singleLine
        case .dashedLine: return .dashedLine
        case .doubleLine: return .doubleLine
        case .tripleLine: return .tripleLine
        case .wavyLine: return .wavyLine
        case .doubleWavyLine: return .doubleWavyLine
        default: return nil
        }
    }
}

struct DockToolSlot: Codable, Identifiable, Equatable {
    var id: UUID
    var kind: DockToolKind
    var colorHex: String
    var width: CGFloat
    var opacity: CGFloat

    init(
        id: UUID = UUID(),
        kind: DockToolKind,
        colorHex: String = "#1C1C1E",
        width: CGFloat = 3.5,
        opacity: CGFloat = 1.0
    ) {
        self.id = id
        self.kind = kind
        self.colorHex = colorHex
        self.width = width
        self.opacity = opacity
    }

    static func defaultSlots() -> [DockToolSlot] {
        [
            DockToolSlot(kind: .pen, colorHex: "#1C1C1E", width: 3.5),
            DockToolSlot(kind: .fountainPen, colorHex: "#0055D4", width: 4.5),
            DockToolSlot(kind: .monoline, colorHex: "#1C1C1E", width: 3.0),
            DockToolSlot(kind: .pencil, colorHex: "#3A3A3C", width: 4.0),
            DockToolSlot(kind: .highlighter, colorHex: "#FFD60A", width: 18.0, opacity: 0.45),
            DockToolSlot(kind: .watercolor, colorHex: "#FF3B30", width: 12.0, opacity: 0.75),
            DockToolSlot(kind: .crayon, colorHex: "#34C759", width: 8.0),
            DockToolSlot(kind: .singleLine, colorHex: "#007AFF", width: 3.0),
            DockToolSlot(kind: .dashedLine, colorHex: "#FF3B30", width: 3.0),
            DockToolSlot(kind: .doubleLine, colorHex: "#007AFF", width: 2.5),
            DockToolSlot(kind: .tripleLine, colorHex: "#AF52DE", width: 2.2),
            DockToolSlot(kind: .wavyLine, colorHex: "#FF9500", width: 2.8),
            DockToolSlot(kind: .doubleWavyLine, colorHex: "#FF2D55", width: 2.4),
            DockToolSlot(kind: .vanishLaser, colorHex: "#FF3B30", width: 6.0),
            DockToolSlot(kind: .revealer, colorHex: "#3A86FF", width: 24.0, opacity: 0.92),
            DockToolSlot(kind: .vectorEraser, colorHex: "#1C1C1E", width: 12.0),
            DockToolSlot(kind: .pixelEraser, colorHex: "#1C1C1E", width: 16.0),
            DockToolSlot(kind: .lasso, colorHex: "#007AFF", width: 2.0)
        ]
    }
}

struct ToolDockState: Codable, Equatable {
    var slots: [DockToolSlot]
    var selectedSlotID: UUID
    var autoShapeEnabled: Bool
    var returnToPenAfterEraser: Bool
    var vanishDuration: Double
    var useSystemToolPicker: Bool
    var hiddenTools: [DockToolKind]
    var lassoRectMode: Bool
    var lassoIncludesAnnotations: Bool

    enum CodingKeys: String, CodingKey {
        case slots, selectedSlotID, autoShapeEnabled, returnToPenAfterEraser
        case vanishDuration, useSystemToolPicker, hiddenTools
        case lassoRectMode, lassoIncludesAnnotations
    }

    init(
        slots: [DockToolSlot] = DockToolSlot.defaultSlots(),
        selectedSlotID: UUID? = nil,
        autoShapeEnabled: Bool = true,
        returnToPenAfterEraser: Bool = false,
        vanishDuration: Double = 2.0,
        useSystemToolPicker: Bool = false,
        hiddenTools: [DockToolKind] = [],
        lassoRectMode: Bool = false,
        lassoIncludesAnnotations: Bool = true
    ) {
        self.slots = slots
        self.selectedSlotID = selectedSlotID ?? (slots.first?.id ?? UUID())
        self.autoShapeEnabled = autoShapeEnabled
        self.returnToPenAfterEraser = returnToPenAfterEraser
        self.vanishDuration = vanishDuration
        self.useSystemToolPicker = useSystemToolPicker
        self.hiddenTools = hiddenTools
        self.lassoRectMode = lassoRectMode
        self.lassoIncludesAnnotations = lassoIncludesAnnotations
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        slots = try c.decodeIfPresent([DockToolSlot].self, forKey: .slots) ?? DockToolSlot.defaultSlots()
        selectedSlotID = try c.decodeIfPresent(UUID.self, forKey: .selectedSlotID) ?? (slots.first?.id ?? UUID())
        autoShapeEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoShapeEnabled) ?? true
        returnToPenAfterEraser = try c.decodeIfPresent(Bool.self, forKey: .returnToPenAfterEraser) ?? false
        vanishDuration = try c.decodeIfPresent(Double.self, forKey: .vanishDuration) ?? 2.0
        useSystemToolPicker = try c.decodeIfPresent(Bool.self, forKey: .useSystemToolPicker) ?? false
        hiddenTools = try c.decodeIfPresent([DockToolKind].self, forKey: .hiddenTools) ?? []
        lassoRectMode = try c.decodeIfPresent(Bool.self, forKey: .lassoRectMode) ?? false
        lassoIncludesAnnotations = try c.decodeIfPresent(Bool.self, forKey: .lassoIncludesAnnotations) ?? true
    }

    var selectedSlot: DockToolSlot {
        slots.first(where: { $0.id == selectedSlotID }) ?? slots[0]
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
    var documentKind: DocumentKind
    var coverStyle: CoverStyle?
    var isLocked: Bool
    var isTrashed: Bool
    var trashedAt: Date?
    var createdAt: Date
    var modifiedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, title, folderID, isFavorite, hasPDF, pageCount
        case defaultTemplate, defaultTheme, documentKind, coverStyle
        case isLocked, isTrashed, trashedAt, createdAt, modifiedAt
    }

    init(
        id: UUID = UUID(),
        title: String,
        folderID: UUID? = nil,
        isFavorite: Bool = false,
        hasPDF: Bool = false,
        pageCount: Int = 1,
        defaultTemplate: PaperTemplate = .lined,
        defaultTheme: PaperTheme = .white,
        documentKind: DocumentKind = .notebook,
        coverStyle: CoverStyle? = nil,
        isLocked: Bool = false,
        isTrashed: Bool = false,
        trashedAt: Date? = nil,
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
        self.documentKind = documentKind
        self.coverStyle = coverStyle
        self.isLocked = isLocked
        self.isTrashed = isTrashed
        self.trashedAt = trashedAt
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        folderID = try c.decodeIfPresent(UUID.self, forKey: .folderID)
        isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        hasPDF = try c.decodeIfPresent(Bool.self, forKey: .hasPDF) ?? false
        pageCount = try c.decodeIfPresent(Int.self, forKey: .pageCount) ?? 1
        defaultTemplate = try c.decodeIfPresent(PaperTemplate.self, forKey: .defaultTemplate) ?? .lined
        defaultTheme = try c.decodeIfPresent(PaperTheme.self, forKey: .defaultTheme) ?? .white
        documentKind = try c.decodeIfPresent(DocumentKind.self, forKey: .documentKind) ?? .notebook
        coverStyle = try c.decodeIfPresent(CoverStyle.self, forKey: .coverStyle)
        isLocked = try c.decodeIfPresent(Bool.self, forKey: .isLocked) ?? false
        isTrashed = try c.decodeIfPresent(Bool.self, forKey: .isTrashed) ?? false
        trashedAt = try c.decodeIfPresent(Date.self, forKey: .trashedAt)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        modifiedAt = try c.decode(Date.self, forKey: .modifiedAt)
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
    var isBold: Bool
    var backgroundHex: String?

    enum CodingKeys: String, CodingKey {
        case id, text, x, y, width, height, fontSize, colorHex, isBold, backgroundHex
    }

    init(
        id: UUID = UUID(),
        text: String = "",
        x: CGFloat,
        y: CGFloat,
        width: CGFloat = 240,
        height: CGFloat = 80,
        fontSize: CGFloat = 18,
        colorHex: String = "#1C1C1E",
        isBold: Bool = false,
        backgroundHex: String? = nil
    ) {
        self.id = id
        self.text = text
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.fontSize = fontSize
        self.colorHex = colorHex
        self.isBold = isBold
        self.backgroundHex = backgroundHex
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        text = try c.decode(String.self, forKey: .text)
        x = try c.decode(CGFloat.self, forKey: .x)
        y = try c.decode(CGFloat.self, forKey: .y)
        width = try c.decode(CGFloat.self, forKey: .width)
        height = try c.decode(CGFloat.self, forKey: .height)
        fontSize = try c.decode(CGFloat.self, forKey: .fontSize)
        colorHex = try c.decode(String.self, forKey: .colorHex)
        isBold = try c.decodeIfPresent(Bool.self, forKey: .isBold) ?? false
        backgroundHex = try c.decodeIfPresent(String.self, forKey: .backgroundHex)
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
    var customStrokes: [CustomStrokeAnnotation]
    var revealers: [RevealerAnnotation]
    var stamps: [StampAnnotation]
    var isBookmarked: Bool
    var pdfDarkFilter: Bool
    var rightNoteMargin: CGFloat

    enum CodingKeys: String, CodingKey {
        case id, kind, width, height, drawingFilename, textBoxes, images
        case customStrokes, revealers, stamps, isBookmarked, pdfDarkFilter, rightNoteMargin
    }

    init(
        id: UUID = UUID(),
        kind: PageKind,
        width: CGFloat,
        height: CGFloat,
        drawingFilename: String? = nil,
        textBoxes: [TextBoxAnnotation] = [],
        images: [ImageAnnotation] = [],
        customStrokes: [CustomStrokeAnnotation] = [],
        revealers: [RevealerAnnotation] = [],
        stamps: [StampAnnotation] = [],
        isBookmarked: Bool = false,
        pdfDarkFilter: Bool = false,
        rightNoteMargin: CGFloat = 0
    ) {
        self.id = id
        self.kind = kind
        self.width = width
        self.height = height
        self.drawingFilename = drawingFilename ?? "drawing_\(id.uuidString).pkdrawing"
        self.textBoxes = textBoxes
        self.images = images
        self.customStrokes = customStrokes
        self.revealers = revealers
        self.stamps = stamps
        self.isBookmarked = isBookmarked
        self.pdfDarkFilter = pdfDarkFilter
        self.rightNoteMargin = rightNoteMargin
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        kind = try container.decode(PageKind.self, forKey: .kind)
        width = try container.decode(CGFloat.self, forKey: .width)
        height = try container.decode(CGFloat.self, forKey: .height)
        drawingFilename = try container.decode(String.self, forKey: .drawingFilename)
        textBoxes = try container.decodeIfPresent([TextBoxAnnotation].self, forKey: .textBoxes) ?? []
        images = try container.decodeIfPresent([ImageAnnotation].self, forKey: .images) ?? []
        customStrokes = try container.decodeIfPresent([CustomStrokeAnnotation].self, forKey: .customStrokes) ?? []
        revealers = try container.decodeIfPresent([RevealerAnnotation].self, forKey: .revealers) ?? []
        stamps = try container.decodeIfPresent([StampAnnotation].self, forKey: .stamps) ?? []
        isBookmarked = try container.decodeIfPresent(Bool.self, forKey: .isBookmarked) ?? false
        pdfDarkFilter = try container.decodeIfPresent(Bool.self, forKey: .pdfDarkFilter) ?? false
        rightNoteMargin = try container.decodeIfPresent(CGFloat.self, forKey: .rightNoteMargin) ?? 0
    }

    var size: CGSize {
        CGSize(width: width + rightNoteMargin, height: height)
    }

    var baseContentSize: CGSize {
        CGSize(width: width, height: height)
    }
}

struct AudioRecordingItem: Codable, Identifiable, Hashable {
    var id: UUID
    var filename: String
    var title: String
    var duration: TimeInterval
    var createdAt: Date

    init(
        id: UUID = UUID(),
        filename: String,
        title: String,
        duration: TimeInterval,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.filename = filename
        self.title = title
        self.duration = duration
        self.createdAt = createdAt
    }
}

struct MindMapNode: Codable, Identifiable, Hashable {
    var id: UUID
    var topic: String
    var colorHex: String
    var isCollapsed: Bool
    var children: [MindMapNode]

    init(
        id: UUID = UUID(),
        topic: String,
        colorHex: String = "#007AFF",
        isCollapsed: Bool = false,
        children: [MindMapNode] = []
    ) {
        self.id = id
        self.topic = topic
        self.colorHex = colorHex
        self.isCollapsed = isCollapsed
        self.children = children
    }

    static func starter(title: String) -> MindMapNode {
        MindMapNode(
            topic: title.isEmpty ? "Main Topic" : title,
            colorHex: "#1C1C1E",
            children: [
                MindMapNode(topic: "Key Idea 1", colorHex: "#007AFF", children: [
                    MindMapNode(topic: "Detail A", colorHex: "#007AFF"),
                    MindMapNode(topic: "Detail B", colorHex: "#007AFF")
                ]),
                MindMapNode(topic: "Key Idea 2", colorHex: "#34C759"),
                MindMapNode(topic: "Questions", colorHex: "#FF9500")
            ]
        )
    }
}

struct FlashcardItem: Codable, Identifiable, Hashable {
    var id: UUID
    var front: String
    var back: String
    var isStarred: Bool
    var createdAt: Date

    init(
        id: UUID = UUID(),
        front: String,
        back: String,
        isStarred: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.front = front
        self.back = back
        self.isStarred = isStarred
        self.createdAt = createdAt
    }
}

struct FlashcardDeck: Codable, Identifiable, Hashable {
    var id: UUID
    var title: String
    var cards: [FlashcardItem]
    var createdAt: Date
    var modifiedAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        cards: [FlashcardItem] = [],
        createdAt: Date = Date(),
        modifiedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.cards = cards
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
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
        case .pan: return "Select"
        case .text: return "Text"
        }
    }

    var systemImage: String {
        switch self {
        case .draw: return "pencil.tip"
        case .pan: return "hand.point.up.left"
        case .text: return "textbox"
        }
    }
}

enum LibraryFilter: Hashable {
    case all
    case favorites
    case pdfs
    case mindMaps
    case flashcards
    case trash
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
