//
//  桌宠设置页：总开关（默认开启）、皮肤候选网格（B 组像素默认 / A 组流畅 / 自定义 C 组、D 组…）、
//  缩放控制、联动与省电选项、一键打开本地动画目录、可复制制作提示词、以及自定义动画 ZIP 导入。
//
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import TriFectaSettingsCore

struct PetPage: View {
  @EnvironmentObject private var state: AppState
  @Environment(\.appTheme) private var theme

  @State private var config: PetConfig = .defaults
  @State private var skins: [PetSkinDescriptor] = []
  @State private var statusBanner: String?
  @State private var statusIsError = false
  @State private var copiedPrompt = false
  @State private var showingPromptSheet = false
  @State private var skinPendingDelete: PetSkinDescriptor?
  @State private var editingEnglishAppearance = false

  private var activeSkin: PetSkinDescriptor? {
    skins.first(where: { $0.id == config.skinId }) ?? skins.first
  }

  private var editingAppearance: CatAppearance {
    editingEnglishAppearance ? config.enAppearance : config.zhAppearance
  }

  private let gridColumns = [
    GridItem(.flexible(), spacing: 12),
    GridItem(.flexible(), spacing: 12),
  ]

  var body: some View {
    PageScroll(
      title: "桌宠",
      subtitle: "鼠标跟随小宠物（吐司猫）· 实时生效，无需重新部署输入法",
      footer: "默认出现在光标右下方，靠近屏幕右/下边缘自动规避；自定义皮肤存于 ~/Library/Rime/pet_skins/。"
    ) {
      if let banner = statusBanner {
        bannerView(banner, isError: statusIsError)
      }

      // 1. 总开关与运行状态
      SettingCard {
        SettingRow(
          "启用桌面小宠物",
          subtitle: "在屏幕鼠标右下方常驻吐司猫，支持多屏与全屏应用，点击穿透不抢焦点",
          icon: "pawprint.fill",
          divider: false
        ) {
          Toggle("", isOn: Binding(
            get: { config.enabled },
            set: { newVal in
              config.enabled = newVal
              applyConfigChange(toggleLifecycle: true)
            }
          ))
          .toggleStyle(.switch)
          .labelsHidden()
        }
      }

      // 2. 皮肤候选区（v1.2.0 起默认 B 组像素风 + 自定义 C 组、D 组……；旧 A 组已隐藏留作后续彩蛋）
      SettingCard {
        VStack(alignment: .leading, spacing: 12) {
          HStack {
            VStack(alignment: .leading, spacing: 2) {
              Text("动画模板（共 \(skins.count) 组）")
                .font(.system(size: 13, weight: .semibold))
              Text("内置 B 组模块化像素吐司猫，可导入自定义 ZIP 动画包（依次显示为 C 组、D 组……）")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            }
            Spacer()
            Button {
              reloadSkinsAndConfig()
              showBanner("已刷新本地皮肤列表（共 \(skins.count) 组）")
            } label: {
              Label("刷新", systemImage: "arrow.clockwise")
                .font(.system(size: 11))
            }
          }

          if skins.isEmpty {
            Text("未检测到桌宠动画素材，请重新安装 TriFecta 或导入自定义动画 ZIP。")
              .font(.system(size: 12))
              .foregroundColor(.secondary)
              .padding(.vertical, 12)
          } else {
            LazyVGrid(columns: gridColumns, spacing: 12) {
              ForEach(skins) { skin in
                skinCard(skin)
              }
            }
          }
        }
        .padding(14)
      }

      // 2b. 模块化猫猫换肤工坊（仅 B 组像素风启用：毛色皮肤 × 瞳孔颜色自由混搭，中/英文状态独立配色）
      if let modularSkin = activeSkin, modularSkin.supportsModularRecolor {
        modularAppearanceCard(for: modularSkin)
      }

      // 3. 尺寸缩放与光标距离
      SettingCard {
        SettingRow(
          "尺寸缩放",
          subtitle: String(
            format: "当前 %.1f×（窗口约 %.0f × %.0f pt）",
            config.scale,
            PetGeometry.baseWindowSize.width * config.scale,
            PetGeometry.baseWindowSize.height * config.scale
          ),
          icon: "arrow.up.left.and.arrow.down.right"
        ) {
          HStack(spacing: 10) {
            Slider(
              value: Binding(
                get: { config.scale },
                set: { newVal in
                  let snapped = (newVal * 10).rounded() / 10
                  config.scale = PetConfig.clampScale(snapped)
                  applyConfigChange()
                }
              ),
              in: PetConfig.minScale...PetConfig.maxScale,
              step: 0.1
            )
            .frame(width: 150)

            Text(String(format: "%.1f×", config.scale))
              .font(.system(size: 12, design: .monospaced))
              .frame(width: 42, alignment: .trailing)

            Button("恢复默认") {
              config.scale = 1.0
              applyConfigChange()
            }
            .disabled(abs(config.scale - 1.0) < 0.01)
          }
        }

        SettingRow(
          "与光标距离",
          subtitle: "桌宠相对鼠标右下方的间距（当前 \(Int(config.cursorOffset.rounded())) pt，靠近右/下边缘仍自动规避）",
          icon: "arrow.left.and.right",
          divider: false
        ) {
          HStack(spacing: 10) {
            Slider(
              value: Binding(
                get: { config.cursorOffset },
                set: { newVal in
                  let snapped = (newVal / 2.0).rounded() * 2.0
                  config.cursorOffset = PetConfig.clampCursorOffset(snapped)
                  applyConfigChange()
                }
              ),
              in: PetConfig.minCursorOffset...PetConfig.maxCursorOffset,
              step: 2.0
            )
            .frame(width: 150)

            Text("\(Int(config.cursorOffset.rounded())) pt")
              .font(.system(size: 12, design: .monospaced))
              .frame(width: 42, alignment: .trailing)

            Button("恢复默认") {
              config.cursorOffset = PetConfig.defaultCursorOffset
              applyConfigChange()
            }
            .disabled(abs(config.cursorOffset - PetConfig.defaultCursorOffset) < 0.5)
          }
        }
      }

      // 4. 自定义动画与 DIY 导入工作台
      SettingCard {
        SettingRow(
          "导入动画 ZIP",
          subtitle: "支持标准 manifest.json、单文件 APNG/HEICS/WebP 或序列帧目录；新增皮肤自动按 C 组、D 组……排序",
          icon: "square.and.arrow.down"
        ) {
          Button("选择 ZIP 导入…") { importSkinZip() }
        }

        SettingRow(
          "本地动画目录",
          subtitle: "查看或直接放入自定义皮肤文件夹（~/Library/Rime/pet_skins/）",
          icon: "folder"
        ) {
          Button("在 Finder 中打开") { openLocalSkinsFolder() }
        }

        SettingRow(
          "自制动画提示词",
          subtitle: "含完整 ZIP 打包格式、目录结构、290×215 画布锚点与全部切片 ID 规范，可直接发给 AI 生成",
          icon: "doc.on.doc",
          divider: false
        ) {
          HStack(spacing: 8) {
            Button("查看规范") { showingPromptSheet = true }
            Button(copiedPrompt ? "已复制 ✓" : "复制提示词") { copyPromptToClipboard() }
          }
        }
      }

      // 5. 联动、待机与省电
      SettingCard {
        SettingRow(
          "输入法三色与滑块联动",
          subtitle: "选红/黄/绿候选时弹出对应吐司，滑块模式按前进/回退键同步跳跃与预热",
          icon: "sparkles"
        ) {
          Toggle("", isOn: Binding(
            get: { config.imeLinkEnabled },
            set: { newVal in
              config.imeLinkEnabled = newVal
              applyConfigChange()
            }
          ))
          .toggleStyle(.switch)
          .labelsHidden()
        }

        SettingRow(
          "闲置随机待机彩蛋",
          subtitle: "鼠标键盘闲置后按需流式加载 16 组剧情与联动动作（播完自动释放内存）",
          icon: "theatermasks"
        ) {
          HStack(spacing: 10) {
            Picker("", selection: Binding(
              get: { Int(config.idleThresholdSec) },
              set: { sec in
                config.idleThresholdSec = Double(sec)
                applyConfigChange()
              }
            )) {
              Text("5 秒").tag(5)
              Text("15 秒").tag(15)
              Text("30 秒").tag(30)
            }
            .labelsHidden()
            .frame(width: 82)
            .disabled(!config.idleEnabled || config.staticMode)

            Toggle("", isOn: Binding(
              get: { config.idleEnabled },
              set: { newVal in
                config.idleEnabled = newVal
                applyConfigChange()
              }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .disabled(config.staticMode)
          }
        }

        SettingRow(
          "省电静态模式",
          subtitle: "仅在点击/拖拽/选字事件时切换静态单帧，关闭循环帧定时器（空闲 CPU ≈ 0%）",
          icon: "leaf"
        ) {
          Toggle("", isOn: Binding(
            get: { config.staticMode },
            set: { newVal in
              config.staticMode = newVal
              applyConfigChange()
            }
          ))
          .toggleStyle(.switch)
          .labelsHidden()
        }

        SettingRow(
          "动作试玩预览",
          subtitle: "立即让桌宠演示一次动作，切换皮肤或中/英配色后可快速检查效果",
          icon: "play.circle",
          divider: false
        ) {
          HStack(spacing: 6) {
            Button("中/英切换") { triggerPreview("previewLangSwitch") }
            Button("红吐司") { triggerPreview("pop_red") }
            Button("黄吐司") { triggerPreview("pop_yellow") }
            Button("绿吐司") { triggerPreview("pop_green") }
            Button("滑块") { triggerPreview("slider_next") }
            Button("随机彩蛋") { triggerPreview("randomIdle") }
          }
          .disabled(!config.enabled)
        }
      }

      // 6. 全局点击互动权限说明
      SettingCard {
        SettingRow(
          "全局鼠标点击互动权限",
          subtitle: "跟随光标、待机动画与输入法联动无需权限；如需在其他应用内响应左键拍打/长按炸毛/右键/拖拽，请在「辅助功能」中允许 TriFectaPet",
          icon: "hand.raised",
          divider: false
        ) {
          HStack(spacing: 8) {
            Button("定位 TriFectaPet") { revealPetAppInFinder() }
            Button("打开辅助功能设置") { openAccessibilityPreferences() }
          }
        }
      }
    }
    .onAppear {
      reloadSkinsAndConfig()
    }
    .onChange(of: state.showingOnboarding) { isShowing in
      if !isShowing {
        reloadSkinsAndConfig()
      }
    }
    .sheet(isPresented: $showingPromptSheet) {
      PromptPreviewSheet(
        prompt: PetSkinPrompt.template,
        onCopy: { copyPromptToClipboard() },
        onClose: { showingPromptSheet = false }
      )
    }
    .alert(
      "删除自定义皮肤？",
      isPresented: Binding(
        get: { skinPendingDelete != nil },
        set: { if !$0 { skinPendingDelete = nil } }
      ),
      presenting: skinPendingDelete
    ) { skin in
      Button("取消", role: .cancel) { skinPendingDelete = nil }
      Button("删除", role: .destructive) { deleteSkin(skin) }
    } message: { skin in
      Text("将永久删除「\(skin.groupLabel) · \(skin.displayName)」（位于 ~/Library/Rime/pet_skins/\(skin.id)）。")
    }
  }

  // MARK: - Subviews

  private func modularAppearanceCard(for skin: PetSkinDescriptor) -> some View {
    let sameAppearance = (config.zhAppearance == config.enAppearance)
    return SettingCard {
      VStack(alignment: .leading, spacing: 14) {
        HStack(alignment: .top) {
          VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
              Image(systemName: "swatchpalette.fill")
                .foregroundColor(theme.accent)
              Text("模块化猫猫换肤（中 / 英文独立配色）")
                .font(.system(size: 13, weight: .semibold))
            }
            Text("基于单一像素动画骨架实时着色（零额外功耗）：可为中文与英文分别搭配毛色与瞳孔；按 Shift 切换时将触发\(sameAppearance ? "星芒快切提示" : "轴向旋转白黄绿闪电变身")")
              .font(.system(size: 11))
              .foregroundColor(.secondary)
          }
          Spacer()
          HStack(spacing: 6) {
            Button("预览切换") {
              triggerPreview("previewLangSwitch")
            }
            .disabled(!config.enabled)
            Button("恢复默认") {
              config.zhAppearance = .defaultChinese
              config.enAppearance = .defaultEnglish
              applyConfigChange()
              showBanner("已恢复默认配色：中文经典橘猫 / 英文英短蓝猫")
            }
            .disabled(config.zhAppearance == .defaultChinese && config.enAppearance == .defaultEnglish)
          }
        }

        // 中文 / 英文双预览卡片（点选即切换当前编辑目标，并让桌面小宠物同步切到对应语言色预览）
        HStack(spacing: 12) {
          languageAppearancePreviewCard(
            title: "中文状态",
            badge: "中",
            skin: skin,
            appearance: config.zhAppearance,
            selected: !editingEnglishAppearance
          ) {
            editingEnglishAppearance = false
            triggerPreview("setLangZH")
          }

          Image(systemName: sameAppearance ? "sparkles" : "bolt.fill")
            .font(.system(size: 15, weight: .bold))
            .foregroundColor(sameAppearance ? .cyan : .yellow)
            .help(sameAppearance ? "当前中英文同色：切换时触发星芒快切动画" : "当前中英文异色：切换时触发白黄绿闪电变身")

          languageAppearancePreviewCard(
            title: "英文状态",
            badge: "EN",
            skin: skin,
            appearance: config.enAppearance,
            selected: editingEnglishAppearance
          ) {
            editingEnglishAppearance = true
            triggerPreview("setLangEN")
          }
        }

        Divider()

        // 毛色皮肤网格（9 套）
        VStack(alignment: .leading, spacing: 8) {
          Text("为「\(editingEnglishAppearance ? "英文" : "中文")状态」选择猫猫毛色（共 \(PetModularCatalog.coats.count) 套）")
            .font(.system(size: 12, weight: .semibold))
          LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            ForEach(PetModularCatalog.coats) { coat in
              let isPicked = editingAppearance.coatId == coat.id
              Button {
                updateEditingAppearance { $0.coatId = coat.id }
              } label: {
                HStack(spacing: 7) {
                  HStack(spacing: 2) {
                    ForEach(Array(coat.swatchColors.enumerated()), id: \.offset) { _, rgb in
                      Circle()
                        .fill(Color(red: Double(rgb.r) / 255, green: Double(rgb.g) / 255, blue: Double(rgb.b) / 255))
                        .frame(width: 9, height: 9)
                        .overlay(Circle().stroke(Color.primary.opacity(0.22), lineWidth: 0.5))
                    }
                  }
                  VStack(alignment: .leading, spacing: 1) {
                    Text(coat.name)
                      .font(.system(size: 11.5, weight: isPicked ? .semibold : .medium))
                      .foregroundColor(.primary)
                      .lineLimit(1)
                    Text(coat.subtitle)
                      .font(.system(size: 9.5))
                      .foregroundColor(.secondary)
                      .lineLimit(1)
                  }
                  Spacer(minLength: 0)
                  if isPicked {
                    Image(systemName: "checkmark.circle.fill")
                      .font(.system(size: 12))
                      .foregroundColor(theme.accent)
                  }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
                .background(
                  RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isPicked ? theme.accent.opacity(0.12) : Color.primary.opacity(0.035))
                )
                .overlay(
                  RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isPicked ? theme.accent : Color.primary.opacity(0.08), lineWidth: isPicked ? 1.5 : 1)
                )
              }
              .buttonStyle(.plain)
            }
          }
        }

        // 瞳孔颜色网格（6 套，含异瞳）
        VStack(alignment: .leading, spacing: 8) {
          Text("为「\(editingEnglishAppearance ? "英文" : "中文")状态」选择瞳孔颜色（共 \(PetModularCatalog.eyes.count) 套）")
            .font(.system(size: 12, weight: .semibold))
          LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            ForEach(PetModularCatalog.eyes) { eye in
              let isPicked = editingAppearance.eyeId == eye.id
              Button {
                updateEditingAppearance { $0.eyeId = eye.id }
              } label: {
                HStack(spacing: 6) {
                  HStack(spacing: 2) {
                    Circle()
                      .fill(Color(red: Double(eye.leftIris.r) / 255, green: Double(eye.leftIris.g) / 255, blue: Double(eye.leftIris.b) / 255))
                      .frame(width: 10, height: 10)
                      .overlay(Circle().stroke(Color.primary.opacity(0.25), lineWidth: 0.6))
                    Circle()
                      .fill(Color(red: Double(eye.rightIris.r) / 255, green: Double(eye.rightIris.g) / 255, blue: Double(eye.rightIris.b) / 255))
                      .frame(width: 10, height: 10)
                      .overlay(Circle().stroke(Color.primary.opacity(0.25), lineWidth: 0.6))
                  }
                  Text(eye.name)
                    .font(.system(size: 11.5, weight: isPicked ? .semibold : .regular))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                  Spacer(minLength: 0)
                  if isPicked {
                    Image(systemName: "checkmark.circle.fill")
                      .font(.system(size: 12))
                      .foregroundColor(theme.accent)
                  }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                  RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isPicked ? theme.accent.opacity(0.12) : Color.primary.opacity(0.035))
                )
                .overlay(
                  RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isPicked ? theme.accent : Color.primary.opacity(0.08), lineWidth: isPicked ? 1.5 : 1)
                )
              }
              .buttonStyle(.plain)
            }
          }
        }
      }
      .padding(14)
    }
  }

  private func languageAppearancePreviewCard(
    title: String,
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
        .frame(width: 78, height: 58)

        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: 5) {
            Text(badge)
              .font(.system(size: 9.5, weight: .bold))
              .padding(.horizontal, 5)
              .padding(.vertical, 1.5)
              .background(Capsule().fill(selected ? theme.accent : Color.primary.opacity(0.12)))
              .foregroundColor(selected ? .white : .primary)
            Text(title)
              .font(.system(size: 12, weight: .semibold))
              .foregroundColor(.primary)
          }
          Text("\(coat.name) · \(eye.name)")
            .font(.system(size: 11))
            .foregroundColor(.secondary)
            .lineLimit(1)
          Text(selected ? "正在编辑此状态" : "点击切换编辑")
            .font(.system(size: 10))
            .foregroundColor(selected ? theme.accent : .secondary)
        }
        Spacer(minLength: 0)
      }
      .padding(9)
      .background(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .fill(selected ? theme.accent.opacity(0.08) : theme.card)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .stroke(selected ? theme.accent : Color.primary.opacity(0.10), lineWidth: selected ? 1.8 : 1)
      )
    }
    .buttonStyle(.plain)
  }

  private func updateEditingAppearance(_ mutate: (inout CatAppearance) -> Void) {
    if editingEnglishAppearance {
      mutate(&config.enAppearance)
    } else {
      mutate(&config.zhAppearance)
    }
    applyConfigChange()
    triggerPreview(editingEnglishAppearance ? "setLangEN" : "setLangZH")
  }

  private func skinCard(_ skin: PetSkinDescriptor) -> some View {
    let selected = config.skinId == skin.id
    return VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 6) {
        Text(skin.id == PetConfig.defaultSkinId ? "\(skin.groupLabel) · 默认" : skin.groupLabel)
          .font(.system(size: 10, weight: .bold))
          .padding(.horizontal, 7)
          .padding(.vertical, 2)
          .background(
            Capsule().fill(selected ? theme.accent : Color.primary.opacity(0.08))
          )
          .foregroundColor(selected ? .white : .primary)

        Text(skin.interpolation == .nearest ? "像素风" : "流畅线条")
          .font(.system(size: 10))
          .foregroundColor(.secondary)

        Spacer()

        if selected {
          Image(systemName: "checkmark.circle.fill")
            .foregroundColor(theme.accent)
            .font(.system(size: 14))
        } else if !skin.isBuiltIn {
          Button {
            skinPendingDelete = skin
          } label: {
            Image(systemName: "trash")
              .font(.system(size: 11))
              .foregroundColor(.secondary)
          }
          .buttonStyle(.plain)
          .help("删除此自定义皮肤")
        }
      }

      ZStack {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
          .fill(Color.primary.opacity(0.04))
        if let url = skin.previewImageURL, let nsImage = NSImage(contentsOf: url) {
          Image(nsImage: nsImage)
            .interpolation(skin.interpolation == .nearest ? .none : .high)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .padding(6)
        } else {
          Image(systemName: "pawprint")
            .font(.system(size: 28))
            .foregroundColor(.secondary)
        }
      }
      .frame(height: 92)

      VStack(alignment: .leading, spacing: 2) {
        Text(skin.displayName)
          .font(.system(size: 12, weight: .semibold))
          .lineLimit(1)
        Text("\(skin.clips.count) 组动作 · \(skin.idlePool.count) 组待机彩蛋")
          .font(.system(size: 10))
          .foregroundColor(.secondary)
      }
    }
    .padding(10)
    .background(
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .fill(theme.card)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .stroke(selected ? theme.accent : Color.primary.opacity(0.10), lineWidth: selected ? 2 : 1)
    )
    .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    .onTapGesture {
      guard config.skinId != skin.id else { return }
      config.skinId = skin.id
      applyConfigChange()
      showBanner("已切换至 \(skin.groupLabel) · \(skin.displayName)")
    }
  }

  private func bannerView(_ text: String, isError: Bool) -> some View {
    HStack(spacing: 8) {
      Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
        .foregroundColor(isError ? .red : .green)
      Text(text)
        .font(.system(size: 12))
        .foregroundColor(isError ? .red : .primary)
      Spacer()
      Button {
        statusBanner = nil
      } label: {
        Image(systemName: "xmark")
          .font(.system(size: 10))
          .foregroundColor(.secondary)
      }
      .buttonStyle(.plain)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 9)
    .background(
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .fill((isError ? Color.red : Color.green).opacity(0.10))
    )
  }

  // MARK: - Actions

  private func reloadSkinsAndConfig() {
    let paths = state.repo.paths
    config = PetConfigStore.load(paths: paths)
    skins = PetSkinCatalog.loadAll(
      builtInDir: paths.petBuiltInAssetsDir,
      customSkinsDir: paths.petCustomSkinsDir,
      customOrder: config.customSkinOrder
    )
    if !skins.contains(where: { $0.id == config.skinId }), let first = skins.first {
      config.skinId = first.id
    }
  }

  private func applyConfigChange(toggleLifecycle: Bool = false) {
    let paths = state.repo.paths
    do {
      try PetConfigStore.save(config, paths: paths, notify: true)
      if toggleLifecycle {
        if config.enabled {
          _ = PetConfigStore.launchPetIfNeeded(paths: paths)
        } else {
          PetConfigStore.terminatePetIfRunning()
        }
      } else if config.enabled && !PetConfigStore.isPetRunning() {
        _ = PetConfigStore.launchPetIfNeeded(paths: paths)
      }
    } catch {
      showBanner("保存桌宠配置失败：\(error.localizedDescription)", isError: true)
    }
  }

  private func triggerPreview(_ clipId: String) {
    let paths = state.repo.paths
    if config.enabled && !PetConfigStore.isPetRunning() {
      _ = PetConfigStore.launchPetIfNeeded(paths: paths)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
        PetIPC.postCommand("playClip", clipId: clipId)
      }
    } else {
      PetIPC.postCommand("playClip", clipId: clipId)
    }
  }

  private func importSkinZip() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.zip]
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    panel.message = "选择自定义桌宠动画压缩包（.zip）"
    guard panel.runModal() == .OK, let zipURL = panel.url else { return }

    let paths = state.repo.paths
    do {
      var updated = config
      let installed = try PetSkinCatalog.importZip(
        zipURL: zipURL,
        into: paths.petCustomSkinsDir,
        config: &updated
      )
      updated.skinId = installed.id
      config = updated
      try PetConfigStore.save(config, paths: paths, notify: true)
      if config.enabled && !PetConfigStore.isPetRunning() {
        _ = PetConfigStore.launchPetIfNeeded(paths: paths)
      }
      reloadSkinsAndConfig()
      showBanner("已导入为 \(installed.groupLabel) · \(installed.displayName)（\(installed.clips.count) 组动作）并立即切换")
    } catch {
      showBanner("导入失败：\(error.localizedDescription)", isError: true)
    }
  }

  private func deleteSkin(_ skin: PetSkinDescriptor) {
    let paths = state.repo.paths
    do {
      var updated = config
      try PetSkinCatalog.deleteCustomSkin(id: skin.id, in: paths.petCustomSkinsDir, config: &updated)
      config = updated
      try PetConfigStore.save(config, paths: paths, notify: true)
      reloadSkinsAndConfig()
      showBanner("已删除自定义皮肤「\(skin.displayName)」")
    } catch {
      showBanner("删除失败：\(error.localizedDescription)", isError: true)
    }
    skinPendingDelete = nil
  }

  private func openLocalSkinsFolder() {
    let paths = state.repo.paths
    do {
      let dir = try PetSkinCatalog.ensureCustomSkinsDirectory(at: paths.petCustomSkinsDir)
      NSWorkspace.shared.open(dir)
    } catch {
      showBanner("无法打开本地动画目录：\(error.localizedDescription)", isError: true)
    }
  }

  private func copyPromptToClipboard() {
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(PetSkinPrompt.template, forType: .string)
    copiedPrompt = true
    showBanner("已复制自制动画提示词（含 ZIP 目录结构与 manifest.json 规范）到剪贴板")
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
      copiedPrompt = false
    }
  }

  private func revealPetAppInFinder() {
    let url = PetConfigStore.resolvePetAppURL(paths: state.repo.paths)
    if FileManager.default.fileExists(atPath: url.path) {
      NSWorkspace.shared.activateFileViewerSelecting([url])
    } else {
      showBanner("未在安装包内找到 TriFectaPet.app（路径：\(url.path)）", isError: true)
    }
  }

  private func openAccessibilityPreferences() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
      NSWorkspace.shared.open(url)
    }
  }

  private func showBanner(_ text: String, isError: Bool = false) {
    statusBanner = text
    statusIsError = isError
  }
}

private struct PromptPreviewSheet: View {
  let prompt: String
  let onCopy: () -> Void
  let onClose: () -> Void
  @State private var copied = false

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("自定义桌宠动画制作提示词与打包规范")
          .font(.system(size: 15, weight: .semibold))
        Spacer()
        Button(copied ? "已复制 ✓" : "一键复制") {
          onCopy()
          copied = true
          DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { copied = false }
        }
        Button("关闭") { onClose() }
      }

      ScrollView {
        Text(prompt)
          .font(.system(size: 11.5, design: .monospaced))
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(12)
      }
      .background(
        RoundedRectangle(cornerRadius: 8, style: .continuous)
          .fill(Color.primary.opacity(0.05))
      )
    }
    .padding(18)
    .frame(width: 660, height: 480)
  }
}
