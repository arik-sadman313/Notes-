import Foundation
import PencilKit
import CoreGraphics

@MainActor
final class CanvasClipboard: ObservableObject {
    static let shared = CanvasClipboard()

    struct Payload {
        var pkStrokes: [PKStroke]
        var customStrokes: [CustomStrokeAnnotation]
        var textBoxes: [TextBoxAnnotation]
        var stamps: [StampAnnotation]
        var images: [ImageAnnotation]
        var revealers: [RevealerAnnotation]
        var boundingRect: CGRect
    }

    @Published private(set) var hasContent: Bool = false
    private(set) var payload: Payload?

    private init() {}

    func store(
        pkStrokes: [PKStroke],
        customStrokes: [CustomStrokeAnnotation],
        textBoxes: [TextBoxAnnotation],
        stamps: [StampAnnotation],
        images: [ImageAnnotation] = [],
        revealers: [RevealerAnnotation],
        boundingRect: CGRect
    ) {
        guard !pkStrokes.isEmpty
            || !customStrokes.isEmpty
            || !textBoxes.isEmpty
            || !stamps.isEmpty
            || !images.isEmpty
            || !revealers.isEmpty else {
            return
        }
        payload = Payload(
            pkStrokes: pkStrokes,
            customStrokes: customStrokes,
            textBoxes: textBoxes,
            stamps: stamps,
            images: images,
            revealers: revealers,
            boundingRect: boundingRect
        )
        hasContent = true
    }

    func clear() {
        payload = nil
        hasContent = false
    }
}
