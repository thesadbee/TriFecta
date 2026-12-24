//
//  无边框、透明、点击穿透、不抢焦点、全空间与全屏应用可见的桌宠浮动窗口。
//
import AppKit
import QuartzCore
import TriFectaSettingsCore

final class PetCanvasView: NSView {
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.backgroundColor = NSColor.clear.cgColor
    layer?.contentsGravity = .resizeAspect
    layer?.isOpaque = false
  }

  required init?(coder: NSCoder) { nil }

  func applyInterpolation(_ mode: PetInterpolation) {
    let filter: CALayerContentsFilter = (mode == .nearest) ? .nearest : .linear
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer?.magnificationFilter = filter
    layer?.minificationFilter = filter
    CATransaction.commit()
  }

  func render(_ cgImage: CGImage?, scale: CGFloat) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer?.contentsScale = max(1.0, scale)
    layer?.contents = cgImage
    CATransaction.commit()
  }
}

final class PetWindow: NSPanel {
  let canvasView: PetCanvasView

  init(size: CGSize) {
    let rect = NSRect(origin: .zero, size: size)
    self.canvasView = PetCanvasView(frame: rect)
    super.init(
      contentRect: rect,
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    isOpaque = false
    backgroundColor = .clear
    hasShadow = false
    ignoresMouseEvents = true
    isMovable = false
    isReleasedWhenClosed = false
    hidesOnDeactivate = false
    // 浮在普通窗口与全屏应用之上，不干扰系统警报与输入法候选框（候选框为 CGShieldingWindowLevel）
    level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.floatingWindow)) + 1)
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    canvasView.autoresizingMask = [.width, .height]
    contentView = canvasView
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  func updateSize(_ newSize: CGSize) {
    let current = frame
    setFrame(NSRect(origin: current.origin, size: newSize), display: false)
    canvasView.frame = NSRect(origin: .zero, size: newSize)
  }

  func updateOrigin(_ newOrigin: CGPoint) {
    guard frame.origin != newOrigin else { return }
    setFrameOrigin(newOrigin)
  }

  func showImage(_ image: CGImage?) {
    let backingScale = screen?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
    canvasView.render(image, scale: backingScale)
  }
}
