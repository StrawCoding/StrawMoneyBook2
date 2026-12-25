import SwiftUI
import UIKit
import PhotosUI
import StrawCore

/// A category or account icon: an SMB Font Awesome name, or "img:<base64 PNG>" for an imported picture.
/// The picture lives in the item itself, so backup and sync carry it along.
struct CategoryIcon: View {
    let icon: String?

    var body: some View {
        if let image = Self.image(icon) {
            Image(uiImage: image).resizable().scaledToFit().frame(width: 22, height: 22)
                .clipShape(RoundedRectangle(cornerRadius: 4))
        } else {
            Image(uiImage: FA.image(Self.faName(icon)))
        }
    }

    static func faName(_ icon: String?) -> String {
        guard let icon else { return "fa-tag" }
        if FAIcons.data[icon] != nil { return icon }
        return SMBIcon.fromSymbol(icon) ?? "fa-tag"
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

/// Draws the bundled Font Awesome paths as template images, so they tint like system icons.
enum FA {
    private static let cache = NSCache<NSString, UIImage>()

    static func image(_ name: String, side: CGFloat = 19) -> UIImage {
        let key = "\(name)@\(side)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let icon = FAIcons.data[name], let segments = SVGPath.parse(icon.path) else { return UIImage() }
        let scale = side / CGFloat(max(icon.width, icon.height))
        let size = CGSize(width: CGFloat(icon.width) * scale, height: CGFloat(icon.height) * scale)
        func point(_ p: SVGPath.Point) -> CGPoint { CGPoint(x: CGFloat(p.x) * scale, y: CGFloat(p.y) * scale) }
        let image = UIGraphicsImageRenderer(size: size).image { context in
            let path = CGMutablePath()
            for segment in segments {
                switch segment {
                case .move(let p): path.move(to: point(p))
                case .line(let p): path.addLine(to: point(p))
                case .curve(let a, let b, let p): path.addCurve(to: point(p), control1: point(a), control2: point(b))
                case .close: path.closeSubpath()
                }
            }
            context.cgContext.addPath(path)
            context.cgContext.fillPath()
        }.withRenderingMode(.alwaysTemplate)
        cache.setObject(image, forKey: key)
        return image
    }
}

/// A list row with a Font Awesome icon, used by the 功能 and 設定 pages.
struct FALabel: View {
    let title: String
    let icon: String

    init(_ title: String, _ icon: String) {
        self.title = title
        self.icon = icon
    }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(uiImage: FA.image(icon)).foregroundColor(.accentColor)
        }
    }
}
