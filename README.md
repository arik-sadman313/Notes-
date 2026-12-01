# Notes-

A minimal, distraction-free iPadOS & iOS note-taking and PDF markup app built purely with Apple's native frameworks (`SwiftUI`, `UIKit`, `PencilKit`, `PDFKit`, `PhotosUI`) — with zero third-party dependencies, no AI/OCR, and no extra clutter.

## Features

- **Library & Organization**: Folders (create, rename, delete), Favorites, PDF filter, search, sort (Last Modified, Date Created, Title), duplicate, and rename.
- **Note Taking & Custom Pens (`PencilKit` + Custom Vector Ink)**:
  - Floating tool dock with **Pen, Fountain Pen, Monoline, Pencil, Watercolor, Crayon, Highlighter, Stroke/Pixel Erasers, Lasso, and Ruler** (plus option to switch to Apple's system `PKToolPicker`).
  - Specialty pens: **Single Line, Dotted/Dashed, Double Line, Triple Line, Wavy, Double Wavy**, **Vanish/Laser Pointer** (configurable fade delay), and **Revealer Study Tape** (tap to hide/reveal).
  - **Auto-Shape Hold-to-Snap** (hold at the end of a stroke to snap into a straight line, circle, oval, or rectangle) and **Return to Pen After Eraser**.
- **PDF Markup (`PDFKit` + `CATiledLayer`)**: Import PDFs from Files or via "Open in Notes-", render vector pages crisply at any zoom level, annotate directly with PencilKit/text/images, insert blank/templated note pages inside PDFs, reorder/duplicate/delete pages, and export flattened annotated PDFs.
- **Paper Templates**: Blank, Lined, Grid, Dotted, and Cornell in White, Cream, and Dark paper themes (Portrait & Landscape).
- **Text Boxes & Images**: Tap-to-place draggable/resizable text boxes and photo insertion from your photo library.

## Building in Xcode (macOS)

1. Open `NotesMinus.xcodeproj` in Xcode 15+ on macOS (or run `xcodegen generate` using `project.yml`).
2. Select the `NotesMinus` target, set your **Signing & Capabilities** team (and optionally customize `PRODUCT_BUNDLE_IDENTIFIER`).
3. Choose an iPad/iPhone simulator or device running **iOS / iPadOS 17.0+** and press **Run (`Cmd+R`)**.
