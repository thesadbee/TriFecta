//
//  主界面：macOS 原生 NavigationSplitView + Sidebar List + Unified Toolbar，
//  左下角常驻输入法试打区，右上角工具栏提供原生保存/放弃操作。
//
import SwiftUI
import AppKit

enum WindowMetrics {
  static let minWidth: CGFloat = 820
  static let minHeight: CGFloat = 580
}

enum SettingsPage: String, CaseIterable, Identifiable {
  case input = "输入"
  case customPhrase = "自定义短语"
  case appearance = "外观"
  case shortcuts = "快捷键"
  case pet = "桌宠"
  case guiAppearance = "界面"
  case sync = "同步"
  case about = "关于"

  var id: String { rawValue }

  var icon: String {
    switch self {
    case .input: return "keyboard"
    case .customPhrase: return "text.badge.plus"
    case .appearance: return "paintbrush"
    case .shortcuts: return "command"
    case .pet: return "pawprint"
    case .guiAppearance: return "circle.lefthalf.filled"
    case .sync: return "arrow.triangle.2.circlepath"
    case .about: return "info.circle"
    }
  }
}

struct ContentView: View {
  @EnvironmentObject private var state: AppState
  @EnvironmentObject private var themeManager: AppThemeManager
  @Environment(\.appTheme) private var theme
  @StateObject private var updater = AboutUpdateModel()
  @AppStorage("autoCheckTriFecta") private var autoCheck = true
  @State private var selection: SettingsPage = .input
  @State private var columnVisibility: NavigationSplitViewVisibility = .all
  @State private var imeTestText: String = ""

  var body: some View {
    NavigationSplitView(columnVisibility: $columnVisibility) {
      sidebar
        .navigationSplitViewColumnWidth(min: 200, ideal: 224, max: 260)
    } detail: {
      detailView
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(selection.rawValue)
        .toolbar { mainToolbar }
    }
    .navigationSplitViewStyle(.balanced)
    .task(id: autoCheck) {
      guard autoCheck else { return }
      while !Task.isCancelled {
        await updater.refresh()
        try? await Task.sleep(for: .seconds(86400))
      }
    }
    .alert("出错了", isPresented: $state.showingError) {
      Button("好", role: .cancel) {}
    } message: {
      Text(state.lastError ?? "")
    }
    .sheet(isPresented: $state.showingOnboarding) {
      OnboardingSheetView(isFirstInstall: state.onboardingIsFirstInstall) { committed in
        state.showingOnboarding = false
        if committed {
          state.reloadAsync(force: true)
        }
      }
      .environmentObject(state)
      .environment(\.appTheme, theme)
      .preferredColorScheme(themeManager.preferredColorScheme)
      .tint(themeManager.tintColor)
      .interactiveDismissDisabled(true)
    }
  }

  // MARK: - 原生侧边栏

  private var sidebar: some View {
    List(selection: $selection) {
      Section("输入法") {
        sidebarRow(.input)
        sidebarRow(.customPhrase)
        sidebarRow(.appearance)
        sidebarRow(.shortcuts)
      }
      Section("扩展与窗口") {
        sidebarRow(.pet)
        sidebarRow(.guiAppearance)
      }
      Section("数据与关于") {
        sidebarRow(.sync)
        sidebarRow(.about)
      }
    }
    .listStyle(.sidebar)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      sidebarFooter
    }
  }

  @ViewBuilder
  private func sidebarRow(_ page: SettingsPage) -> some View {
    let label = Label(page.rawValue, systemImage: page.icon)
      .tag(page)
    if page == .about && updater.hasUpdate {
      label.badge("新")
    } else {
      label
    }
  }

  private var sidebarFooter: some View {
    VStack(alignment: .leading, spacing: 10) {
      Divider()

      if state.loaded?.userSquirrelYamlExists == false {
        Text("配置尚未生成：首次保存将拷贝默认配置基线。")
          .font(.caption2)
          .foregroundStyle(.secondary)
      }

      Button {
        state.openOnboarding(firstInstall: false)
      } label: {
        Label("交互与设置引导", systemImage: "sparkles")
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(.bordered)
      .controlSize(.small)

      // 左下角常驻输入法试打区：在任意设置页调整完可直接在此验证效果
      VStack(alignment: .leading, spacing: 5) {
        HStack {
          Label("输入法试打", systemImage: "text.cursor")
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
          Spacer()
          if !imeTestText.isEmpty {
            Button("清空") {
              imeTestText = ""
            }
            .buttonStyle(.link)
            .controlSize(.small)
          }
        }
        TextField("切到中文直接试打…", text: $imeTestText, axis: .vertical)
          .textFieldStyle(.roundedBorder)
          .font(.callout)
          .lineLimit(2...4)
      }
    }
    .padding(.horizontal, 12)
    .padding(.bottom, 12)
    .padding(.top, 2)
  }

  // MARK: - 右侧详情页

  @ViewBuilder
  private var detailView: some View {
    switch selection {
    case .input: InputPage()
    case .customPhrase: CustomPhrasePage()
    case .appearance: AppearancePage()
    case .shortcuts: ShortcutsPage()
    case .pet: PetPage()
    case .guiAppearance: GuiAppearancePage()
    case .sync: SyncPage()
    case .about: AboutPage(updater: updater, autoCheck: $autoCheck)
    }
  }

  // MARK: - 原生统一工具栏

  @ToolbarContentBuilder
  private var mainToolbar: some ToolbarContent {
    ToolbarItem(placement: .status) {
      toolbarStatusView
    }
    ToolbarItemGroup(placement: .primaryAction) {
      Button("放弃修改") {
        state.discardChanges()
      }
      .disabled(!state.isDirty || state.status == .deploying)

      Button("保存并应用") {
        state.save()
      }
      .buttonStyle(.borderedProminent)
      .disabled(!state.isDirty || state.status == .deploying)
    }
  }

  @ViewBuilder
  private var toolbarStatusView: some View {
    switch state.status {
    case .deploying:
      HStack(spacing: 6) {
        ProgressView()
          .controlSize(.small)
        Text("正在保存并部署…")
          .font(.callout)
          .foregroundStyle(.secondary)
      }
    case .saved(let msg):
      if state.isDirty {
        unsavedIndicator
      } else {
        Text(msg)
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .frame(maxWidth: 260, alignment: .trailing)
      }
    case .failed(let msg):
      Label(msg, systemImage: "exclamationmark.triangle.fill")
        .font(.caption)
        .foregroundStyle(.red)
        .lineLimit(1)
        .frame(maxWidth: 240, alignment: .trailing)
    case .idle:
      if state.isDirty {
        unsavedIndicator
      }
    }
  }

  private var unsavedIndicator: some View {
    Label("有未保存的更改", systemImage: "circle.fill")
      .font(.caption)
      .foregroundStyle(.orange)
      .symbolRenderingMode(.hierarchical)
  }
}
