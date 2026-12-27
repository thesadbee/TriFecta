//
//  首次安装「交互与设置引导」状态判定、进入前快照与退出原子回滚逻辑。
//
//  核心契约：
//  - 全新首次安装：仅在无历史用户配置且存在 pending 标记时自动弹出一次；
//    点击「退出」后恢复全部默认值、不保存引导中的任何临时调整，并写入完成标记防止再次自动弹出。
//  - 老用户（设置页手动重开）：绝不在升级后自动弹出；
//    点击「退出」后严格还原进入引导前那一刻的完整设置快照（含桌宠实时预览改动），不留下任何残留。
//
import Foundation

public struct OnboardingSnapshot: Equatable, Sendable {
  public let isFirstInstall: Bool
  public let style: StyleValues
  public let groupColors: GroupColorsValues
  public let fuzzyPinyin: FuzzyPinyinConfig
  public let petConfig: PetConfig
  public let petConfigFileExisted: Bool

  public init(
    isFirstInstall: Bool,
    style: StyleValues,
    groupColors: GroupColorsValues,
    fuzzyPinyin: FuzzyPinyinConfig,
    petConfig: PetConfig,
    petConfigFileExisted: Bool
  ) {
    self.isFirstInstall = isFirstInstall
    self.style = style
    self.groupColors = groupColors
    self.fuzzyPinyin = fuzzyPinyin
    self.petConfig = petConfig
    self.petConfigFileExisted = petConfigFileExisted
  }
}

public struct OnboardingDraft: Equatable, Sendable {
  public var style: StyleValues
  public var groupColors: GroupColorsValues
  public var fuzzyPinyin: FuzzyPinyinConfig
  public var petConfig: PetConfig

  public init(
    style: StyleValues,
    groupColors: GroupColorsValues,
    fuzzyPinyin: FuzzyPinyinConfig,
    petConfig: PetConfig
  ) {
    self.style = style
    self.groupColors = groupColors
    self.fuzzyPinyin = fuzzyPinyin
    self.petConfig = petConfig
  }

  public static let cleanDefaults = OnboardingDraft(
    style: .defaults,
    groupColors: .defaults,
    fuzzyPinyin: .defaults,
    petConfig: .defaults
  )
}

public enum OnboardingStore {
  public static let pendingMarkerName = ".trifecta_onboarding_pending"
  public static let doneMarkerName = ".trifecta_onboarding_done"

  public static func pendingMarkerURL(paths: ConfigPaths) -> URL {
    paths.userDir.appendingPathComponent(pendingMarkerName)
  }

  public static func doneMarkerURL(paths: ConfigPaths) -> URL {
    paths.userDir.appendingPathComponent(doneMarkerName)
  }

  /// 是否应在本次启动时自动弹出首次引导（仅全新安装且尚未完成/跳过过引导时返回 true）
  public static func shouldAutoPresentFirstInstall(paths: ConfigPaths) -> Bool {
    let fm = FileManager.default
    let pending = pendingMarkerURL(paths: paths)
    let done = doneMarkerURL(paths: paths)
    return fm.fileExists(atPath: pending.path) && !fm.fileExists(atPath: done.path)
  }

  /// 消费 pending 标记并写入 done 标记，确保首次安装引导不会重复自动弹出
  public static func markCompleted(paths: ConfigPaths) {
    let fm = FileManager.default
    try? fm.createDirectory(at: paths.userDir, withIntermediateDirectories: true)
    try? fm.removeItem(at: pendingMarkerURL(paths: paths))
    let done = doneMarkerURL(paths: paths)
    if !fm.fileExists(atPath: done.path) {
      let stamp = ISO8601DateFormatter().string(from: Date()) + "\n"
      try? stamp.data(using: .utf8)?.write(to: done, options: .atomic)
    }
  }

  /// 进入引导前采集完整快照（新用户基线为干净默认值，老用户基线为当前有效配置）
  public static func captureSnapshot(
    paths: ConfigPaths,
    model: EffectiveModel?,
    isFirstInstall: Bool
  ) -> OnboardingSnapshot {
    let fm = FileManager.default
    let petExists = fm.fileExists(atPath: paths.petConfigFile.path)
    if isFirstInstall {
      return OnboardingSnapshot(
        isFirstInstall: true,
        style: .defaults,
        groupColors: .defaults,
        fuzzyPinyin: .defaults,
        petConfig: .defaults,
        petConfigFileExisted: petExists
      )
    }
    return OnboardingSnapshot(
      isFirstInstall: false,
      style: model?.style ?? .defaults,
      groupColors: model?.groupColors ?? .defaults,
      fuzzyPinyin: model?.fuzzyPinyin ?? .defaults,
      petConfig: PetConfigStore.load(paths: paths),
      petConfigFileExisted: petExists
    )
  }

  /// 退出引导（不保存任何调整）：
  /// - 新用户：恢复全部默认（并移除引导实时预览期间生成的临时 pet 配置，或恢复为默认）+ 标记已完成；
  /// - 老用户：严格恢复进入引导前的桌宠配置文件与运行状态（输入法 YAML 全程未落盘，无需回写）。
  public static func revertOnExit(
    snapshot: OnboardingSnapshot,
    paths: ConfigPaths,
    notifyPet: Bool = true
  ) {
    let fm = FileManager.default
    if snapshot.isFirstInstall {
      if !snapshot.petConfigFileExisted {
        try? fm.removeItem(at: paths.petConfigFile)
        if notifyPet {
          PetIPC.postConfigChanged()
          _ = PetConfigStore.launchPetIfNeeded(paths: paths)
        }
      } else {
        try? PetConfigStore.save(PetConfig.defaults, paths: paths, notify: notifyPet)
      }
      markCompleted(paths: paths)
      return
    }

    // 老用户：完整还原进入引导前的桌宠状态
    if snapshot.petConfigFileExisted {
      try? PetConfigStore.save(snapshot.petConfig, paths: paths, notify: notifyPet)
    } else {
      try? fm.removeItem(at: paths.petConfigFile)
      if notifyPet {
        PetIPC.postConfigChanged()
      }
    }
    if notifyPet {
      if snapshot.petConfig.enabled {
        _ = PetConfigStore.launchPetIfNeeded(paths: paths)
      } else {
        PetConfigStore.terminatePetIfRunning()
      }
    }
  }

  /// 确认应用引导中的所有选择：仅写入发生变化的输入法设置并重新部署，同时持久化桌宠配置。
  @discardableResult
  public static func commit(
    draft: OnboardingDraft,
    snapshot: OnboardingSnapshot,
    repo: SettingsRepository,
    deploy: Bool = true,
    notifyPet: Bool = true
  ) throws -> ApplyOutcome {
    var changeSet = ChangeSet()
    if draft.style != snapshot.style {
      changeSet.style = draft.style
    }
    if draft.groupColors != snapshot.groupColors {
      changeSet.groupColors = draft.groupColors
    }
    if draft.fuzzyPinyin != snapshot.fuzzyPinyin {
      changeSet.fuzzyPinyin = draft.fuzzyPinyin
    }

    let outcome: ApplyOutcome
    if changeSet != ChangeSet() {
      outcome = try repo.apply(changeSet, deploy: deploy)
    } else {
      outcome = ApplyOutcome(filesWritten: [], squirrelYamlCreated: false, imeRunning: Deployer.isIMERunning)
    }

    try PetConfigStore.save(draft.petConfig, paths: repo.paths, notify: notifyPet)
    if notifyPet {
      if draft.petConfig.enabled {
        _ = PetConfigStore.launchPetIfNeeded(paths: repo.paths)
      } else {
        PetConfigStore.terminatePetIfRunning()
      }
    }
    markCompleted(paths: repo.paths)
    return outcome
  }
}
