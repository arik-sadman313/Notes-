import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Presents UIDocumentPickerViewController directly on the active UIWindow's top view controller,
/// avoiding nested SwiftUI sheet/Menu presentation conflicts on iPadOS.
@MainActor
final class NativeDocumentPicker: NSObject, UIDocumentPickerDelegate {
    private static var activeInstance: NativeDocumentPicker?
    private let onPick: ([URL]) -> Void

    private init(onPick: @escaping ([URL]) -> Void) {
        self.onPick = onPick
    }

    static func presentPDFPicker(allowsMultipleSelection: Bool, onPick: @escaping ([URL]) -> Void) {
        let coordinator = NativeDocumentPicker(onPick: onPick)
        activeInstance = coordinator

        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.pdf], asCopy: true)
        picker.allowsMultipleSelection = allowsMultipleSelection
        picker.shouldShowFileExtensions = true
        picker.delegate = coordinator

        present(controller: picker, attempt: 0)
    }

    private static func present(controller: UIViewController, attempt: Int) {
        guard let presenter = topViewController() else {
            activeInstance = nil
            return
        }
        if presenter.isBeingDismissed || presenter.presentedViewController != nil {
            guard attempt < 8 else {
                activeInstance = nil
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                present(controller: controller, attempt: attempt + 1)
            }
            return
        }
        presenter.present(controller, animated: true)
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow)
            ?? scenes.flatMap(\.windows).first
        var current = keyWindow?.rootViewController
        while let next = current?.presentedViewController, !next.isBeingDismissed {
            current = next
        }
        return current
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let callback = onPick
        NativeDocumentPicker.activeInstance = nil
        DispatchQueue.main.async {
            callback(urls)
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        NativeDocumentPicker.activeInstance = nil
    }
}

struct CameraImagePickerSheet: UIViewControllerRepresentable {
    let onCapture: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator {
        Coordinator(onCapture: onCapture, dismiss: dismiss)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onCapture: (UIImage) -> Void
        let dismiss: DismissAction

        init(onCapture: @escaping (UIImage) -> Void, dismiss: DismissAction) {
            self.onCapture = onCapture
            self.dismiss = dismiss
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage {
                onCapture(image)
            }
            dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            dismiss()
        }
    }
}
