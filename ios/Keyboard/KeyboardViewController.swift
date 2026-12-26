import SwiftUI
import UIKit

/// A keyboard with one job: to write down what is said, wherever the cursor is.
final class KeyboardViewController: UIInputViewController {
    private let model = KeyboardModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        model.type = { [weak self] text in self?.write(text) }
        model.press = { [weak self] key in self?.textDocumentProxy.insertText(key) }
        model.delete = { [weak self] in self?.textDocumentProxy.deleteBackward() }
        model.openApp = { [weak self] url in self?.openApp(url) }

        let host = UIHostingController(rootView: KeyboardView(model: model, globe: { [weak self] in self?.globe() ?? UIView() }))
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        let height = view.heightAnchor.constraint(equalToConstant: 250)
        height.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            height,
        ])
        host.didMove(toParent: self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.needsGlobe = needsInputModeSwitchKey
        model.hasFullAccess = hasFullAccess
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if hasFullAccess { model.recorder.attach(to: view) }
        model.appear()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        model.disappear()
    }

    /// Puts a space in front if what is already there needs one.
    private func write(_ text: String) {
        var text = text
        if let before = textDocumentProxy.documentContextBeforeInput?.last, !before.isWhitespace, !"([{\"'“‘".contains(before) { text = " " + text }
        textDocumentProxy.insertText(text)
    }

    private func globe() -> UIView {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: "globe"), for: .normal)
        button.tintColor = .label
        button.accessibilityLabel = "Next keyboard"
        button.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        return button
    }

    /// Keyboards have no official way to open their own app, so this asks the application they run in. Apple may take that
    /// away, so the keyboard also says how to do it by hand.
    private func openApp(_ url: URL) {
        var next: UIResponder? = self
        while let responder = next, !(responder is UIApplication) { next = responder.next }
        guard let application = next as? UIApplication else { return model.couldNotOpenApp() }
        application.open(url, options: [:]) { [model] opened in
            if !opened { Task { @MainActor in model.couldNotOpenApp() } }
        }
    }
}
