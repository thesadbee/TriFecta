//
//  合并多个 YAML 配置为设置页所需的当前有效值。
//
import Foundation
import Yams

public enum SquirrelYamlSource: Equatable {
  case user(URL)
  case shared(URL)
}

public struct StyleValues: Equatable, Codable, Sendable {
  public var colorScheme: String
  public var candidateListLayout: String   // 候选列表布局，linear 横排，vertical 竖排
  public var textOrientation: String       // 文字方向，horizontal 水平，vertical 垂直
  public var fontFace: String
  public var fontPoint: Double
  public var candidateFormat: String
  /// 候选框液态玻璃程度：0=完全液态玻璃（透明底、露玻璃模糊），1=完全不透明（微微发白）。
  /// 连续无极取值，写入 style/glass_opacity。
  public var glassOpacity: Double

  public init(colorScheme: String, candidateListLayout: String, textOrientation: String,
              fontFace: String, fontPoint: Double, candidateFormat: String,
              glassOpacity: Double = 0) {
    self.colorScheme = colorScheme
    self.candidateListLayout = candidateListLayout
    self.textOrientation = textOrientation
    self.fontFace = fontFace
    self.fontPoint = fontPoint
    self.candidateFormat = candidateFormat
    self.glassOpacity = glassOpacity
  }

  /// 与 SharedSupport 基线一致的缺省 UI 值（readStyle 回退与 AppState 初始快照共用）
  public static let defaults = StyleValues(
    colorScheme: "native", candidateListLayout: "linear", textOrientation: "horizontal",
    fontFace: "Avenir", fontPoint: 15, candidateFormat: "[label]. [candidate] [comment]"
  )
}

/// 三色分组的工作模式。
public enum TriColorMode: String, Equatable, CaseIterable, Codable, Sendable {
  case trigger = "trigger"   // 触发键打开三色一级菜单
  case dwell = "dwell"       // 常驻：无触发键自动打开一级菜单
  case slider = "slider"     // 滑块：常驻显示某组二级菜单, 触发键平移组
}

public struct GroupColorsValues: Equatable, Codable, Sendable {
  public var enabled: Bool
  public var red: UInt32
  public var yellow: UInt32
  public var green: UInt32
  /// 三色分组的触发键：mac keyCode（数字）。默认 50 = ` 键（UI 显示为 ~）。
  /// 主程序据此拦截该键在候选展开时进入三色的功能。（触发模式）
  public var triggerKey: Int
  /// 当前模式：trigger / dwell / slider。
  public var mode: TriColorMode
  /// 常驻模式：第1组第2个候选的选字键（默认 50 = ` 键，UI 显示 ~）。
  public var dwellSecondKey: Int
  /// 常驻模式：第1组第3个候选的选字键（默认 48 = Tab）。
  public var dwellThirdKey: Int
  /// 常驻模式：进第2/3组二级菜单后，用 1/2/3 选词，还是用 `~/tab（与第1组一致）。
  public var dwellUseDefaultKeysInGroup: Bool
  /// 滑块模式：触发键（默认 50 = ` 键，UI 显示 ~）。
  public var sliderTriggerKey: Int
  /// 滑块模式：回退键（返回上一组，默认 48 = Tab）。
  public var sliderBackKey: Int
  /// 是否屏蔽在 TriFecta 下短按 Caps Lock（中/英键）误切到系统 ABC（保留长按 Caps Lock 大写锁定）。默认关闭。
  public var blockCapsLockABCSwitch: Bool
  /// 切换应用时是否保持当前中/英文状态（忽略 app_options 的 ascii_mode 并在各应用会话间同步中/英文）。默认开启。
  public var preserveLanguageAcrossApps: Bool

  public init(enabled: Bool, red: UInt32, yellow: UInt32, green: UInt32,
              triggerKey: Int = 50,
              mode: TriColorMode = .trigger,
              dwellSecondKey: Int = 50,
              dwellThirdKey: Int = 48,
              dwellUseDefaultKeysInGroup: Bool = false,
              sliderTriggerKey: Int = 50,
              sliderBackKey: Int = 48,
              blockCapsLockABCSwitch: Bool = false,
              preserveLanguageAcrossApps: Bool = true) {
    self.enabled = enabled
    self.red = red
    self.yellow = yellow
    self.green = green
    self.triggerKey = triggerKey
    self.mode = mode
    self.dwellSecondKey = dwellSecondKey
    self.dwellThirdKey = dwellThirdKey
    self.dwellUseDefaultKeysInGroup = dwellUseDefaultKeysInGroup
    self.sliderTriggerKey = sliderTriggerKey
    self.sliderBackKey = sliderBackKey
    self.blockCapsLockABCSwitch = blockCapsLockABCSwitch
    self.preserveLanguageAcrossApps = preserveLanguageAcrossApps
  }

  /// 与 sources/SquirrelView.swift 硬编码值一致（0xAABBGGRR：alpha、blue、green、red）
  public static let defaults = GroupColorsValues(
    enabled: true, red: 0xAD2933F0, yellow: 0xAD00B8F2, green: 0xAD45BD24
  )
}

/// Rime 原生 `speller/algebra` 模糊拼音配置（默认开启平翘舌 + 前后鼻音）。
public struct FuzzyPinyinConfig: Equatable, Codable, Sendable {
  /// 总开关（默认开启）
  public var enabled: Bool
  /// 平翘舌：z↔zh, c↔ch, s↔sh（默认开启）
  public var zhZ: Bool
  /// 前后鼻音：an↔ang（默认开启）
  public var anAng: Bool
  /// 前后鼻音：en↔eng, in↔ing（默认开启）
  public var enEng: Bool
  /// 边鼻音：l↔n（默认关闭）
  public var lN: Bool
  /// 唇齿/舌根：f↔h（默认关闭）
  public var fH: Bool
  /// 卷舌/边音：r↔l（默认关闭）
  public var rL: Bool
  /// 复韵母：ian↔iang（默认关闭）
  public var ianIang: Bool
  /// 复韵母：uan↔uang（默认关闭）
  public var uanUang: Bool

  public init(
    enabled: Bool = true,
    zhZ: Bool = true,
    anAng: Bool = true,
    enEng: Bool = true,
    lN: Bool = false,
    fH: Bool = false,
    rL: Bool = false,
    ianIang: Bool = false,
    uanUang: Bool = false
  ) {
    self.enabled = enabled
    self.zhZ = zhZ
    self.anAng = anAng
    self.enEng = enEng
    self.lN = lN
    self.fH = fH
    self.rL = rL
    self.ianIang = ianIang
    self.uanUang = uanUang
  }

  public static let defaults = FuzzyPinyinConfig()

  public var hasAnyGroupEnabled: Bool {
    zhZ || anAng || enEng || lN || fH || rL || ianIang || uanUang
  }

  /// 规则常量（与 data/plum/pinyin.yaml 保持严格一致；使用 fuzz 运算保留精确度标记，
  /// 配合 fuzzy_priority_filter 实现精确拼音优先与按输入动态调频）
  public static let rulesZhZ = [
    "fuzz/^([zcs])h/$1/",
    "fuzz/^([zcs])([^h])/$1h$2/",
  ]
  public static let rulesAnAng = [
    "fuzz/^([bpmfdtnlgkhwy]|[zcs]h?|r)?an$/$1ang/",
    "fuzz/^([bpmfdtnlgkhwy]|[zcs]h?|r)?ang$/$1an/",
  ]
  public static let rulesEnEng = [
    "fuzz/([ei])n$/$1ng/",
    "fuzz/([ei])ng$/$1n/",
  ]
  public static let rulesLN = [
    "fuzz/^n/l/",
    "fuzz/^l/n/",
  ]
  public static let rulesFH = [
    "fuzz/^f/h/",
    "fuzz/^h/f/",
  ]
  public static let rulesRL = [
    "fuzz/^r/l/",
    "fuzz/^l/r/",
  ]
  public static let rulesIanIang = [
    "fuzz/ian$/iang/",
    "fuzz/iang$/ian/",
  ]
  public static let rulesUanUang = [
    "fuzz/uan$/uang/",
    "fuzz/uang$/uan/",
  ]

  /// luna_pinyin 基础非模糊音规则（简拼 + 容错拼写 + 按键纠错）
  public static let baseNonFuzzyAlgebraRules = [
    "abbrev/^([a-z]).+$/$1/",
    "abbrev/^([zcs]h).+$/$1/",
    "derive/^([nl])ve$/$1ue/correction",
    "derive/^([jqxy])u/$1v/correction",
    "derive/un$/uen/correction",
    "derive/ui$/uei/correction",
    "derive/iu$/iou/correction",
    "derive/([aeiou])ng$/$1gn/correction",
    "derive/([dtngkhrzcs])o(u|ng)$/$1o/correction",
    "derive/ong$/on/correction",
    "derive/ao$/oa/correction",
    "derive/([iu])a(o|ng?)$/a$1$2/correction",
  ]

  /// 生成完整 `speller/algebra` 列表（模糊音规则在简拼之前，确保简拼也继承模糊音）。
  public func resolvedAlgebraRules() -> [String] {
    var rules: [String] = []
    if enabled {
      if zhZ { rules.append(contentsOf: Self.rulesZhZ) }
      if anAng { rules.append(contentsOf: Self.rulesAnAng) }
      if enEng { rules.append(contentsOf: Self.rulesEnEng) }
      if lN { rules.append(contentsOf: Self.rulesLN) }
      if fH { rules.append(contentsOf: Self.rulesFH) }
      if rL { rules.append(contentsOf: Self.rulesRL) }
      if ianIang { rules.append(contentsOf: Self.rulesIanIang) }
      if uanUang { rules.append(contentsOf: Self.rulesUanUang) }
    }
    rules.append(contentsOf: Self.baseNonFuzzyAlgebraRules)
    return rules
  }

  /// 从 YAML `speller/algebra` 规则列表中反解析当前模糊音状态（兼容 v1.2.1 fuzz/ 与 v1.2.0 derive/）。
  public static func parse(fromRules rules: [String]) -> FuzzyPinyinConfig {
    let set = Set(rules)
    let zhZ = set.contains(rulesZhZ[0]) || set.contains("derive/^([zcs])h/$1/") || set.contains("pinyin:/fuzzy_zh_z") || set.contains("pinyin:/zh_z_bufen")
    let anAng = set.contains(rulesAnAng[0]) || set.contains("derive/^([bpmfdtnlgkhwy]|[zcs]h?|r)?an$/$1ang/") || set.contains("pinyin:/fuzzy_an_ang")
    let enEng = set.contains(rulesEnEng[0]) || set.contains("derive/([ei])n$/$1ng/") || set.contains("pinyin:/fuzzy_en_eng") || set.contains("pinyin:/en_eng_bufen")
    let lN = set.contains(rulesLN[0]) || set.contains("derive/^n/l/") || set.contains("pinyin:/fuzzy_l_n") || set.contains("pinyin:/n_l_bufen")
    let fH = set.contains(rulesFH[0]) || set.contains("derive/^f/h/") || set.contains("pinyin:/fuzzy_f_h") || set.contains("pinyin:/hu_f_buhun")
    let rL = set.contains(rulesRL[0]) || set.contains("derive/^r/l/") || set.contains("pinyin:/fuzzy_r_l") || set.contains("pinyin:/r_l_bufen")
    let ianIang = set.contains(rulesIanIang[0]) || set.contains("derive/ian$/iang/") || set.contains("pinyin:/fuzzy_ian_iang")
    let uanUang = set.contains(rulesUanUang[0]) || set.contains("derive/uan$/uang/") || set.contains("pinyin:/fuzzy_uan_uang")
    let anyOn = zhZ || anAng || enEng || lN || fH || rL || ianIang || uanUang
    return FuzzyPinyinConfig(
      enabled: anyOn,
      zhZ: zhZ,
      anAng: anAng,
      enEng: enEng,
      lN: lN,
      fH: fH,
      rL: rL,
      ianIang: ianIang,
      uanUang: uanUang
    )
  }
}

public struct EffectiveModel {
  public let style: StyleValues
  public let colorSchemes: [(id: String, name: String)]
  public let groupColors: GroupColorsValues
  public let fuzzyPinyin: FuzzyPinyinConfig
  public let schemas: [SchemaInfo]
  public let schemaList: [String]
  /// 用户是否已自定义方案列表（未自定义时显示推荐默认：简中 + 繁中）
  public let schemaListCustomized: Bool
  /// schemaID -> switchIndex -> 有效 reset（含 schema 默认）
  public let switchResets: [String: [Int: Int]]
  /// schemaID -> 用户 custom 文件里显式声明过 reset 的开关索引（区分"用户已保存"与"schema 默认"）
  public let userResetPatchKeys: [String: Set<Int>]
  public let squirrelYamlSource: SquirrelYamlSource
  public let userSquirrelYamlExists: Bool
}

public enum RimeModel {
  // MARK: 基础读取

  /// 解析 YAML 文本为 Node
  public static func compose(_ text: String) throws -> Node {
    guard let node = try Yams.compose(yaml: text) else {
      throw YamlLineEditor.EditorError.malformed("YAML 解析失败")
    }
    return node
  }

  public static func boolScalar(_ node: Node?) -> Bool? {
    guard let s = node?.string?.lowercased() else { return nil }
    switch s {
    case "true", "yes", "on", "1": return true
    case "false", "no", "off", "0": return false
    default: return nil
    }
  }

  /// 解析 0xAABBGGRR / 0xBBGGRR 十六进制字符串为 UInt32（6 位补全 alpha，与输入法解析一致）
  public static func hexColorValue(_ s: String) -> UInt32? {
    guard s.lowercased().hasPrefix("0x") else { return nil }
    let hex = String(s.dropFirst(2))
    guard (hex.count == 8 || hex.count == 6), hex.allSatisfy({ $0.isHexDigit }) else { return nil }
    if hex.count == 8 {
      return UInt32(hex, radix: 16)
    }
    return 0xFF000000 | (UInt32(hex, radix: 16) ?? 0)
  }

  public static func hexColor(_ node: Node?) -> UInt32? {
    guard let s = node?.string else { return nil }
    return hexColorValue(s)
  }

  /// 解析整数值（用于 group_colors/trigger_key 这类 keyCode）。
  public static func intScalar(_ node: Node?) -> Int? {
    guard let s = node?.string else { return nil }
    return Int(s.trimmingCharacters(in: .whitespaces))
  }

  public static func hexDump(_ value: UInt32) -> String {
    String(format: "0x%08X", value)
  }

  // MARK: squirrel.yaml 读取

  /// 读取用户级 squirrel.yaml；不存在时读 SharedSupport 基线（等价输入法的 fallback）
  public static func loadSquirrelYaml(paths: ConfigPaths) throws -> (source: SquirrelYamlSource, node: Node) {
    let userURL = paths.userSquirrelYaml
    if FileManager.default.fileExists(atPath: userURL.path) {
      let text = try String(contentsOf: userURL, encoding: .utf8)
      return (.user(userURL), try compose(text))
    }
    let text = try String(contentsOf: paths.sharedSquirrelYaml, encoding: .utf8)
    return (.shared(paths.sharedSquirrelYaml), try compose(text))
  }

  public static func readStyle(_ node: Node) -> StyleValues {
    let style = node["style"]
    let d = StyleValues.defaults
    let schemeID = style?["color_scheme"]?.string ?? d.colorScheme
    // color_scheme 可能带引号或不是合法方案；全部原样给 UI，由 UI 兜底显示
    let layout = style?["candidate_list_layout"]?.string ?? d.candidateListLayout
    let orientation = style?["text_orientation"]?.string ?? d.textOrientation
    let fontFace = style?["font_face"]?.string ?? d.fontFace
    let fontPoint = style?["font_point"]?.float.map { $0 } ?? style?["font_point"]?.int.map { Double($0) } ?? d.fontPoint
    let format = style?["candidate_format"]?.string ?? d.candidateFormat
    let glass = style?["glass_opacity"]?.float.map { Double($0) } ?? d.glassOpacity
    return StyleValues(colorScheme: schemeID, candidateListLayout: layout,
                       textOrientation: orientation, fontFace: fontFace,
                       fontPoint: fontPoint, candidateFormat: format,
                       glassOpacity: max(0, min(1, glass)))
  }

  public static func readColorSchemes(_ node: Node) -> [(id: String, name: String)] {
    guard let pairs = node["preset_color_schemes"]?.mapPairs else { return [] }
    return pairs.map { (key, value) -> (id: String, name: String) in
      (id: key.scalarString ?? "", name: value["name"]?.string ?? key.scalarString ?? "")
    }
    .sorted { $0.id < $1.id }
  }

  public static func readGroupColors(_ node: Node) -> GroupColorsValues {
    let gc = node["group_colors"]
    let defaults = GroupColorsValues.defaults
    return GroupColorsValues(
      enabled: boolScalar(gc?["enabled"]) ?? defaults.enabled,
      red: hexColor(gc?["red"]) ?? defaults.red,
      yellow: hexColor(gc?["yellow"]) ?? defaults.yellow,
      green: hexColor(gc?["green"]) ?? defaults.green,
      triggerKey: intScalar(gc?["trigger_key"]) ?? defaults.triggerKey,
      mode: TriColorMode(rawValue: gc?["mode"]?.string ?? "") ?? defaults.mode,
      dwellSecondKey: intScalar(gc?["dwell_second_key"]) ?? defaults.dwellSecondKey,
      dwellThirdKey: intScalar(gc?["dwell_third_key"]) ?? defaults.dwellThirdKey,
      dwellUseDefaultKeysInGroup: boolScalar(gc?["dwell_use_default_keys_in_group"]) ?? defaults.dwellUseDefaultKeysInGroup,
      sliderTriggerKey: intScalar(gc?["slider_trigger_key"]) ?? defaults.sliderTriggerKey,
      sliderBackKey: intScalar(gc?["slider_back_key"]) ?? defaults.sliderBackKey,
      blockCapsLockABCSwitch: boolScalar(gc?["block_caps_lock_abc_switch"]) ?? defaults.blockCapsLockABCSwitch,
      preserveLanguageAcrossApps: boolScalar(gc?["preserve_language_across_apps"]) ?? defaults.preserveLanguageAcrossApps
    )
  }

  /// 读取模糊拼音有效配置：优先读取当前主拼音方案的 `<schema>.custom.yaml` 中 `patch.speller/algebra`，
  /// 缺失时回退到 `luna_pinyin.custom.yaml` / `luna_pinyin_simp.custom.yaml`，再缺失则返回默认（开启）。
  public static func readFuzzyPinyin(paths: ConfigPaths, schemaList: [String]) throws -> FuzzyPinyinConfig {
    var candidates: [String] = schemaList.filter { $0.hasPrefix("luna_pinyin") }
    for fallback in ["luna_pinyin", "luna_pinyin_simp"] where !candidates.contains(fallback) {
      candidates.append(fallback)
    }
    for schemaID in candidates {
      guard let patch = try readCustomPatch(paths: paths, fileName: "\(schemaID).custom.yaml") else { continue }
      if let seq = patch["speller/algebra"]?.seqNodes {
        let rules = seq.compactMap { $0.scalarString }
        return FuzzyPinyinConfig.parse(fromRules: rules)
      }
      if let patchSeq = patch["speller/algebra"]?["__patch"]?.seqNodes {
        let rules = patchSeq.compactMap { $0.scalarString }
        return FuzzyPinyinConfig.parse(fromRules: rules)
      }
    }
    return .defaults
  }

  // MARK: default.custom.yaml / default.yaml

  /// 推荐默认方案：只留一个朙月拼音（luna_pinyin），并通过简繁开关 reset=1
  /// 推荐默认只留一个朙月拼音并强制简体（不挂一堆方案）。
  public static let recommendedSchemaList = ["luna_pinyin"]

  /// 读取用户级 custom 文件的 patch 内容（文件不存在返回 nil）
  public static func readCustomPatch(paths: ConfigPaths, fileName: String) throws -> Node? {
    let url = paths.userDir.appendingPathComponent(fileName)
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    let text = try String(contentsOf: url, encoding: .utf8)
    let node = try compose(text)
    return node["patch"]
  }

  /// 有效 schema_list：用户 patch 的 schema_list 优先；未自定义时使用推荐默认
  /// （简中 + 繁中两个最佳方案，而非 SharedSupport 基线的一大堆）
  public static func readSchemaList(paths: ConfigPaths) throws -> [String] {
    if let patch = try readCustomPatch(paths: paths, fileName: "default.custom.yaml"),
       let seq = patch["schema_list"]?.seqNodes {
      let ids = seq.compactMap { $0["schema"]?.string }
      if !ids.isEmpty { return ids }
    }
    return recommendedSchemaList
  }

  /// 用户是否已自定义方案列表（default.custom.yaml 存在 patch.schema_list）
  public static func isSchemaListCustomized(paths: ConfigPaths) throws -> Bool {
    if let patch = try readCustomPatch(paths: paths, fileName: "default.custom.yaml"),
       let seq = patch["schema_list"]?.seqNodes, !seq.isEmpty {
      return true
    }
    return false
  }

  /// 某 schema 开关的有效 reset（用户 <schema>.custom.yaml 的 "switches/@N/reset" 优先），
  /// 一并返回用户显式声明过的索引（用于区分"用户已保存"与"schema 默认值"）。
  public static func readSwitchResets(paths: ConfigPaths, schema: SchemaInfo) throws -> (resets: [Int: Int], patchKeys: Set<Int>) {
    var resets: [Int: Int] = [:]
    for sw in schema.switches {
      resets[sw.index] = sw.reset ?? 0
    }
    var patchKeys: Set<Int> = []
    if let patch = try readCustomPatch(paths: paths, fileName: "\(schema.id).custom.yaml"),
       let mapping = patch.mapPairs {
      for (key, value) in mapping {
        guard let keyStr = key.string, keyStr.hasPrefix("switches/@"), keyStr.hasSuffix("/reset") else { continue }
        let mid = keyStr.dropFirst("switches/@".count).dropLast("/reset".count)
        guard let idx = Int(mid) else { continue }
        resets[idx] = value.int
        patchKeys.insert(idx)
      }
    }
    return (resets, patchKeys)
  }

  // MARK: 汇总

  public static func effectiveModel(paths: ConfigPaths) throws -> EffectiveModel {
    let (source, node) = try loadSquirrelYaml(paths: paths)
    let schemas = try RimeSchemas.scan(sharedSupport: paths.sharedSupport)
    // default.custom.yaml 只解析一次，同时得出 schemaList 与 schemaListCustomized
    let defaultPatch = try readCustomPatch(paths: paths, fileName: "default.custom.yaml")
    let customIds = defaultPatch?["schema_list"]?.seqNodes?.compactMap { $0["schema"]?.string } ?? []
    let schemaListCustomized = !customIds.isEmpty
    let schemaList = schemaListCustomized ? customIds : recommendedSchemaList
    var switchResets: [String: [Int: Int]] = [:]
    var userResetPatchKeys: [String: Set<Int>] = [:]
    for schema in schemas {
      let (resets, patchKeys) = try readSwitchResets(paths: paths, schema: schema)
      switchResets[schema.id] = resets
      if !patchKeys.isEmpty { userResetPatchKeys[schema.id] = patchKeys }
    }
    let fuzzyPinyin = try readFuzzyPinyin(paths: paths, schemaList: schemaList)
    return EffectiveModel(
      style: readStyle(node),
      colorSchemes: readColorSchemes(node),
      groupColors: readGroupColors(node),
      fuzzyPinyin: fuzzyPinyin,
      schemas: schemas,
      schemaList: schemaList,
      schemaListCustomized: schemaListCustomized,
      switchResets: switchResets,
      userResetPatchKeys: userResetPatchKeys,
      squirrelYamlSource: source,
      userSquirrelYamlExists: FileManager.default.fileExists(atPath: paths.userSquirrelYaml.path)
    )
  }
}
