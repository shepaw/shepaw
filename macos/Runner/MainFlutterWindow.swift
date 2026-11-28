import Cocoa
import FlutterMacOS
import desktop_multi_window

class MainFlutterWindow: NSWindow {
  /// 用户点过关闭按钮（Cmd+W 同理）后置位，由 AppDelegate 读取：
  /// applicationDidBecomeActive 的 Touch ID 兜底不能再把窗口拉回来，
  /// 否则关掉的窗口会在切回 App 时自己冒出来。点 Dock 图标时清零。
  private(set) var closedByUser = false

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.minSize = NSSize(width: 800, height: 400)
    isReleasedWhenClosed = false

    RegisterGeneratedPlugins(registry: flutterViewController)

    let windowChannel = FlutterMethodChannel(
      name: "shepaw/window",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    windowChannel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "setTitlebarHidden":
        guard let hidden = call.arguments as? Bool else {
          result(FlutterError(
            code: "INVALID_ARGS",
            message: "Expected Bool",
            details: nil
          ))
          return
        }
        DispatchQueue.main.async {
          self?.applyTitlebarHidden(hidden)
        }
        result(nil)
      case "setTitle":
        guard let title = call.arguments as? String else {
          result(FlutterError(
            code: "INVALID_ARGS",
            message: "Expected String title",
            details: nil
          ))
          return
        }
        DispatchQueue.main.async {
          self?.title = title
        }
        result(nil)
      case "focus":
        DispatchQueue.main.async {
          guard let window = self else { return }
          window.revealToUser()
          NSApp.activate(ignoringOtherApps: true)
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    FlutterMultiWindowPlugin.setOnWindowCreatedCallback { controller in
      RegisterGeneratedPlugins(registry: controller)
      DispatchQueue.main.async {
        controller.view.window?.hideTitlebar()
      }
    }

    hideTitlebar()
    super.awakeFromNib()
  }

  /// 关闭按钮只隐藏窗口，不真的 close：Flutter 引擎与后台的 Peer / ACP 连接
  /// 必须活着，而窗口一旦 close，local_auth 的 Touch ID 面板收起时 AppKit 会
  /// 顺手杀掉进程。重新打开走 Dock 图标（applicationShouldHandleReopen）。
  override func performClose(_ sender: Any?) {
    closedByUser = true
    orderOut(nil)
  }

  /// 登录页和主窗口都不要标题文字那一条。红绿灯还在，内容铺到窗口顶上。
  private func applyTitlebarHidden(_ hidden: Bool) {
    if hidden {
      hideTitlebar()
      return
    }
    titleVisibility = .visible
    titlebarAppearsTransparent = false
    styleMask.remove(.fullSizeContentView)
    isMovableByWindowBackground = false
    if #available(macOS 11.0, *) {
      titlebarSeparatorStyle = .automatic
    }
  }

  func revealToUser() {
    closedByUser = false
    setIsVisible(true)
    makeKeyAndOrderFront(nil)
  }
}

extension NSWindow {
  /// 收起标题栏，红绿灯留在内容左上角。
  func hideTitlebar() {
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    styleMask.insert(.fullSizeContentView)
    isMovableByWindowBackground = true
    if #available(macOS 11.0, *) {
      titlebarSeparatorStyle = .none
    }
    repositionTrafficLights()
    installTrafficLightHook()
  }

  private func installTrafficLightHook() {
    guard let content = contentView,
          !content.subviews.contains(where: { $0 is TrafficLightLayoutHook })
    else { return }
    let hook = TrafficLightLayoutHook(frame: content.bounds)
    hook.autoresizingMask = [.width, .height]
    content.addSubview(hook, positioned: .below, relativeTo: nil)
  }

  /// 系统默认的红绿灯离边、彼此都偏松，收一点。
  func repositionTrafficLights() {
    guard titlebarAppearsTransparent,
          let close = standardWindowButton(.closeButton),
          let mini = standardWindowButton(.miniaturizeButton),
          let zoom = standardWindowButton(.zoomButton),
          let container = close.superview else { return }
    let buttons = [close, mini, zoom]
    let size = close.frame.size
    let left: CGFloat = 4
    let top: CGFloat = 6
    let gap: CGFloat = 4
    let y = container.bounds.height - top - size.height
    for (index, button) in buttons.enumerated() {
      let x = left + CGFloat(index) * (size.width + gap)
      let origin = NSPoint(x: x, y: y)
      if button.frame.origin != origin {
        button.setFrameOrigin(origin)
      }
    }
  }
}

/// 窗口每次排版都会把红绿灯拉回系统位置，这里跟着再收紧一次。
private final class TrafficLightLayoutHook: NSView {
  private var positioning = false

  override func layout() {
    super.layout()
    guard !positioning else { return }
    positioning = true
    window?.repositionTrafficLights()
    positioning = false
  }
}
