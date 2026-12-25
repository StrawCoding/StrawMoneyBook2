import SwiftUI
import UIKit
import PhotosUI

/// A category icon: an SF Symbol name, or "img:<base64 PNG>" for an imported picture.
/// The picture lives in the category itself, so backup and sync carry it along.
struct CategoryIcon: View {
    let icon: String?

    var body: some View {
        if let image = Self.image(icon) {
            Image(uiImage: image).resizable().scaledToFit().frame(width: 22, height: 22)
                .clipShape(RoundedRectangle(cornerRadius: 4))
        } else {
            Image(systemName: icon?.hasPrefix("img:") == false ? icon! : "tag.fill")
        }
    }

    private static let cache = NSCache<NSString, UIImage>()

    static func image(_ icon: String?) -> UIImage? {
        guard let icon, icon.hasPrefix("img:") else { return nil }
        if let cached = cache.object(forKey: icon as NSString) { return cached }
        guard let data = Data(base64Encoded: String(icon.dropFirst(4))), let image = UIImage(data: data) else { return nil }
        cache.setObject(image, forKey: icon as NSString)
        return image
    }

    /// Scales a picked picture down to a small square-bounded PNG.
    static func encode(_ image: UIImage, side: CGFloat = 72) -> String? {
        let scale = min(1, side / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let data = UIGraphicsImageRenderer(size: size, format: format).pngData { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return "img:" + data.base64EncodedString()
    }
}

struct PhotoPicker: UIViewControllerRepresentable {
    let picked: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        let controller = PHPickerViewController(configuration: configuration)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        private let parent: PhotoPicker
        init(_ parent: PhotoPicker) { self.parent = parent }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            parent.dismiss()
            guard let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) else { return }
            let picked = parent.picked
            provider.loadObject(ofClass: UIImage.self) { object, _ in
                guard let image = object as? UIImage else { return }
                DispatchQueue.main.async { picked(image) }
            }
        }
    }
}
