import Flutter
import UIKit
import WebKit

/// Puts away a keyboard that stayed on screen after its text field was gone.
/// Dart decides when no field of the app is in use (`StuckKeyboardGuard`).
final class StuckKeyboard {
  private var isVisible = false
  private var observers: [NSObjectProtocol] = []

  init() {
    let center = NotificationCenter.default
    observers = [
      center.addObserver(
        forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main
      ) { [weak self] _ in self?.isVisible = true },
      center.addObserver(
        forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main
      ) { [weak self] _ in self?.isVisible = false },
    ]
  }

  deinit {
    observers.forEach { NotificationCenter.default.removeObserver($0) }
  }

  func register(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "app.glaze.flutter/keyboard", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        guard call.method == "dismissStuck" else {
          result(FlutterMethodNotImplemented)
          return
        }
        self?.dismiss()
        result(nil)
      }
  }

  private func dismiss() {
    // A system screen over the app (files, sharing) may have a field of its own.
    guard isVisible, let window = Self.keyWindow,
      window.rootViewController?.presentedViewController == nil
    else { return }

    let responder = UIResponder.current
    if Self.isInWebView(responder) { return }
    responder?.resignFirstResponder()
    window.endEditing(true)

    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self, weak window] in
      guard let self, let window, self.isVisible, UIResponder.current == nil else { return }
      // The view it belongs to is already out of the window, so nobody is left
      // to give it up. A field that takes it and lets go does.
      let field = UITextField(frame: .zero)
      window.addSubview(field)
      field.becomeFirstResponder()
      field.resignFirstResponder()
      field.removeFromSuperview()
    }
  }

  private static var keyWindow: UIWindow? {
    UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows)
      .first(where: \.isKeyWindow)
  }

  private static func isInWebView(_ responder: UIResponder?) -> Bool {
    var view = responder as? UIView
    while let current = view {
      if current is WKWebView { return current.window != nil }
      view = current.superview
    }
    return false
  }
}

extension UIResponder {
  private static weak var found: UIResponder?

  /// The first responder: an action sent to nobody goes to it.
  fileprivate static var current: UIResponder? {
    found = nil
    UIApplication.shared.sendAction(#selector(reportAsCurrent), to: nil, from: nil, for: nil)
    return found
  }

  @objc private func reportAsCurrent() {
    UIResponder.found = self
  }
}
