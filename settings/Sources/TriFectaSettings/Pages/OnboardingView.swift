//
//  首次安装「交互与设置引导」轻量化卡片向导：
//    - Step 1：跟着选 3 个词亲身体验「触发 / 常驻 / 滑块」三模式，并当场挑选顺手的默认模式；
//    - Step 2：三色配色 + 液态玻璃透明度实时可视化预览；
//    - Step 3：吐司猫桌宠开关、中/英文模块化毛色与瞳孔搭配、尺寸与光标距离实时桌面预览；
//    - Step 4：模糊拼音 / Caps Lock 屏蔽快捷开关与一键应用；
//    - 全程常驻「退出（不保存）」按钮：新用户退出全部走默认，老用户退出严格还原进入前状态。
//
import AppKit
import SwiftUI
import TriFectaSettingsCore

struct OnboardingSheetView: View {
  @EnvironmentObject private var state: AppState
  @Environment(\.appTheme) private var theme

  let isFirstInstall: Bool
  let onDismiss: (_ committed: Bool) -> Void

  enum Step: Int, CaseIterable, Identifiable {
    case modes = 0
    case colors = 1
    case pet = 2
    case finish = 3

    var id: Int { rawValue }
    var title: String {
      switch self {
      case .modes: return "三模式体验"
      case .colors: return "三色与透明"
      case .pet: return "吐司猫桌宠"
      case .finish: return "完成设置"
      }
    }
  }

  @State private var step: Step = .modes
  @State private var snapshot: OnboardingSnapshot?
  @State private var draft: OnboardingDraft = .cleanDefaults
  @State private var skins: [PetSkinDescriptor] = []
  @State private var editingEnglishPet = false
  @State private var isApplying = false
  @State private var applyError: String?
  @State private var completedChallenges: Set<TriColorMode> = []

  // Step 1 交互模拟器状态
  @State private var activePracticeMode: TriColorMode = .trigger
  @State private var simGroupOpen = false
  @State private var simSelectedGroup: Int? = nil
  @State private var simSliderGroup: Int = 0
  @State private var simFeedback: String = ""
  @State private var simCelebrated = false
  @State private var keyMonitor: Any?

  private struct PracticeLesson {
    let mode: TriColorMode
    let title: String
    let subtitle: String
    let pinyin: String
    let candidates: [String]
    let targetIndex: Int // 0..8
    let hint: String
  }

  private let lessons: [PracticeLesson] = [
    PracticeLesson(
      mode: .trigger,
      title: "触发模式",
      subtitle: "平时不打扰，需要时按 ～ 展开红/黄/绿三色",
      pinyin: "tu si",
      candidates: ["吐丝", "土司", "图四", "徒四", "兔丝", "突袭", "途司", "吐司", "丝滑"],
      targetIndex: 7, // 第 8 个：绿组第 2 个
      hint: "按 ～ 开启三色 → 按 3 选绿组 → 按 2 选中「吐司」"
    ),
    PracticeLesson(
      mode: .dwell,
      title: "常驻模式",
      subtitle: "候选框直接红/黄/绿展开，无需触发键，1/2/3 直接选组",
      pinyin: "lan mao",
      candidates: ["猫咪", "懒猫", "烂矛", "兰茂", "蓝猫", "栏帽", "三花", "橘猫", "奶牛"],
      targetIndex: 4, // 第 5 个：黄组第 2 个
      hint: "三色已常驻展开：按 2 聚焦黄组 → 再按 2 选中「蓝猫」"
    ),
    PracticeLesson(
      mode: .slider,
      title: "滑块模式",
      subtitle: "二级菜单常驻，～ 向前滑一组、Tab 回退，按 1/2/3 一键出字",
      pinyin: "qi fei",
      candidates: ["起飞吧", "七飞", "气愤", "丝滑", "干脆", "起飞", "顺手", "真香", "秒选"],
      targetIndex: 5, // 第 6 个：第 2 组第 3 个
      hint: "按 ～ 把滑块移到第 2 组 → 直接按 3 选中「起飞」"
    ),
  ]

  private var currentLesson: PracticeLesson {
    lessons.first(where: { $0.mode == activePracticeMode }) ?? lessons[0]
  }

  private var activeModularSkin: PetSkinDescriptor? {
    skins.first(where: { $0.id == draft.petConfig.skinId && $0.supportsModularRecolor })
      ?? skins.first(where: { $0.supportsModularRecolor })
  }

  var body: some View {
    VStack(spacing: 0) {
      headerBar
      Divider()

      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          switch step {
          case .modes: stepModesContent
          case .colors: stepColorsContent
          case .pet: stepPetContent
          case .finish: stepFinishContent
          }
        }
        .padding(18)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)

      Divider()
      footerBar
    }
    .frame(width: 780, height: 590)
    .background(theme.canvas)
    .preferredColorScheme(theme.isDark ? .dark : .light)
    .onAppear {
      initializeSession()
      installKeyMonitor()
    }
    .onDisappear {
      removeKeyMonitor()
    }
    .onChange(of: step) { newStep in
      if newStep == .modes {
        resetSimulator(for: activePracticeMode)
      }
    }
  }

  // MARK: - Header & Footer

  private var headerBar: some View {
    HStack(spacing: 12) {
      HStack(spacing: 9) {
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let appIcon = NSImage(contentsOf: iconURL) {
          Image(nsImage: appIcon)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: 30, height: 30)
        }
        VStack(alignment: .leading, spacing: 1) {
          Text(isFirstInstall ? "欢迎使用 TriFecta · 快速上手引导" : "TriFecta 交互与设置引导")
            .font(.system(size: 14.5, weight: .semibold))
          Text("1 分钟摸清三色选字，配色、透明与桌宠均可实时预览")
            .font(.system(size: 11))
            .foregroundColor(.secondary)
        }
      }

      Spacer()

      // 步骤进度胶囊（可自由点击跳转）
      HStack(spacing: 5) {
        ForEach(Step.allCases) { s in
          let active = (step == s)
          Button {
            withAnimation(.easeInOut(duration: 0.18)) { step = s }
          } label: {
            HStack(spacing: 4) {
              Text("\(s.rawValue + 1)")
                .font(.system(size: 10, weight: .bold))
                .frame(width: 16, height: 16)
                .background(Circle().fill(active ? theme.accent : Color.primary.opacity(0.12)))
                .foregroundColor(active ? .white : .secondary)
              Text(s.title)
                .font(.system(size: 11, weight: active ? .semibold : .regular))
                .foregroundColor(active ? .primary : .secondary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(
              Capsule().fill(active ? theme.accent.opacity(0.12) : Color.clear)
            )
          }
          .buttonStyle(.plain)
        }
      }

      Button {
        exitWithoutSaving()
      } label: {
        Label("退出", systemImage: "xmark.circle")
          .font(.system(size: 11.5, weight: .medium))
      }
      .buttonStyle(.bordered)
      .controlSize(.small)
      .help(isFirstInstall ? "退出引导：放弃刚才的所有调整，一切使用默认设置" : "退出引导：不保存刚才的任何调整，恢复进入引导前的设置")
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 12)
    .background(.ultraThinMaterial)
  }

  private var footerBar: some View {
    HStack(spacing: 10) {
      Button(isFirstInstall ? "退出（使用默认）" : "退出（不保存）") {
        exitWithoutSaving()
      }
      .buttonStyle(.bordered)
      .keyboardShortcut(.escape, modifiers: [])

      if let err = applyError {
        Text(err)
          .font(.system(size: 11))
          .foregroundColor(.red)
          .lineLimit(1)
      } else {
        Text(isFirstInstall ? "点击退出将不保存任何更改并全部使用默认设置" : "点击退出将自动退回进入引导前的原始设置")
          .font(.system(size: 11))
          .foregroundColor(.secondary)
          .lineLimit(1)
      }

      Spacer()

      if step.rawValue > 0 {
        Button("上一步") {
          withAnimation(.easeInOut(duration: 0.18)) {
            step = Step(rawValue: step.rawValue - 1) ?? .modes
          }
        }
        .buttonStyle(.bordered)
      }

      if step != .finish {
        Button("下一步") {
          withAnimation(.easeInOut(duration: 0.18)) {
            step = Step(rawValue: step.rawValue + 1) ?? .finish
          }
        }
        .buttonStyle(.borderedProminent)
      } else {
        Button {
          commitAndFinish()
        } label: {
          if isApplying {
            HStack(spacing: 6) {
              ProgressView().controlSize(.small)
              Text("正在应用…")
            }
          } else {
            Label("应用并开始使用", systemImage: "checkmark.circle.fill")
          }
        }
        .buttonStyle(.borderedProminent)
        .disabled(isApplying)
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 11)
    .background(.ultraThinMaterial)
  }

  // MARK: - Step 1: 3-Mode Interactive Practice & Default Mode Selection

  private var stepModesContent: some View {
    VStack(alignment: .leading, spacing: 14) {
      // 3 个词体验切换栏
      HStack(spacing: 10) {
        ForEach(lessons, id: \.mode) { lesson in
          let isCurrent = (activePracticeMode == lesson.mode)
          let isDone = completedChallenges.contains(lesson.mode)
          Button {
            activePracticeMode = lesson.mode
            resetSimulator(for: lesson.mode)
          } label: {
            HStack(spacing: 8) {
              Image(systemName: isDone ? "checkmark.circle.fill" : (isCurrent ? "play.circle.fill" : "circle"))
                .font(.system(size: 15))
                .foregroundColor(isDone ? .green : (isCurrent ? theme.accent : .secondary))
              VStack(alignment: .leading, spacing: 2) {
                Text("体验 · \(lesson.title)")
                  .font(.system(size: 12.5, weight: .semibold))
                  .foregroundColor(.primary)
                Text("目标词：「\(lesson.candidates[lesson.targetIndex])」")
                  .font(.system(size: 10.5))
                  .foregroundColor(.secondary)
              }
              Spacer(minLength: 0)
            }
            .padding(10)
            .background(
              RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isCurrent ? theme.accent.opacity(0.11) : theme.card)
            )
            .overlay(
              RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(isCurrent ? theme.accent : Color.primary.opacity(0.09), lineWidth: isCurrent ? 1.6 : 1)
            )
          }
          .buttonStyle(.plain)
        }
      }

      // 实时三色候选框互动沙盒（支持真键盘直接按键，也可点按下方虚拟键帽）
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
              Text(currentLesson.title)
                .font(.system(size: 14, weight: .bold))
              Text("（已完成 \(completedChallenges.count)/3）")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(completedChallenges.count == 3 ? .green : theme.accent)
            }
            Text(currentLesson.hint)
              .font(.system(size: 12))
              .foregroundColor(.secondary)
          }
          Spacer()
          Button("重练此词") {
            resetSimulator(for: activePracticeMode)
          }
          .buttonStyle(.bordered)
          .controlSize(.small)
        }

        // 模拟候选框本体（直接响应当前 draft 的三色与透明度）
        ZStack {
          liveWallpaperBackdrop
          VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
              Text(currentLesson.pinyin)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundColor(.primary)
              Text("|")
                .foregroundColor(theme.accent)
              Spacer()
              if simCelebrated {
                Label("选中「\(currentLesson.candidates[currentLesson.targetIndex])」✓", systemImage: "sparkles")
                  .font(.system(size: 11.5, weight: .semibold))
                  .foregroundColor(.green)
              } else if !simFeedback.isEmpty {
                Text(simFeedback)
                  .font(.system(size: 11))
                  .foregroundColor(.orange)
              }
            }

            candidateCapsuleBar(
              candidates: currentLesson.candidates,
              targetIndex: currentLesson.targetIndex,
              showsGroups: simGroupOpen,
              selectedGroup: activePracticeMode == .slider ? simSliderGroup : simSelectedGroup
            )
          }
          .padding(.horizontal, 14)
          .padding(.vertical, 12)
          .background(candidateGlassBackground)
          .padding(14)
        }
        .frame(height: 128)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

        // 可直接用键盘敲，也可点按的互动键帽条
        HStack(spacing: 8) {
          Text("直接按键盘或点按体验：")
            .font(.system(size: 11.5))
            .foregroundColor(.secondary)
          if activePracticeMode == .trigger {
            practiceKeyButton("~ 触发三色", highlight: !simGroupOpen && !simCelebrated) { handlePracticeKey(50) }
          } else if activePracticeMode == .slider {
            practiceKeyButton("~ 向右滑组", highlight: simSliderGroup != (currentLesson.targetIndex / 3) && !simCelebrated) { handlePracticeKey(50) }
            practiceKeyButton("Tab 回退一组", highlight: false) { handlePracticeKey(48) }
          }
          let targetGroup = currentLesson.targetIndex / 3
          let targetInGroup = currentLesson.targetIndex % 3
          ForEach(0..<3, id: \.self) { idx in
            let shouldHighlight: Bool = {
              if simCelebrated { return false }
              switch activePracticeMode {
              case .trigger:
                if !simGroupOpen { return false }
                return (simSelectedGroup == nil) ? (idx == targetGroup) : (idx == targetInGroup)
              case .dwell:
                return (simSelectedGroup == nil) ? (idx == targetGroup) : (idx == targetInGroup)
              case .slider:
                return simSliderGroup == targetGroup && idx == targetInGroup
              }
            }()
            practiceKeyButton("数字 \(idx + 1)", highlight: shouldHighlight) {
              handlePracticeKey(UInt16(18 + idx))
            }
          }
          Spacer()
        }
      }
      .padding(14)
      .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.card))
      .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))

      // 当场挑选默认工作模式
      VStack(alignment: .leading, spacing: 8) {
        Text("挑一个最顺手的作为你的默认模式：")
          .font(.system(size: 13, weight: .semibold))
        HStack(spacing: 10) {
          ForEach(lessons, id: \.mode) { lesson in
            let picked = (draft.groupColors.mode == lesson.mode)
            Button {
              draft.groupColors.mode = lesson.mode
            } label: {
              VStack(alignment: .leading, spacing: 5) {
                HStack {
                  Text(lesson.title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.primary)
                  Spacer()
                  Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(picked ? theme.accent : .secondary)
                }
                Text(lesson.subtitle)
                  .font(.system(size: 11))
                  .foregroundColor(.secondary)
                  .fixedSize(horizontal: false, vertical: true)
              }
              .padding(11)
              .frame(maxWidth: .infinity, alignment: .leading)
              .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                  .fill(picked ? theme.accent.opacity(0.11) : theme.card)
              )
              .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                  .stroke(picked ? theme.accent : Color.primary.opacity(0.09), lineWidth: picked ? 1.8 : 1)
              )
            }
            .buttonStyle(.plain)
          }
        }
      }
    }
  }

  // MARK: - Step 2: Tri-Color Palette & Glass Opacity Live Preview

  private var stepColorsContent: some View {
    VStack(alignment: .leading, spacing: 14) {
      // 实时模拟桌面壁纸上的液态玻璃候选框预览
      ZStack {
        liveWallpaperBackdrop
        VStack(alignment: .leading, spacing: 8) {
          HStack {
            Text("san se shu ru fa")
              .font(.system(size: 13, weight: .medium, design: .monospaced))
            Spacer()
            Text("实时预览 · 透明度 \(Int(((1 - draft.style.glassOpacity) * 100).rounded()))%")
              .font(.system(size: 10.5))
              .foregroundColor(.secondary)
          }
          candidateCapsuleBar(
            candidates: ["三色", "输入法", "丝滑", "精准", "吐司", "蓝猫", "橘猫", "干脆", "真香"],
            targetIndex: nil,
            showsGroups: true,
            selectedGroup: nil
          )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(candidateGlassBackground)
        .padding(16)
      }
      .frame(height: 132)
      .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

      // 快捷配色预设 + 自定义三色
      GroupBox("三色配色") {
        VStack(spacing: 10) {
          LabeledContent {
            HStack(spacing: 6) {
              Button("经典三色") {
                draft.groupColors.red = GroupColorsValues.defaults.red
                draft.groupColors.yellow = GroupColorsValues.defaults.yellow
                draft.groupColors.green = GroupColorsValues.defaults.green
              }
              Button("柔和马卡龙") {
                draft.groupColors.red = 0xA88585F5
                draft.groupColors.yellow = 0xA855CCF5
                draft.groupColors.green = 0xA895D66B
              }
              Button("高对比霓虹") {
                draft.groupColors.red = 0xCC3B2BFF
                draft.groupColors.yellow = 0xCC00C4FF
                draft.groupColors.green = 0xCC55D418
              }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
          } label: {
            SettingRowLabel("三色配色预设", subtitle: "点击一键套用，或在下方精细微调每组颜色与不透明度")
          }
          Divider()
          RimeColorPickerRow(title: "第一组（红）", value: $draft.groupColors.red)
          Divider()
          RimeColorPickerRow(title: "第二组（黄）", value: $draft.groupColors.yellow)
          Divider()
          RimeColorPickerRow(title: "第三组（绿）", value: $draft.groupColors.green)
        }
        .padding(4)
      }

      GroupBox("液态玻璃透明度") {
        LabeledContent {
          HStack(spacing: 8) {
            Text("通透").font(.caption).foregroundStyle(.secondary)
            Slider(value: $draft.style.glassOpacity, in: 0...1)
              .frame(width: 180)
            Text("不透明").font(.caption).foregroundStyle(.secondary)
          }
        } label: {
          SettingRowLabel(
            "候选框液态玻璃透明度",
            subtitle: "左 = 极致清透液态玻璃，右 = 更实底色增强文字对比度（上方候选框实时同步）"
          )
        }
        .padding(4)
      }
    }
  }

  // MARK: - Step 3: Desktop Pet Style, Modular Coat/Eyes & Position Live Preview

  private var stepPetContent: some View {
    VStack(alignment: .leading, spacing: 14) {
      GroupBox {
        Toggle(isOn: Binding(
          get: { draft.petConfig.enabled },
          set: { val in
            draft.petConfig.enabled = val
            pushLivePetPreview(toggleLifecycle: true)
          }
        )) {
          SettingRowLabel(
            "启用吐司猫桌面小宠物",
            subtitle: "常驻鼠标右下方，靠近屏幕右/下边缘自动规避；以下所有调整均可在桌面上实时看到效果"
          )
        }
        .toggleStyle(.switch)
        .padding(4)
      }

      if let skin = activeModularSkin {
        GroupBox {
          VStack(alignment: .leading, spacing: 12) {
            HStack {
              Text("中 / 英文猫猫外观（点击切换编辑，桌面小宠物即时联动预览）")
                .font(.callout.weight(.semibold))
              Spacer()
              Button("试看中/英切换动画") {
                pushLivePetPreview()
                PetIPC.postCommand("playClip", clipId: "previewLangSwitch")
              }
              .buttonStyle(.bordered)
              .controlSize(.small)
              .disabled(!draft.petConfig.enabled)
            }

            HStack(spacing: 12) {
              onboardingCatPreviewCard(
                label: "中文状态",
                badge: "中",
                skin: skin,
                appearance: draft.petConfig.zhAppearance,
                selected: !editingEnglishPet
              ) {
                editingEnglishPet = false
                PetIPC.postCommand("playClip", clipId: "setLangZH")
              }
              onboardingCatPreviewCard(
                label: "英文状态",
                badge: "EN",
                skin: skin,
                appearance: draft.petConfig.enAppearance,
                selected: editingEnglishPet
              ) {
                editingEnglishPet = true
                PetIPC.postCommand("playClip", clipId: "setLangEN")
              }
            }

            // 毛色快选（9 套）
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
              ForEach(PetModularCatalog.coats) { coat in
                let curApp = editingEnglishPet ? draft.petConfig.enAppearance : draft.petConfig.zhAppearance
                let picked = (curApp.coatId == coat.id)
                Button {
                  if editingEnglishPet {
                    draft.petConfig.enAppearance.coatId = coat.id
                  } else {
                    draft.petConfig.zhAppearance.coatId = coat.id
                  }
                  pushLivePetPreview()
                  PetIPC.postCommand("playClip", clipId: editingEnglishPet ? "setLangEN" : "setLangZH")
                } label: {
                  HStack(spacing: 6) {
                    Circle()
                      .fill(Color(red: Double(coat.furPrimary.r) / 255, green: Double(coat.furPrimary.g) / 255, blue: Double(coat.furPrimary.b) / 255))
                      .frame(width: 11, height: 11)
                      .overlay(Circle().stroke(Color.primary.opacity(0.25), lineWidth: 0.6))
                    Text(coat.name)
                      .font(.caption.weight(picked ? .semibold : .regular))
                      .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                    if picked {
                      Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                    }
                  }
                  .padding(.horizontal, 8)
                  .padding(.vertical, 6)
                  .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(picked ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor)))
                  .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(picked ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: picked ? 1.4 : 0.75))
                }
                .buttonStyle(.plain)
              }
            }

            // 瞳孔色快选（6 套）
            HStack(spacing: 7) {
              Text("瞳孔：")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
              ForEach(PetModularCatalog.eyes) { eye in
                let curApp = editingEnglishPet ? draft.petConfig.enAppearance : draft.petConfig.zhAppearance
                let picked = (curApp.eyeId == eye.id)
                Button {
                  if editingEnglishPet {
                    draft.petConfig.enAppearance.eyeId = eye.id
                  } else {
                    draft.petConfig.zhAppearance.eyeId = eye.id
                  }
                  pushLivePetPreview()
                  PetIPC.postCommand("playClip", clipId: editingEnglishPet ? "setLangEN" : "setLangZH")
                } label: {
                  HStack(spacing: 4) {
                    Circle()
                      .fill(Color(red: Double(eye.leftIris.r) / 255, green: Double(eye.leftIris.g) / 255, blue: Double(eye.leftIris.b) / 255))
                      .frame(width: 8, height: 8)
                    if eye.leftIris != eye.rightIris {
                      Circle()
                        .fill(Color(red: Double(eye.rightIris.r) / 255, green: Double(eye.rightIris.g) / 255, blue: Double(eye.rightIris.b) / 255))
                        .frame(width: 8, height: 8)
                    }
                    Text(eye.name)
                      .font(.caption.weight(picked ? .semibold : .regular))
                  }
                  .padding(.horizontal, 7)
                  .padding(.vertical, 4)
                  .background(Capsule().fill(picked ? Color.accentColor.opacity(0.16) : Color(nsColor: .controlBackgroundColor)))
                  .overlay(Capsule().strokeBorder(picked ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: picked ? 1.2 : 0.75))
                }
                .buttonStyle(.plain)
              }
            }
          }
          .padding(4)
        }
      }

      GroupBox("大小与位置") {
        VStack(spacing: 10) {
          LabeledContent {
            HStack(spacing: 8) {
              Slider(
                value: Binding(
                  get: { draft.petConfig.scale },
                  set: { val in
                    draft.petConfig.scale = PetConfig.clampScale((val * 10).rounded() / 10)
                    pushLivePetPreview()
                  }
                ),
                in: PetConfig.minScale...PetConfig.maxScale,
                step: 0.1
              )
              .frame(width: 170)
              Text(String(format: "%.1f×", draft.petConfig.scale))
                .font(.callout.monospacedDigit())
                .frame(width: 38, alignment: .trailing)
            }
          } label: {
            SettingRowLabel(
              "桌宠尺寸缩放",
              subtitle: String(format: "当前 %.1f×（拖动滑块可直接观察光标旁桌宠大小变化）", draft.petConfig.scale)
            )
          }

          Divider()

          LabeledContent {
            HStack(spacing: 8) {
              Slider(
                value: Binding(
                  get: { draft.petConfig.cursorOffset },
                  set: { val in
                    draft.petConfig.cursorOffset = PetConfig.clampCursorOffset((val / 2).rounded() * 2)
                    pushLivePetPreview()
                  }
                ),
                in: PetConfig.minCursorOffset...PetConfig.maxCursorOffset,
                step: 2.0
              )
              .frame(width: 170)
              Text("\(Int(draft.petConfig.cursorOffset.rounded())) pt")
                .font(.callout.monospacedDigit())
                .frame(width: 38, alignment: .trailing)
            }
          } label: {
            SettingRowLabel(
              "桌宠与光标距离",
              subtitle: "当前间距 \(Int(draft.petConfig.cursorOffset.rounded())) pt（晃动鼠标实时查看跟手位置）"
            )
          }
        }
        .padding(4)
      }
    }
  }

  // MARK: - Step 4: Quick Essentials & Summary

  private var stepFinishContent: some View {
    VStack(alignment: .leading, spacing: 14) {
      GroupBox("常用输入习惯") {
        VStack(spacing: 10) {
          Toggle(isOn: $draft.groupColors.preserveLanguageAcrossApps) {
            SettingRowLabel(
              "切换应用时保持当前中/英文状态",
              subtitle: "默认开启：切到终端、编辑器或聚焦搜索时不再自动变成英文，所有应用保持当前中/英文状态"
            )
          }
          .toggleStyle(.switch)

          Divider()

          Toggle(isOn: Binding(
            get: { draft.fuzzyPinyin.enabled },
            set: { val in
              draft.fuzzyPinyin.enabled = val
              if val && !draft.fuzzyPinyin.hasAnyGroupEnabled {
                draft.fuzzyPinyin.zhZ = true
                draft.fuzzyPinyin.anAng = true
                draft.fuzzyPinyin.enEng = true
              }
            }
          )) {
            SettingRowLabel(
              "模糊拼音（精确优先 + 智能降权）",
              subtitle: "默认开启 z/zh、c/ch、s/sh、an/ang、en/eng、in/ing，后续可在「输入」页细分勾选"
            )
          }
          .toggleStyle(.switch)

          Divider()

          Toggle(isOn: $draft.groupColors.blockCapsLockABCSwitch) {
            SettingRowLabel(
              "屏蔽短按 Caps Lock（中/英键）误切系统英文",
              subtitle: "习惯用 Shift 一键切中英时推荐开启，避免盲按大写键切到系统 ABC；长按 Caps Lock 锁定大写依然保留"
            )
          }
          .toggleStyle(.switch)
        }
        .padding(4)
      }

      GroupBox("本次引导配置总览") {
        VStack(alignment: .leading, spacing: 8) {
          summaryLine("默认三色模式", value: draft.groupColors.mode.label)
          summaryLine("候选框玻璃透明度", value: "\(Int(((1 - draft.style.glassOpacity) * 100).rounded()))% 通透度")
          summaryLine(
            "吐司猫桌宠",
            value: draft.petConfig.enabled
              ? "已开启 · 中文「\(PetModularCatalog.coat(for: draft.petConfig.zhAppearance.coatId).name)」 / 英文「\(PetModularCatalog.coat(for: draft.petConfig.enAppearance.coatId).name)」 · \(String(format: "%.1f×", draft.petConfig.scale)) · 间距 \(Int(draft.petConfig.cursorOffset.rounded())) pt"
              : "已关闭"
          )
          summaryLine("切换应用保持中/英文", value: draft.groupColors.preserveLanguageAcrossApps ? "已开启" : "已关闭")
          summaryLine("模糊拼音", value: draft.fuzzyPinyin.enabled ? "已开启" : "已关闭")
          summaryLine("屏蔽短按 Caps Lock 切 ABC", value: draft.groupColors.blockCapsLockABCSwitch ? "已开启" : "已关闭")
        }
        .padding(4)
      }

      Text("提示：随时可以在设置窗口左侧栏或「关于」页重新打开此引导，无需担心改错。")
        .font(.caption)
        .foregroundStyle(.secondary)
    }
  }

  // MARK: - Preview Helpers

  private var liveWallpaperBackdrop: some View {
    LinearGradient(
      colors: theme.isDark
        ? [Color(red: 0.14, green: 0.22, blue: 0.36), Color(red: 0.26, green: 0.16, blue: 0.34), Color(red: 0.12, green: 0.28, blue: 0.26)]
        : [Color(red: 0.66, green: 0.80, blue: 0.96), Color(red: 0.92, green: 0.78, blue: 0.88), Color(red: 0.74, green: 0.90, blue: 0.82)],
      startPoint: .topLeading,
      endPoint: .bottomTrailing
    )
  }

  private var candidateGlassBackground: some View {
    let op = max(0, min(1, draft.style.glassOpacity))
    let fillColor = theme.isDark
      ? Color(white: 0.15).opacity(0.28 + op * 0.68)
      : Color.white.opacity(0.32 + op * 0.66)
    return RoundedRectangle(cornerRadius: 12, style: .continuous)
      .fill(.ultraThinMaterial)
      .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(fillColor))
      .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(theme.isDark ? 0.18 : 0.45), lineWidth: 1))
      .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
  }

  private func candidateCapsuleBar(
    candidates: [String],
    targetIndex: Int?,
    showsGroups: Bool,
    selectedGroup: Int?
  ) -> some View {
    let groupSize = (candidates.count + 2) / 3
    let groupColors: [Color] = [
      swiftUIColor(fromABGR: draft.groupColors.red),
      swiftUIColor(fromABGR: draft.groupColors.yellow),
      swiftUIColor(fromABGR: draft.groupColors.green),
    ]
    return HStack(spacing: 6) {
      ForEach(Array(candidates.enumerated()), id: \.offset) { idx, word in
        let g = idx / groupSize
        let posInGroup = idx % groupSize
        let isTarget = (targetIndex == idx)

        let bgColor: Color = {
          if !showsGroups {
            return idx == 0 ? Color.accentColor.opacity(0.85) : Color.clear
          }
          if let selG = selectedGroup {
            if g == selG {
              return groupColors[min(2, posInGroup)]
            }
            return Color.primary.opacity(0.04)
          }
          return groupColors[min(2, g)]
        }()

        let textOpacity: Double = {
          if showsGroups, let selG = selectedGroup, g != selG { return 0.30 }
          return 1.0
        }()

        let shownLabel: String = {
          if showsGroups, let selG = selectedGroup, g == selG {
            return "\(posInGroup + 1)."
          }
          return "\(idx + 1)."
        }()

        HStack(spacing: 2) {
          Text(shownLabel)
            .font(.system(size: 11, weight: .semibold))
            .opacity(0.78)
          Text(word)
            .font(.system(size: 13, weight: isTarget ? .bold : .medium))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(bgColor))
        .overlay(
          RoundedRectangle(cornerRadius: 7, style: .continuous)
            .stroke(isTarget ? Color.white.opacity(0.9) : Color.clear, lineWidth: isTarget ? 1.5 : 0)
        )
        .foregroundColor(bgColor == .clear ? .primary : .white)
        .opacity(textOpacity)
        .animation(.easeInOut(duration: 0.18), value: showsGroups)
        .animation(.easeInOut(duration: 0.18), value: selectedGroup)
      }
    }
  }

  private func practiceKeyButton(_ title: String, highlight: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title)
        .font(.system(size: 11.5, weight: highlight ? .bold : .medium))
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(
          RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(highlight ? theme.accent : Color.primary.opacity(0.08))
        )
        .foregroundColor(highlight ? .white : .primary)
    }
    .buttonStyle(.plain)
  }

  private func onboardingCatPreviewCard(
    label: String,
    badge: String,
    skin: PetSkinDescriptor,
    appearance: CatAppearance,
    selected: Bool,
    onTap: @escaping () -> Void
  ) -> some View {
    let coat = PetModularCatalog.coat(for: appearance.coatId)
    let eye = PetModularCatalog.eye(for: appearance.eyeId)
    return Button(action: onTap) {
      HStack(spacing: 10) {
        ZStack {
          RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Color.primary.opacity(0.05))
          if let cg = PetModularRecolorer.renderPreview(skin: skin, appearance: appearance) {
            Image(decorative: cg, scale: 1.0)
              .interpolation(.none)
              .resizable()
              .aspectRatio(contentMode: .fit)
              .padding(4)
          }
        }
        .frame(width: 72, height: 54)

        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 5) {
            Text(badge)
              .font(.system(size: 9.5, weight: .bold))
              .padding(.horizontal, 5)
              .padding(.vertical, 1)
              .background(Capsule().fill(selected ? theme.accent : Color.primary.opacity(0.12)))
              .foregroundColor(selected ? .white : .primary)
            Text(label)
              .font(.system(size: 12, weight: .semibold))
              .foregroundColor(.primary)
          }
          Text("\(coat.name) · \(eye.name)")
            .font(.system(size: 11))
            .foregroundColor(.secondary)
        }
        Spacer(minLength: 0)
      }
      .padding(8)
      .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(selected ? theme.accent.opacity(0.09) : theme.card))
      .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(selected ? theme.accent : Color.primary.opacity(0.10), lineWidth: selected ? 1.6 : 1))
    }
    .buttonStyle(.plain)
  }

  private func summaryLine(_ key: String, value: String) -> some View {
    HStack {
      Text(key)
        .font(.system(size: 12))
        .foregroundColor(.secondary)
      Spacer()
      Text(value)
        .font(.system(size: 12, weight: .medium))
        .multilineTextAlignment(.trailing)
    }
  }

  private func swiftUIColor(fromABGR abgr: UInt32) -> Color {
    let a = Double((abgr >> 24) & 0xFF) / 255.0
    let b = Double((abgr >> 16) & 0xFF) / 255.0
    let g = Double((abgr >> 8) & 0xFF) / 255.0
    let r = Double(abgr & 0xFF) / 255.0
    return Color(red: r, green: g, blue: b, opacity: a)
  }

  // MARK: - Interactive 3-Mode Simulator Logic

  private func resetSimulator(for mode: TriColorMode) {
    simCelebrated = false
    simFeedback = ""
    switch mode {
    case .trigger:
      simGroupOpen = false
      simSelectedGroup = nil
      simSliderGroup = 0
    case .dwell:
      simGroupOpen = true
      simSelectedGroup = nil
      simSliderGroup = 0
    case .slider:
      simGroupOpen = true
      simSelectedGroup = 0
      simSliderGroup = 0
    }
  }

  private func handlePracticeKey(_ keyCode: UInt16) {
    guard step == .modes else { return }
    if simCelebrated {
      resetSimulator(for: activePracticeMode)
      return
    }
    let lesson = currentLesson
    let item: Int? = (18...20).contains(keyCode) ? Int(keyCode - 18) : nil

    switch activePracticeMode {
    case .trigger:
      if keyCode == 50 {
        if !simGroupOpen {
          simGroupOpen = true
          simSelectedGroup = nil
          simFeedback = "三色已展开！按 3 聚焦绿组"
        } else if simSelectedGroup != nil {
          simSelectedGroup = nil
          simFeedback = "已退回一级三色菜单"
        } else {
          simGroupOpen = false
          simFeedback = "已关闭三色，按 ～ 可再次展开"
        }
      } else if simGroupOpen, let item {
        if let selG = simSelectedGroup {
          evaluatePracticePick(selectedIndex: selG * 3 + item, toastColor: item)
        } else {
          simSelectedGroup = item
          simFeedback = item == (lesson.targetIndex / 3)
            ? "聚焦成功！按 \(lesson.targetIndex % 3 + 1) 选中「\(lesson.candidates[lesson.targetIndex])」"
            : "点到了第 \(item + 1) 组，按 ～ 可退回重选绿组（第 3 组）"
        }
      }

    case .dwell:
      if let item {
        if let selG = simSelectedGroup {
          evaluatePracticePick(selectedIndex: selG * 3 + item, toastColor: item)
        } else {
          if item == 0 {
            evaluatePracticePick(selectedIndex: 0, toastColor: 0)
          } else {
            simSelectedGroup = item
            simFeedback = item == (lesson.targetIndex / 3)
              ? "黄组聚焦成功！按 \(lesson.targetIndex % 3 + 1) 选中「\(lesson.candidates[lesson.targetIndex])」"
              : "这是第 \(item + 1) 组，「\(lesson.candidates[lesson.targetIndex])」在第 2 组（黄组）哦"
          }
        }
      } else if keyCode == 50 {
        evaluatePracticePick(selectedIndex: 1, toastColor: 0)
      } else if keyCode == 48 {
        evaluatePracticePick(selectedIndex: 2, toastColor: 0)
      }

    case .slider:
      if keyCode == 50 {
        simSliderGroup = (simSliderGroup + 1) % 3
        simSelectedGroup = simSliderGroup
        if draft.petConfig.enabled { PetIPC.postCommand("playClip", clipId: "slider_next") }
        simFeedback = simSliderGroup == (lesson.targetIndex / 3)
          ? "滑块到位！直接按 \(lesson.targetIndex % 3 + 1) 选中「\(lesson.candidates[lesson.targetIndex])」"
          : "已滑到第 \(simSliderGroup + 1) 组"
      } else if keyCode == 48 {
        simSliderGroup = (simSliderGroup + 2) % 3
        simSelectedGroup = simSliderGroup
        if draft.petConfig.enabled { PetIPC.postCommand("playClip", clipId: "slider_prev") }
        simFeedback = "已回退到第 \(simSliderGroup + 1) 组"
      } else if let item {
        evaluatePracticePick(selectedIndex: simSliderGroup * 3 + item, toastColor: item)
      }
    }
  }

  private func evaluatePracticePick(selectedIndex: Int, toastColor: Int) {
    let lesson = currentLesson
    if draft.petConfig.enabled {
      let popClip = toastColor == 1 ? "pop_yellow" : (toastColor == 2 ? "pop_green" : "pop_red")
      PetIPC.postCommand("playClip", clipId: popClip)
    }
    if selectedIndex == lesson.targetIndex {
      simCelebrated = true
      completedChallenges.insert(lesson.mode)
      simFeedback = "太顺手了！已体验 \(lesson.title)"
      // 自动平滑切到下一个未完成体验词（延迟 0.9s，让用户看清成功反馈）
      if let nextLesson = lessons.first(where: { !completedChallenges.contains($0.mode) }) {
        let currentModeAtWin = lesson.mode
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
          guard step == .modes, activePracticeMode == currentModeAtWin, simCelebrated else { return }
          activePracticeMode = nextLesson.mode
          resetSimulator(for: nextLesson.mode)
        }
      }
    } else {
      let pickedWord = lesson.candidates.indices.contains(selectedIndex) ? lesson.candidates[selectedIndex] : ""
      simFeedback = "选到了「\(pickedWord)」，目标是「\(lesson.candidates[lesson.targetIndex])」，再试一次！"
      resetSimulator(for: activePracticeMode)
      simFeedback = "刚才选到了「\(pickedWord)」，再试试选「\(lesson.candidates[lesson.targetIndex])」"
    }
  }

  private func installKeyMonitor() {
    removeKeyMonitor()
    keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      guard step == .modes else { return event }
      let mods = event.modifierFlags.intersection([.command, .control, .option])
      guard mods.isEmpty else { return event }
      let code = event.keyCode
      if code == 50 || code == 48 || (18...20).contains(code) {
        handlePracticeKey(code)
        return nil
      }
      return event
    }
  }

  private func removeKeyMonitor() {
    if let mon = keyMonitor {
      NSEvent.removeMonitor(mon)
      keyMonitor = nil
    }
  }

  // MARK: - Session Lifecycle (Snapshot / Live Preview / Strict Rollback / Commit)

  private func initializeSession() {
    let paths = state.repo.paths
    let snap = OnboardingStore.captureSnapshot(
      paths: paths,
      model: state.loaded,
      isFirstInstall: isFirstInstall
    )
    snapshot = snap
    draft = OnboardingDraft(
      style: snap.style,
      groupColors: snap.groupColors,
      fuzzyPinyin: snap.fuzzyPinyin,
      petConfig: snap.petConfig
    )
    skins = PetSkinCatalog.loadAll(
      builtInDir: paths.petBuiltInAssetsDir,
      customSkinsDir: paths.petCustomSkinsDir,
      customOrder: snap.petConfig.customSkinOrder
    )
    resetSimulator(for: .trigger)
  }

  private func pushLivePetPreview(toggleLifecycle: Bool = false) {
    let paths = state.repo.paths
    try? PetConfigStore.save(draft.petConfig, paths: paths, notify: true)
    if toggleLifecycle {
      if draft.petConfig.enabled {
        _ = PetConfigStore.launchPetIfNeeded(paths: paths)
      } else {
        PetConfigStore.terminatePetIfRunning()
      }
    } else if draft.petConfig.enabled && !PetConfigStore.isPetRunning() {
      _ = PetConfigStore.launchPetIfNeeded(paths: paths)
    }
  }

  private func exitWithoutSaving() {
    if let snap = snapshot {
      OnboardingStore.revertOnExit(snapshot: snap, paths: state.repo.paths, notifyPet: true)
    }
    state.discardChanges()
    onDismiss(false)
  }

  private func commitAndFinish() {
    guard let snap = snapshot else {
      onDismiss(false)
      return
    }
    isApplying = true
    applyError = nil
    do {
      _ = try OnboardingStore.commit(draft: draft, snapshot: snap, repo: state.repo, deploy: true, notifyPet: true)
      state.reload()
      isApplying = false
      onDismiss(true)
    } catch {
      isApplying = false
      applyError = "保存失败：\(error.localizedDescription)"
    }
  }
}
