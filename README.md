# Notes-

A clean-room iPadOS & iOS 17+ clone of the non-AI, non-paywall features of Notes+: unlimited notebooks, PDF markup, custom pens, study widgets, mind mapping, flashcards, audio notes, and local Wi-Fi import — built purely with Apple's native frameworks (`SwiftUI`, `UIKit`, `PencilKit`, `PDFKit`, `PhotosUI`, `AVFoundation`, `LocalAuthentication`, `Network`).

## Features

- **Library & Organization**: Folders, Favorites, PDFs, Mind Maps, Flashcards, Recently Deleted (Trash recovery), search, sort (Last Modified, Date Created, Title), custom Notebook Covers, and Document Passcode + Face ID / Touch ID lock.
- **Note Taking & Custom Pens (`PencilKit` + Custom Vector Ink)**:
  - Floating tool dock with **Pen, Fountain Pen, Monoline, Pencil, Watercolor, Crayon, Highlighter, Stroke/Pixel Erasers, Lasso, and Ruler** (plus option to switch to Apple's system `PKToolPicker`).
  - Specialty pens: **Single Line, Dotted/Dashed, Double Line, Triple Line, Wavy, Double Wavy**, **Vanish/Laser Pointer** (configurable fade delay), and **Revealer Study Tape** (tap to hide/reveal).
  - **Auto-Shape Hold-to-Snap** (hold at the end of a stroke to snap into a straight line, circle, oval, or rectangle) and **Return to Pen After Eraser**.
- **PDF Markup & Navigation**: Import PDFs via Files, "Open in Notes-", or **Wi-Fi Import from PC**; crisp `CATiledLayer` rendering; PDF Outline (Table of Contents), Page Bookmarks, and in-PDF text search; insert/reorder/duplicate/delete pages; **Split Screen** side-by-side view; export flattened annotated PDFs.
- **Paper Templates & Overlays**: Blank, Lined, Grid, Dotted, and Cornell in White, Cream, and Dark themes; draggable/resizable Text Boxes and Photos.
- **Built-in Study Tools**: Voice Recording & Playback (with speed control `0.75x–2x`), Draft Scratchpad, Calculator, Study Timer / Stopwatch, Mind Map editor, and manual Flashcard Decks.

## Building in Xcode (macOS)

1. Open `NotesMinus.xcodeproj` in Xcode 15+ on macOS (or run `xcodegen generate` using `project.yml`).
2. Select the `NotesMinus` target, set your **Signing & Capabilities** team (and optionally customize `PRODUCT_BUNDLE_IDENTIFIER`).
3. Choose an iPad/iPhone simulator or device running **iOS / iPadOS 17.0+** and press **Run (`Cmd+R`)**.
