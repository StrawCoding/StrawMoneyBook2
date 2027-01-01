import Flutter
import UIKit

/// The system's own pop-ups, for the controls in `lib/ui/widgets/platform.dart`.
@MainActor
final class SystemUI: NSObject, UIPopoverPresentationControllerDelegate, UIColorPickerViewControllerDelegate {
    private typealias Finish = (Any?) -> Void

    private let top: () -> UIViewController?
    /// Everything now open: how to answer it with "nothing chosen" and take it off the screen.
    private var open: [UUID: () -> Void] = [:]
    /// The answer of the open date or colour picker; the delegate calls end it.
    private var closePicker: (() -> Void)?
    /// A menu or picker is open. A second tap on its button must not open another.
    private var picking = false

    /// Tells Dart what the open picker now holds.
    private let changed: (Any) -> Void
    private var colorChanged: ((UIColor) -> Void)?

    init(top: @escaping () -> UIViewController?, changed: @escaping (Any) -> Void) {
        self.top = top
        self.changed = changed
    }

    func handle(_ method: String, _ args: [String: Any]) async throws -> Any? {
        switch method {
        case "ui.alert": return try await alert(args)
        case "ui.close":
            open.values.forEach { $0() }
            return nil
        default:
            guard !picking else { return nil }
            picking = true
            defer { picking = false }
            switch method {
            case "ui.menu": return try await menu(args)
            case "ui.date": return try await date(args, time: false)
            case "ui.time": return try await date(args, time: true)
            case "ui.color": return try await color(args)
            default: throw Native.Failure("unknown \(method)")
            }
        }
    }

    /// The controller to present from, once the one before has left.
    private func presenter() async throws -> UIViewController {
        for _ in 0..<40 {
            if let top = top(), !top.isBeingDismissed, !top.isBeingPresented { return top }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        throw Native.Failure("no screen to present from")
    }

    /// Waits for the one answer of a pop-up. Later answers are ignored.
    private func answer(close: @escaping () -> Void, _ show: (@escaping Finish) -> Void) async -> Any? {
        let id = UUID()
        defer { open[id] = nil }
        return await withCheckedContinuation { (done: CheckedContinuation<Any?, Never>) in
            var waiting = true
            let finish: Finish = { value in
                guard waiting else { return }
                waiting = false
                done.resume(returning: value)
            }
            open[id] = {
                close()
                finish(nil)
            }
            show(finish)
        }
    }

    private func style(_ args: [String: Any]) -> UIUserInterfaceStyle { args["dark"] as? Bool == true ? .dark : .light }

    private func rgb(_ value: Int) -> UIColor {
        UIColor(red: CGFloat(value >> 16 & 0xff) / 255, green: CGFloat(value >> 8 & 0xff) / 255,
                blue: CGFloat(value & 0xff) / 255, alpha: 1)
    }

    /// The Flutter widget's rectangle, inside [view].
    private func place(_ args: [String: Any], in view: UIView) -> CGRect {
        let p = args["place"] as? [Double] ?? []
        guard p.count == 4 else { return CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1) }
        return view.convert(CGRect(x: p[0], y: p[1], width: p[2], height: p[3]), from: nil)
    }

    // MARK: Alerts

    private func alert(_ args: [String: Any]) async throws -> Any? {
        let top = try await presenter()
        let sheet = args["sheet"] as? Bool == true
        let alert = UIAlertController(
            title: args["title"] as? String, message: args["message"] as? String, preferredStyle: sheet ? .actionSheet : .alert)
        alert.overrideUserInterfaceStyle = style(args)
        // On an iPad an action sheet is a popover, which has to come from somewhere.
        if UIDevice.current.userInterfaceIdiom == .pad, let popover = alert.popoverPresentationController {
            popover.sourceView = top.view
            popover.sourceRect = place([:], in: top.view)
            popover.permittedArrowDirections = []
        }
        return await answer(close: { [weak alert] in alert?.presentingViewController?.dismiss(animated: false) }) { finish in
            for (i, button) in (args["buttons"] as? [[String: Any]] ?? []).enumerated() {
                let role = button["role"] as? String
                alert.addAction(UIAlertAction(
                    title: button["title"] as? String,
                    style: role == "destructive" ? .destructive : role == "cancel" ? .cancel : .default
                ) { _ in finish(i) })
            }
            top.present(alert, animated: true)
        }
    }

    // MARK: Menus

    /// An invisible button over the Flutter one: a menu can only come from a button.
    private final class Source: UIButton {
        var shown = false
        var closed: (() -> Void)?

        override func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction, willDisplayMenuFor configuration: UIContextMenuConfiguration,
            animator: UIContextMenuInteractionAnimating?
        ) {
            super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
            shown = true
        }

        override func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction, willEndFor configuration: UIContextMenuConfiguration,
            animator: UIContextMenuInteractionAnimating?
        ) {
            super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
            if let animator { animator.addCompletion { [weak self] in self?.closed?() } } else { closed?() }
        }
    }

    private func menu(_ args: [String: Any]) async throws -> Any? {
        // Before this nothing can open a button's menu from code.
        guard #available(iOS 17.4, *) else { throw Native.Failure("no menus from code") }
        let top = try await presenter()
        let source = Source(frame: place(args, in: top.view).intersection(top.view.bounds))
        guard !source.frame.isEmpty else { throw Native.Failure("the button is off the screen") }
        source.overrideUserInterfaceStyle = style(args)
        source.isAccessibilityElement = false
        source.showsMenuAsPrimaryAction = true
        source.preferredMenuElementOrder = .fixed
        defer { source.removeFromSuperview() }
        let unseen = -1
        let picked = await answer(close: { [weak source] in source?.contextMenuInteraction?.dismissMenu() }) { finish in
            var next = 0
            let groups = (args["groups"] as? [[String: Any]] ?? []).map { group -> UIMenu in
                let choices = (group["choices"] as? [[String: Any]] ?? []).map { choice -> UIAction in
                    let i = next
                    next += 1
                    var image = (choice["image"] as? FlutterStandardTypedData).flatMap { UIImage(data: $0.data, scale: 3) }
                    if choice["tinted"] as? Bool == true { image = image?.withRenderingMode(.alwaysTemplate) }
                    return UIAction(title: choice["title"] as? String ?? "", image: image,
                                    state: choice["on"] as? Bool == true ? .on : .off) { _ in finish(i) }
                }
                return UIMenu(title: group["title"] as? String ?? "", options: .displayInline, children: choices)
            }
            source.menu = UIMenu(children: groups.count == 1 && groups[0].title.isEmpty ? groups[0].children : groups)
            // The chosen action may be told a moment after the menu has gone.
            source.closed = { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { finish(nil) } }
            top.view.addSubview(source)
            source.performPrimaryAction()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if !source.shown { finish(unseen) } }
        }
        if picked as? Int == unseen { throw Native.Failure("the menu did not open") }
        return picked
    }

    // MARK: Dates and times

    /// The popover of the system's compact date picker. The choice counts when it is closed.
    private func date(_ args: [String: Any], time: Bool) async throws -> Any? {
        let top = try await presenter()
        var calendar = Calendar(identifier: .gregorian)
        let language = args["locale"] as? String ?? "en"
        let locale = Locale(identifier: time && args["hours24"] as? Bool == true ? "\(language)@hours=h23" : language)
        calendar.locale = locale
        func read(_ key: String) -> Date? {
            guard let v = args[key] as? [Int], v.count == (time ? 2 : 3) else { return nil }
            return time
                ? calendar.date(bySettingHour: v[0], minute: v[1], second: 0, of: Date())
                // Noon exists on every day in every time zone.
                : calendar.date(from: DateComponents(year: v[0], month: v[1], day: v[2], hour: 12))
        }
        let picker = UIDatePicker()
        picker.datePickerMode = time ? .time : .date
        picker.preferredDatePickerStyle = time ? .wheels : .inline
        picker.calendar = calendar
        picker.locale = locale
        picker.minimumDate = read("min")
        picker.maximumDate = read("max")
        picker.date = read("value") ?? Date()
        picker.tintColor = rgb(args["tint"] as? Int ?? 0)
        var touched = false
        func held() -> [Int] {
            let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: picker.date)
            return time ? [c.hour!, c.minute!] : [c.year!, c.month!, c.day!]
        }
        picker.addAction(UIAction { [unowned self] _ in
            touched = true
            changed(held())
        }, for: .valueChanged)

        let content = UIViewController()
        content.overrideUserInterfaceStyle = style(args)
        content.modalPresentationStyle = .popover
        content.preferredContentSize = time ? CGSize(width: 250, height: 216) : CGSize(width: 336, height: 370)
        picker.translatesAutoresizingMaskIntoConstraints = false
        content.view.addSubview(picker)
        let inside = content.view.safeAreaLayoutGuide, gap: CGFloat = time ? 0 : 8
        NSLayoutConstraint.activate([
            picker.leadingAnchor.constraint(equalTo: inside.leadingAnchor, constant: gap),
            picker.trailingAnchor.constraint(equalTo: inside.trailingAnchor, constant: -gap),
            picker.topAnchor.constraint(equalTo: inside.topAnchor, constant: gap),
            picker.bottomAnchor.constraint(lessThanOrEqualTo: inside.bottomAnchor),
        ])
        if let popover = content.popoverPresentationController {
            popover.delegate = self
            popover.sourceView = top.view
            popover.sourceRect = place(args, in: top.view)
            popover.permittedArrowDirections = [.up, .down]
            popover.canOverlapSourceViewRect = true
        }
        return await pick(content, from: top) { touched ? held() : nil }
    }

    // MARK: Colours

    private func color(_ args: [String: Any]) async throws -> Any? {
        let top = try await presenter()
        let old = args["value"] as? Int ?? 0
        let picker = UIColorPickerViewController()
        picker.title = args["title"] as? String
        picker.overrideUserInterfaceStyle = style(args)
        picker.supportsAlpha = false
        picker.selectedColor = rgb(old)
        picker.delegate = self
        picker.presentationController?.delegate = self
        var touched = false
        colorChanged = { [unowned self] color in
            guard let value = number(color), touched || value != old else { return }
            touched = true
            changed(value)
        }
        defer { colorChanged = nil }
        return await pick(picker, from: top) { [unowned self] in touched ? number(picker.selectedColor) : nil }
    }

    /// 0xRRGGBB. Wide colours lie outside 0...1.
    private func number(_ color: UIColor) -> Int? {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        guard color.getRed(&r, green: &g, blue: &b, alpha: nil) else { return nil }
        return [r, g, b].reduce(0) { $0 << 8 | Int((min(max($1, 0), 1) * 255).rounded()) }
    }

    func colorPickerViewController(
        _ viewController: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool
    ) {
        if !continuously { colorChanged?(color) }
    }

    /// Shows a picker until it is closed, then reads what it holds.
    private func pick(_ controller: UIViewController, from top: UIViewController, read: @escaping () -> Any?) async -> Any? {
        defer { closePicker = nil }
        return await answer(close: { [weak controller] in
            controller?.presentingViewController?.dismiss(animated: false)
        }) { finish in
            closePicker = { finish(read()) }
            top.present(controller, animated: true)
        }
    }

    /// Without it an iPhone makes a sheet out of a popover.
    func adaptivePresentationStyle(
        for controller: UIPresentationController, traitCollection: UITraitCollection
    ) -> UIModalPresentationStyle {
        controller is UIPopoverPresentationController ? .none : controller.presentedViewController.modalPresentationStyle
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) { closePicker?() }
    func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) { closePicker?() }
}
