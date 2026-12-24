//
//  桌宠多屏坐标计算、鼠标右下角定位、屏幕右/下边缘自动规避与时间段槽位映射。
//  纯几何与时间函数（无 AppKit 窗口副作用），便于全量单元测试。
//
import CoreGraphics
import Foundation

public enum PetEdgeDirection: String, Equatable, Sendable {
  case none
  case top
  case bottom
  case left
  case right
  case leftTop
  case leftBottom
  case rightTop
  case rightBottom

  /// 对应可选静态槽位名称（`none` 返回 `nil`）
  public var slotName: String? {
    self == .none ? nil : rawValue
  }
}

public struct PetPlacementResult: Equatable, Sendable {
  public let origin: CGPoint
  public let flippedX: Bool
  public let flippedY: Bool
  public let edgeDirection: PetEdgeDirection

  public init(origin: CGPoint, flippedX: Bool, flippedY: Bool, edgeDirection: PetEdgeDirection) {
    self.origin = origin
    self.flippedX = flippedX
    self.flippedY = flippedY
    self.edgeDirection = edgeDirection
  }
}

public enum PetGeometry {
  /// 默认窗口基准尺寸（`scale = 1.0`），与 manifest.json `recommendedWindowSizePt` 一致
  public static let baseWindowSize = CGSize(width: 145.0, height: 107.5)
  /// 默认鼠标右下偏移（pt），避开光标热点
  public static let defaultCursorOffset = CGSize(width: 18.0, height: 18.0)

  public static func windowSize(scale: Double) -> CGSize {
    let s = PetConfig.clampScale(scale)
    return CGSize(width: baseWindowSize.width * s, height: baseWindowSize.height * s)
  }

  /// 计算桌宠窗口在 AppKit 屏幕坐标系（左下角为原点、Y 向上递增）中的目标位置。
  ///
  /// - 默认位于鼠标**右下方**：`x = cursor.x + offset.width`，`top = cursor.y - offset.height`
  ///   （即 `origin.y = cursor.y - offset.height - windowSize.height`）。
  /// - **边缘自动规避**：
  ///   - 当鼠标靠近当前屏幕**右边缘**（桌宠将超出 `screen.maxX`）时，自动翻到鼠标左侧并带迟滞防抖；
  ///   - 当鼠标靠近当前屏幕**下边缘**（桌宠将低于 `screen.minY`）时，自动翻到鼠标上方并带迟滞防抖；
  ///   - 最终始终对 `screen` 边界做硬性 clamp，保证在任意分辨率、多屏（含负坐标）与 `2.0x` 缩放下永不跑到屏幕外。
  public static func placement(
    cursor: CGPoint,
    windowSize: CGSize,
    screenFrames: [CGRect],
    offset: CGSize = defaultCursorOffset,
    previousFlippedX: Bool = false,
    previousFlippedY: Bool = false,
    hysteresis: CGFloat = 24.0,
    edgeMargin: CGFloat = 4.0,
    edgeDetectThreshold: CGFloat = 28.0
  ) -> PetPlacementResult {
    let screen = containingScreen(for: cursor, in: screenFrames)
      ?? CGRect(x: 0, y: 0, width: 1440, height: 900)

    let rightCandidateX = cursor.x + offset.width
    let leftCandidateX = cursor.x - offset.width - windowSize.width

    // 右边缘规避（带迟滞区间，避免边界临界点来回抖动）
    let flippedX: Bool
    if previousFlippedX {
      // 已翻到左侧：只有当恢复右侧后仍有足够余量时才翻回右侧
      let canReturnRight = (rightCandidateX + windowSize.width) <= (screen.maxX - edgeMargin - hysteresis)
      flippedX = !canReturnRight
    } else {
      let overflowsRight = (rightCandidateX + windowSize.width) > (screen.maxX - edgeMargin)
      flippedX = overflowsRight
    }

    let belowCandidateY = cursor.y - offset.height - windowSize.height
    let aboveCandidateY = cursor.y + offset.height

    // 下边缘规避（AppKit 中 Y 向下减小，`screen.minY` 是屏幕底边）
    let flippedY: Bool
    if previousFlippedY {
      let canReturnBelow = belowCandidateY >= (screen.minY + edgeMargin + hysteresis)
      flippedY = !canReturnBelow
    } else {
      let overflowsBottom = belowCandidateY < (screen.minY + edgeMargin)
      flippedY = overflowsBottom
    }

    let rawX = flippedX ? leftCandidateX : rightCandidateX
    let rawY = flippedY ? aboveCandidateY : belowCandidateY

    // 最终硬性边界 clamp，确保绝不超出当前显示器（兼容小屏与大缩放）
    let maxValidX = max(screen.minX, screen.maxX - windowSize.width)
    let maxValidY = max(screen.minY, screen.maxY - windowSize.height)
    let clampedX = min(max(rawX, screen.minX), maxValidX)
    let clampedY = min(max(rawY, screen.minY), maxValidY)

    let edgeDir = detectEdgeDirection(cursor: cursor, in: screen, threshold: edgeDetectThreshold)

    return PetPlacementResult(
      origin: CGPoint(x: clampedX.rounded(), y: clampedY.rounded()),
      flippedX: flippedX,
      flippedY: flippedY,
      edgeDirection: edgeDir
    )
  }

  /// 查找包含光标的显示器；若光标落在边界外，返回欧氏距离最近的显示器（支持副屏负坐标）。
  public static func containingScreen(for point: CGPoint, in screens: [CGRect]) -> CGRect? {
    guard !screens.isEmpty else { return nil }
    // 注意：CGRect.contains 对 maxX / maxY 边界为半开区间，因此用闭区间检查避免最右/最上 1px 漏判
    if let exact = screens.first(where: {
      point.x >= $0.minX && point.x <= $0.maxX && point.y >= $0.minY && point.y <= $0.maxY
    }) {
      return exact
    }
    return screens.min { a, b in
      squaredDistance(from: point, to: a) < squaredDistance(from: point, to: b)
    }
  }

  private static func squaredDistance(from p: CGPoint, to r: CGRect) -> CGFloat {
    let dx: CGFloat = p.x < r.minX ? (r.minX - p.x) : (p.x > r.maxX ? p.x - r.maxX : 0)
    let dy: CGFloat = p.y < r.minY ? (r.minY - p.y) : (p.y > r.maxY ? p.y - r.maxY : 0)
    return dx * dx + dy * dy
  }

  public static func detectEdgeDirection(
    cursor: CGPoint,
    in screen: CGRect,
    threshold: CGFloat = 28.0
  ) -> PetEdgeDirection {
    let nearLeft = (cursor.x - screen.minX) <= threshold
    let nearRight = (screen.maxX - cursor.x) <= threshold
    let nearBottom = (cursor.y - screen.minY) <= threshold
    let nearTop = (screen.maxY - cursor.y) <= threshold

    if nearTop && nearLeft { return .leftTop }
    if nearTop && nearRight { return .rightTop }
    if nearBottom && nearLeft { return .leftBottom }
    if nearBottom && nearRight { return .rightBottom }
    if nearTop { return .top }
    if nearBottom { return .bottom }
    if nearLeft { return .left }
    if nearRight { return .right }
    return .none
  }

  /// 按当前本地时间小时（0–23）返回可选时间段槽位名（仅按小时判断，缺图时由加载器回退 `normal`）。
  public static func timeOfDaySlot(hour: Int) -> String? {
    switch hour {
    case 6...8: return "time0601"
    case 9...11: return "time0901"
    case 12...13: return "time1201"
    case 14...18: return "time1401"
    case 19...23: return "time1901"
    default: return nil
    }
  }
}
