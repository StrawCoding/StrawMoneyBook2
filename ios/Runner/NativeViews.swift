import Flutter
import UIKit

/// UIKit's own controls, placed among the Flutter widgets (`lib/ui/widgets/native_view.dart`).
final class NativeViews: NSObject, FlutterPlatformViewFactory {
    private let messenger: FlutterBinaryMessenger

    private init(messenger: FlutterBinaryMessenger) { self.messenger = messenger }

    static func register(_ registry: FlutterPluginRegistry) {
        guard let registrar = registry.registrar(forPlugin: "SMBViews") else { return }
        registrar.register(NativeViews(messenger: registrar.messenger()), withId: "smb/control")
    }

    func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol { FlutterStandardMessageCodec.sharedInstance() }

    func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
        let channel = FlutterMethodChannel(
            name: "com.strawcoding.strawmoneybook2/view/\(viewId)", binaryMessenger: messenger)
        return NativeControl(frame: frame, args: args as? [String: Any] ?? [:], channel: channel)
    }
}

private final class NativeControl: NSObject, FlutterPlatformView, UITabBarDelegate {
    private let container: UIView
    private let channel: FlutterMethodChannel
    private let kind: String
    private var control: UIView?
    private var args: [String: Any]

    init(frame: CGRect, args: [String: Any], channel: FlutterMethodChannel) {
        container = UIView(frame: frame)
        container.backgroundColor = .clear
        self.channel = channel
        self.args = args
        kind = args["kind"] as? String ?? ""
        super.init()
        build()
        apply()
        channel.setMethodCallHandler { [weak self] call, result in
            if call.method == "update", let args = call.arguments as? [String: Any] {
                self?.args = args
                self?.apply()
            }
            result(nil)
        }
    }

    deinit { channel.setMethodCallHandler(nil) }

    func view() -> UIView { container }

    private func send(_ value: Any) { channel.invokeMethod("changed", arguments: value) }

    private func build() {
        switch kind {
        case "switch":
            let view = UISwitch()
            view.addAction(UIAction { [weak self, unowned view] _ in self?.send(view.isOn) }, for: .valueChanged)
            place(view, trailing: true)
        case "segmented":
            let view = UISegmentedControl()
            view.addAction(UIAction { [weak self, unowned view] _ in self?.send(view.selectedSegmentIndex) }, for: .valueChanged)
            place(view, fills: true)
        case "stepper":
            let view = UIStepper()
            view.addAction(UIAction { [weak self, unowned view] _ in self?.send(Int(view.value)) }, for: .valueChanged)
            place(view, trailing: true)
        case "slider":
            let view = UISlider()
            view.addAction(UIAction { [weak self, unowned view] _ in
                let steps = Float(self?.args["divisions"] as? Int ?? 0)
                if steps > 0 {
                    let step = (view.maximumValue - view.minimumValue) / steps
                    view.value = (view.value / step).rounded() * step
                }
                self?.send(Double(view.value))
            }, for: .valueChanged)
            place(view, fills: true)
        case "spinner":
            let view = UIActivityIndicatorView(style: .medium)
            view.startAnimating()
            place(view)
        case "tabbar":
            let view = UITabBar()
            view.delegate = self
            place(view, edges: true)
        case "glass":
            let effect: UIVisualEffect
            if #available(iOS 26.0, *) { effect = UIGlassEffect() } else { effect = UIBlurEffect(style: .systemThinMaterial) }
            let view = UIVisualEffectView(effect: effect)
            view.isUserInteractionEnabled = false
            if #available(iOS 26.0, *) {
                view.cornerConfiguration = .capsule()
            } else {
                view.layer.cornerRadius = CGFloat(args["radius"] as? Double ?? 22)
                view.clipsToBounds = true
            }
            place(view, edges: true)
        default: break
        }
    }

    private func place(_ view: UIView, fills: Bool = false, trailing: Bool = false, edges: Bool = false) {
        control = view
        view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        var constraints: [NSLayoutConstraint] = []
        if edges {
            constraints = [view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                           view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                           view.topAnchor.constraint(equalTo: container.topAnchor),
                           view.bottomAnchor.constraint(equalTo: container.bottomAnchor)]
        } else {
            constraints = [view.centerYAnchor.constraint(equalTo: container.centerYAnchor)]
            if fills {
                constraints += [view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                                view.trailingAnchor.constraint(equalTo: container.trailingAnchor)]
            } else if trailing {
                constraints += [view.trailingAnchor.constraint(equalTo: container.trailingAnchor)]
            } else {
                constraints += [view.centerXAnchor.constraint(equalTo: container.centerXAnchor)]
            }
        }
        NSLayoutConstraint.activate(constraints)
    }

    private func color(_ key: String) -> UIColor? {
        guard let value = (args[key] as? NSNumber)?.intValue else { return nil }
        return UIColor(red: CGFloat(value >> 16 & 0xff) / 255, green: CGFloat(value >> 8 & 0xff) / 255,
                       blue: CGFloat(value & 0xff) / 255, alpha: 1)
    }

    /// Puts what Dart now holds into the control.
    private func apply() {
        container.overrideUserInterfaceStyle = args["dark"] as? Bool == true ? .dark : .light
        let enabled = args["enabled"] as? Bool ?? true
        (control as? UIControl)?.isEnabled = enabled
        switch control {
        case let view as UISwitch:
            view.setOn(args["value"] as? Bool ?? false, animated: view.window != nil)
        case let view as UISegmentedControl:
            let titles = args["titles"] as? [String] ?? []
            if titles != (0..<view.numberOfSegments).map({ view.titleForSegment(at: $0) ?? "" }) {
                view.removeAllSegments()
                for (i, title) in titles.enumerated() { view.insertSegment(withTitle: title, at: i, animated: false) }
            }
            view.selectedSegmentIndex = args["value"] as? Int ?? UISegmentedControl.noSegment
        case let view as UIStepper:
            view.minimumValue = Double(args["min"] as? Int ?? 0)
            view.maximumValue = Double(args["max"] as? Int ?? 100)
            view.value = Double(args["value"] as? Int ?? 0)
        case let view as UISlider:
            view.maximumValue = Float(args["max"] as? Double ?? 1)
            view.value = Float(args["value"] as? Double ?? 0)
            view.minimumTrackTintColor = color("tint")
        case let view as UITabBar:
            let items = args["items"] as? [[String: Any]] ?? []
            if items.count != view.items?.count {
                view.items = items.enumerated().map { i, item in
                    let image = (item["image"] as? FlutterStandardTypedData)
                        .flatMap { UIImage(data: $0.data, scale: 3) }?.withRenderingMode(.alwaysTemplate)
                    return UITabBarItem(title: item["title"] as? String, image: image, tag: i)
                }
            }
            for (item, new) in zip(view.items ?? [], items) { item.title = new["title"] as? String }
            view.tintColor = color("tint")
            view.selectedItem = view.items?.first { $0.tag == args["value"] as? Int }
        default: break
        }
    }

    func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) { send(item.tag) }
}
