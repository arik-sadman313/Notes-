# Notes-

A minimal, distraction-free iPadOS & iOS note-taking and PDF markup app built purely with Apple's native frameworks (`SwiftUI`, `UIKit`, `PencilKit`, `PDFKit`, `PhotosUI`) — with zero third-party dependencies, no AI/OCR, and no extra clutter.

## Features

- **Library & Organization**: Folders (create, rename, delete), Favorites, PDF filter, search, sort (Last Modified, Date Created, Title), duplicate, and rename.
- **Note Taking (`PencilKit`)**: Full Apple `PKToolPicker` (pen, highlighter, eraser, lasso select, ruler, color wheel, stroke width), undo/redo, and Apple Pencil-only vs. finger-drawing toggle.
- **PDF Markup (`PDFKit` + `CATiledLayer`)**: Import PDFs from Files or via "Open in Notes-", render vector pages crisply at any zoom level, annotate directly with PencilKit/text/images, insert blank/templated note pages inside PDFs, reorder/duplicate/delete pages, and export flattened annotated PDFs.
- **Paper Templates**: Blank, Lined, Grid, Dotted, and Cornell in White, Cream, and Dark paper themes (Portrait & Landscape).
- **Text Boxes & Images**: Tap-to-place draggable/resizable text boxes and photo insertion from your photo library.

## Building in Xcode (macOS)

1. Open `NotesMinus.xcodeproj` in Xcode 15+ on macOS (or run `xcodegen generate` using `project.yml`).
2. Select the `NotesMinus` target, set your **Signing & Capabilities** team (and optionally customize `PRODUCT_BUNDLE_IDENTIFIER`).
3. Choose an iPad/iPhone simulator or device running **iOS / iPadOS 17.0+** and press **Run (`Cmd+R`)**.
