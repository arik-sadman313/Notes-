# Notes-

A clean-room iPadOS & iOS 17+ clone of the non-AI, non-paywall features of Notes+: unlimited notebooks, PDF markup, custom pens, study widgets, mind mapping, flashcards, audio notes, and local Wi-Fi import — built purely with Apple's native frameworks (`SwiftUI`, `UIKit`, `PencilKit`, `PDFKit`, `PhotosUI`, `AVFoundation`, `LocalAuthentication`, `Network`).

## Features

- **Library & Organization**: Color-coded Folders, quick-create studio tiles, Favorites, PDFs, Mind Maps, Flashcards, Recently Deleted (Trash recovery), search, sort (Last Modified, Date Created, Title), 12 realistic Notebook Cover styles, Preferences sheet (App Accent Theme, Toolbar Position, Editable Quick Ink Swatches), and Document Passcode + Face ID / Touch ID lock.
- **Note Taking & Custom Pens (`PencilKit` + Custom Vector Ink)**:
  - **Customizable Dockable Toolbar**: Pin the floating dock to **Bottom, Top, Left, or Right** (great for left- or right-handed workflows), hide/show individual tools, pin favorite ink swatches, **Lock Pinch Zoom**, toggle **1-Tap Full-Screen Focus Mode**, and jump pages with inline `<` / `>` / `+ Page` controls.
  - Built-in **Pen, Fountain Pen, Monoline, Pencil, Watercolor, Crayon, Highlighter, Stroke/Pixel Erasers, Advanced Lasso, and Ruler** (finger, mouse/trackpad, and Apple Pencil all work out of the box, with a 1-tap Pencil-Only palm-rejection toggle and Apple Pencil double-tap eraser switch).
  - **Notes+-Style Multi-Layer Lasso Tool**: Select via **Freehand loop or Rectangle marquee** across PencilKit strokes, custom vector ink, revealers, text boxes, stamps, and images — drag to move, drag the corner handle to resize, **Recolor in 1 tap**, **Copy / Cut / Paste across pages**, **Duplicate**, **Delete**, or capture a **Freeform / Rectangular Screenshot** (copy image, share PNG, or insert cutout directly onto the page).
  - Specialty pens: **Single Line, Dotted/Dashed, Double Line, Triple Line, Wavy, Double Wavy**, **Vanish/Laser Pointer**, and **Revealer Study Tape** (tap to toggle, Cover All / Reveal All / Clear All active-recall menu).
  - **Shapes, Tables & Academic Stamps**: Insert vector `3x3`/`4x4`/`2x5` Tables, Coordinate X-Y Axes, Number Lines, 3D Cube/Cylinder, Triangles, Benzene Ring, Hexagon, Arrows, Callouts, Stars, and Pastel Sticky Notes.
  - **Auto-Shape Hold-to-Snap**, **Return to Pen After Eraser**, and unified multi-layer Undo/Redo.
- **PDF Markup & Navigation**: Import PDFs via Files, "Open in Notes-", or **Wi-Fi Import from PC**; append additional PDF pages into existing notebooks; viewport-virtualized `CATiledLayer` rendering; **PDF Dark Reading Filter**; **Right Note-Taking Margin** beside PDF pages; Vertical/Horizontal scroll modes & Zoom badge; multi-PDF Outline, Bookmarks, and search; rotate/insert/reorder/duplicate/delete pages; **Split Screen** side-by-side live editing; export Full/Bookmarked PDFs or high-res PNG page images.
- **Paper Templates & Overlays**: 12 live-previewed templates (Blank, College/Wide Ruled, Small/Large Grid, Dotted, Cornell, Music Staff, Isometric 3D, Two-Column Study, Checklist, Daily Planner) across 6 themes (White, Cream, Sepia, Sky Blue, Dark Slate, AMOLED Black); draggable/resizable formatted Text Boxes & Sticky Notes (`A-`/`A+`, Bold, color chips) and Photos.
- **Built-in Study Tools**: Voice Recording & Playback (`0.75x–2x`), draggable Floating Scratchpad (with direct ink-to-page insert), Scientific Calculator, Pomodoro Focus Timer / Stopwatch, Mind Map editor (with pinch-zoom & PDF export), and Flashcard Decks.

## Building in Xcode (macOS)

1. Open `NotesMinus.xcodeproj` in Xcode 15+ on macOS (or run `xcodegen generate` using `project.yml`).
2. Select the `NotesMinus` target, set your **Signing & Capabilities** team (and optionally customize `PRODUCT_BUNDLE_IDENTIFIER`).
3. Choose an iPad/iPhone simulator or device running **iOS / iPadOS 17.0+** and press **Run (`Cmd+R`)**.
