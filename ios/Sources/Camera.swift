// iPhone : prendre l'article en photo avec l'appareil (nouvel article, ou photo ajoutée à une fiche).
import SwiftUI
import UIKit

struct Camera: UIViewControllerRepresentable {
    let prise: (UIImage) -> Void
    @Environment(\.dismiss) private var fermer

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinateur { Coordinateur(self) }

    final class Coordinateur: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: Camera
        init(_ p: Camera) { parent = p }
        func imagePickerController(_ c: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let i = info[.originalImage] as? UIImage
            parent.fermer()
            if let i { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.parent.prise(i) } }
        }
        func imagePickerControllerDidCancel(_ c: UIImagePickerController) { parent.fermer() }
    }
}
