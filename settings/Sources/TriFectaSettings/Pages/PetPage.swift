//
//  桌宠设置页：原生 macOS Form(.grouped) —— 总开关、B 组像素模块化换肤、自定义皮肤导入、
//  尺寸与光标距离滑块、联动与省电选项、辅助功能权限。
//
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import TriFectaSettingsCore

struct PetPage: View {
  @EnvironmentObject private var state: AppState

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
    Form {
      if let banner = statusBanner {
        Section {
          HStack(spacing: 8) {
            Image(systemName: statusIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
              .foregroundStyle(statusIsError ? Color.red : Color.green)
            Text(banner)
              .font(.callout)
              .foregroundStyle(statusIsError ? Color.red : Color.primary)
            Spacer()
            Button {
              statusBanner = nil
            } label: {
              Image(systemName: "xmark")
                .font(.caption)
            }
            .buttonStyle(.borderless)
          }
        }
      }

      // MARK: - 1. 总开关
      Section {
        Toggle(isOn: Binding(
          get: { config.enabled },
          set: { newVal in
            config.enabled = newVal
            applyConfigChange(toggleLifecycle: true)
          }
        )) {
          SettingRowLabel(
            "启用桌面小宠物（吐司猫）",
            subtitle: "在光标右下方常驻吐司猫，支持多屏与全屏应用，点击穿透不抢焦点；所有调整实时生效"
          )
        }
      } header: {
        Text("基本设置")
      }

      // MARK: - 2. 动画模板
      Section {
        HStack {
          Text("已安装 \(skins.count) 组皮肤（默认 B 组像素风，导入 ZIP 按 C / D 组顺排）")
            .font(.caption)
            .foregroundStyle(.secondary)
          Spacer()
          Button {
            reloadSkinsAndConfig()
            showBanner("已刷新本地皮肤列表（共 \(skins.count) 组）")
          } label: {
            Label("刷新", systemImage: "arrow.clockwise")
          }
          .controlSize(.small)
        }

        if skins.isEmpty {
          Text("未检测到桌宠动画素材，请重新安装 TriFecta 或导入自定义动画 ZIP。")
            .foregroundStyle(.secondary)
        } else {
          LazyVGrid(columns: gridColumns, spacing: 10) {
            ForEach(skins) { skin in
              skinCard(skin)
            }
          }
          .padding(.vertical, 4)
        }
      } header: {
        Text("动画模板")
      }

      // MARK: - 3. 模块化猫猫换肤（B 组像素风）
      if let modularSkin = activeSkin, modularSkin.supportsModularRecolor {
        modularAppearanceSection(for: modularSkin)
      }

      // MARK: - 4. 尺寸缩放与光标距离
      Section {
        LabeledContent {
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
              .font(.callout.monospacedDigit())
              .foregroundStyle(.secondary)
              .frame(width: 40, alignment: .trailing)

            Button("默认") {
              config.scale = 1.0
              applyConfigChange()
            }
            .controlSize(.small)
            .disabled(abs(config.scale - 1.0) < 0.01)
          }
        } label: {
          SettingRowLabel(
            "尺寸缩放",
            subtitle: String(
              format: "窗口约 %.0f × %.0f pt",
              PetGeometry.baseWindowSize.width * config.scale,
              PetGeometry.baseWindowSize.height * config.scale
            )
          )
        }

        LabeledContent {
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
              .font(.callout.monospacedDigit())
              .foregroundStyle(.secondary)
              .frame(width: 40, alignment: .trailing)

            Button("默认") {
              config.cursorOffset = PetConfig.defaultCursorOffset
              applyConfigChange()
            }
            .controlSize(.small)
            .disabled(abs(config.cursorOffset - PetConfig.defaultCursorOffset) < 0.5)
          }
        } label: {
          SettingRowLabel(
            "与光标距离",
            subtitle: "相对鼠标右下方的偏移间距，靠近屏幕右/下边缘时自动避让"
          )
        }
      } header: {
        Text("大小与位置")
      }

      // MARK: - 5. 自定义动画与 DIY 导入
      Section {
        LabeledContent {
          Button("选择 ZIP 导入…") { importSkinZip() }
        } label: {
          SettingRowLabel(
            "导入动画 ZIP",
            subtitle: "支持 manifest.json、单文件 APNG/HEICS/WebP 或序列帧目录，自动按 C / D 组排序"
          )
        }

        LabeledContent {
          Button("在 Finder 中打开") { openLocalSkinsFolder() }
        } label: {
          SettingRowLabel(
            "本地动画目录",
            subtitle: "~/Library/Rime/pet_skins/"
          )
        }

        LabeledContent {
          HStack(spacing: 8) {
            Button("查看规范") { showingPromptSheet = true }
            Button(copiedPrompt ? "已复制 ✓" : "复制提示词") { copyPromptToClipboard() }
          }
        } label: {
          SettingRowLabel(
            "自制动画提示词",
            subtitle: "包含完整目录结构、290×215 画布锚点与切片 ID 规范"
          )
        }
      } header: {
        Text("自定义皮肤工作台")
      }

      // MARK: - 6. 联动、待机与省电
      Section("联动与省电") {
        Toggle(isOn: Binding(
          get: { config.imeLinkEnabled },
          set: { newVal in
            config.imeLinkEnabled = newVal
            applyConfigChange()
          }
        )) {
          SettingRowLabel(
            "输入法三色与滑块联动",
            subtitle: "选红/黄/绿候选时弹出对应吐司，滑块模式同步跳跃与预热"
          )
        }

        Toggle(isOn: Binding(
          get: { config.idleEnabled },
          set: { newVal in
            config.idleEnabled = newVal
            applyConfigChange()
          }
        )) {
          SettingRowLabel(
            "闲置随机待机彩蛋",
            subtitle: "键鼠闲置后流式加载 16 组剧情与联动动作（播完自动释放内存）"
          )
        }
        .disabled(config.staticMode)

        Picker("待机触发等待时间", selection: Binding(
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
        .disabled(!config.idleEnabled || config.staticMode)

        Toggle(isOn: Binding(
          get: { config.staticMode },
          set: { newVal in
            config.staticMode = newVal
            applyConfigChange()
          }
        )) {
          SettingRowLabel(
            "省电静态模式",
            subtitle: "仅在点击/拖拽/选字事件时切换单帧，关闭循环帧定时器（空闲 CPU ≈ 0%）"
          )
        }

        LabeledContent("动作试玩预览") {
          HStack(spacing: 6) {
            Button("中/英切换") { triggerPreview("previewLangSwitch") }
            Button("红吐司") { triggerPreview("pop_red") }
            Button("黄吐司") { triggerPreview("pop_yellow") }
            Button("绿吐司") { triggerPreview("pop_green") }
            Button("滑块") { triggerPreview("slider_next") }
            Button("彩蛋") { triggerPreview("randomIdle") }
          }
          .controlSize(.small)
          .disabled(!config.enabled)
        }
      }

      // MARK: - 7. 辅助功能权限
      Section {
        LabeledContent {
          HStack(spacing: 8) {
            Button("定位 TriFectaPet") { revealPetAppInFinder() }
            Button("打开辅助功能设置") { openAccessibilityPreferences() }
          }
        } label: {
          SettingRowLabel(
            "全局鼠标点击互动权限",
            subtitle: "跟随光标、待机与输入法联动无需权限；如需在其他应用内响应左键拍打/长按炸毛/右键/拖拽，请在「辅助功能」中允许 TriFectaPet"
          )
        }
      } header: {
        Text("权限")
      } footer: {
        Text("默认出现在光标右下方，靠近屏幕右/下边缘自动规避；自定义皮肤存于 ~/Library/Rime/pet_skins/。")
      }
    }
    .formStyle(.grouped)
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

  // MARK: - 模块化换肤 Section

  @ViewBuilder
  private func modularAppearanceSection(for skin: PetSkinDescriptor) -> some View {
    let sameAppearance = (config.zhAppearance == config.enAppearance)

    Section {
      HStack {
        Picker("正在编辑", selection: $editingEnglishAppearance) {
          Text("中文状态").tag(false)
          Text("英文状态").tag(true)
        }
        .pickerStyle(.segmented)
        .frame(width: 220)
        .onChange(of: editingEnglishAppearance) { isEN in
          triggerPreview(isEN ? "setLangEN" : "setLangZH")
        }

        Spacer()

        Button("预览切换") {
          triggerPreview("previewLangSwitch")
        }
        .controlSize(.small)
        .disabled(!config.enabled)

        Button("恢复默认") {
          config.zhAppearance = .defaultChinese
          config.enAppearance = .defaultEnglish
          applyConfigChange()
          showBanner("已恢复默认配色：中文经典橘猫 / 英文英短蓝猫")
        }
        .controlSize(.small)
        .disabled(config.zhAppearance == .defaultChinese && config.enAppearance == .defaultEnglish)
      }

      HStack(spacing: 10) {
        languageAppearancePreviewCard(
          title: "中文状态",
          badge: "中",
          skin: skin,
          appearance: config.zhAppearance,
          selected: !editingEnglishAppearance
        ) {
          editingEnglishAppearance = false
        }

        Image(systemName: sameAppearance ? "sparkles" : "bolt.fill")
          .foregroundStyle(sameAppearance ? Color.cyan : Color.orange)
          .help(sameAppearance ? "当前中英文同色：切换时触发星芒快切动画" : "当前中英文异色：切换时触发白黄绿闪电变身")

        languageAppearancePreviewCard(
          title: "英文状态",
          badge: "EN",
          skin: skin,
          appearance: config.enAppearance,
          selected: editingEnglishAppearance
        ) {
          editingEnglishAppearance = true
        }
      }
      .padding(.vertical, 2)

      VStack(alignment: .leading, spacing: 8) {
        Text("毛色皮肤（共 \(PetModularCatalog.coats.count) 套）")
          .font(.callout.weight(.medium))
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
          ForEach(PetModularCatalog.coats) { coat in
            let isPicked = editingAppearance.coatId == coat.id
            Button {
              updateEditingAppearance { $0.coatId = coat.id }
            } label: {
              HStack(spacing: 6) {
                HStack(spacing: 2) {
                  ForEach(Array(coat.swatchColors.enumerated()), id: \.offset) { _, rgb in
                    Circle()
                      .fill(Color(red: Double(rgb.r) / 255, green: Double(rgb.g) / 255, blue: Double(rgb.b) / 255))
                      .frame(width: 9, height: 9)
                      .overlay(Circle().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
                  }
                }
                VStack(alignment: .leading, spacing: 1) {
                  Text(coat.name)
                    .font(.caption.weight(isPicked ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                  Text(coat.subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Spacer(minLength: 0)
                if isPicked {
                  Image(systemName: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
                }
              }
              .padding(.horizontal, 8)
              .padding(.vertical, 6)
              .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                  .fill(isPicked ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor))
              )
              .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                  .strokeBorder(isPicked ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: isPicked ? 1.5 : 0.75)
              )
            }
            .buttonStyle(.plain)
          }
        }
      }
      .padding(.vertical, 4)

      VStack(alignment: .leading, spacing: 8) {
        Text("瞳孔颜色（共 \(PetModularCatalog.eyes.count) 套）")
          .font(.callout.weight(.medium))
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
                    .overlay(Circle().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
                  Circle()
                    .fill(Color(red: Double(eye.rightIris.r) / 255, green: Double(eye.rightIris.g) / 255, blue: Double(eye.rightIris.b) / 255))
                    .frame(width: 10, height: 10)
                    .overlay(Circle().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
                }
                Text(eye.name)
                  .font(.caption.weight(isPicked ? .semibold : .regular))
                  .foregroundStyle(.primary)
                  .lineLimit(1)
                Spacer(minLength: 0)
                if isPicked {
                  Image(systemName: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
                }
              }
              .padding(.horizontal, 8)
              .padding(.vertical, 6)
              .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                  .fill(isPicked ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor))
              )
              .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                  .strokeBorder(isPicked ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: isPicked ? 1.5 : 0.75)
              )
            }
            .buttonStyle(.plain)
          }
        }
      }
      .padding(.vertical, 4)
    } header: {
      Text("模块化猫猫换肤（中 / 英文独立配色）")
    } footer: {
      Text("基于单一像素骨架实时着色（零额外功耗）；按 Shift 切换中/英时将触发\(sameAppearance ? "星芒快切提示动画" : "轴向旋转白黄绿闪电变身动画")。")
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
          RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(Color(nsColor: .quaternaryLabelColor).opacity(0.25))
          if let cg = PetModularRecolorer.renderPreview(skin: skin, appearance: appearance) {
            Image(decorative: cg, scale: 1.0)
              .interpolation(.none)
              .resizable()
              .aspectRatio(contentMode: .fit)
              .padding(4)
          }
        }
        .frame(width: 74, height: 54)

        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: 5) {
            Text(badge)
              .font(.caption2.bold())
              .padding(.horizontal, 5)
              .padding(.vertical, 1)
              .background(Capsule().fill(selected ? Color.accentColor : Color(nsColor: .quaternaryLabelColor)))
              .foregroundStyle(selected ? Color.white : Color.primary)
            Text(title)
              .font(.callout.weight(.medium))
              .foregroundStyle(.primary)
          }
          Text("\(coat.name) · \(eye.name)")
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        Spacer(minLength: 0)
      }
      .padding(8)
      .background(
        RoundedRectangle(cornerRadius: 9, style: .continuous)
          .fill(selected ? Color.accentColor.opacity(0.09) : Color(nsColor: .controlBackgroundColor))
      )
      .overlay(
        RoundedRectangle(cornerRadius: 9, style: .continuous)
          .strokeBorder(selected ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: selected ? 1.5 : 0.75)
      )
    }
    .buttonStyle(.plain)
  }

  private func skinCard(_ skin: PetSkinDescriptor) -> some View {
    let selected = config.skinId == skin.id
    return VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 6) {
        Text(skin.id == PetConfig.defaultSkinId ? "\(skin.groupLabel) · 默认" : skin.groupLabel)
          .font(.caption2.bold())
          .padding(.horizontal, 6)
          .padding(.vertical, 2)
          .background(Capsule().fill(selected ? Color.accentColor : Color(nsColor: .quaternaryLabelColor)))
          .foregroundStyle(selected ? Color.white : Color.primary)

        Text(skin.interpolation == .nearest ? "像素风" : "流畅线条")
          .font(.caption2)
          .foregroundStyle(.secondary)

        Spacer()

        if selected {
          Image(systemName: "checkmark.circle.fill")
            .foregroundStyle(Color.accentColor)
        } else if !skin.isBuiltIn {
          Button(role: .destructive) {
            skinPendingDelete = skin
          } label: {
            Image(systemName: "trash")
              .font(.caption)
          }
          .buttonStyle(.borderless)
          .help("删除此自定义皮肤")
        }
      }

      ZStack {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
          .fill(Color(nsColor: .quaternaryLabelColor).opacity(0.2))
        if let url = skin.previewImageURL, let nsImage = NSImage(contentsOf: url) {
          Image(nsImage: nsImage)
            .interpolation(skin.interpolation == .nearest ? .none : .high)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .padding(6)
        } else {
          Image(systemName: "pawprint")
            .font(.title)
            .foregroundStyle(.secondary)
        }
      }
      .frame(height: 86)

      VStack(alignment: .leading, spacing: 2) {
        Text(skin.displayName)
          .font(.callout.weight(.medium))
          .lineLimit(1)
        Text("\(skin.clips.count) 组动作 · \(skin.idlePool.count) 组待机彩蛋")
          .font(.caption2)
          .foregroundStyle(.secondary)
      }
    }
    .padding(10)
    .background(
      RoundedRectangle(cornerRadius: 9, style: .continuous)
        .fill(selected ? Color.accentColor.opacity(0.08) : Color(nsColor: .controlBackgroundColor))
    )
    .overlay(
      RoundedRectangle(cornerRadius: 9, style: .continuous)
        .strokeBorder(selected ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: selected ? 1.5 : 0.75)
    )
    .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    .onTapGesture {
      guard config.skinId != skin.id else { return }
      config.skinId = skin.id
      applyConfigChange()
      showBanner("已切换至 \(skin.groupLabel) · \(skin.displayName)")
    }
  }

  // MARK: - Actions

  private func updateEditingAppearance(_ mutate: (inout CatAppearance) -> Void) {
    if editingEnglishAppearance {
      mutate(&config.enAppearance)
    } else {
      mutate(&config.zhAppearance)
    }
    applyConfigChange()
    triggerPreview(editingEnglishAppearance ? "setLangEN" : "setLangZH")
  }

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
    VStack(spacing: 0) {
      HStack {
        Text("自定义桌宠动画制作提示词与打包规范")
          .font(.headline)
        Spacer()
        Button(copied ? "已复制 ✓" : "一键复制") {
          onCopy()
          copied = true
          DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { copied = false }
        }
        Button("完成") { onClose() }
          .keyboardShortcut(.cancelAction)
      }
      .padding(16)

      Divider()

      ScrollView {
        Text(prompt)
          .font(.system(.caption, design: .monospaced))
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(14)
      }
    }
    .frame(width: 660, height: 480)
  }
}
