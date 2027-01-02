//
//  输入页：原生 macOS Form(.grouped) —— 方案管理、输入行为（含切换应用保持中/英文开关）、模糊拼音。
//
import SwiftUI
import TriFectaSettingsCore

struct InputPage: View {
  @EnvironmentObject private var state: AppState
  @State private var selectedSchema: String?
  @State private var showAddSheet = false
  @State private var dragTarget: String?

  var body: some View {
    Form {
      // MARK: - 输入方案
      Section {
        if !state.schemaListCustomized {
          LabeledContent("当前方案模式") {
            Text("推荐默认（朙月拼音 · \(state.simplifiedDefault ? "简体" : "繁體")）")
              .foregroundStyle(.secondary)
          }
        }

        ForEach(state.schemaList, id: \.self) { id in
          schemaRow(id, isDefault: id == state.schemaList.first, dropTargeted: dragTarget == id)
            .onDrag {
              NSItemProvider(object: id as NSString)
            }
            .dropDestination(for: String.self) { items, _ in
              guard let dragged = items.first, dragged != id else { return false }
              withAnimation(.snappy) {
                state.moveSchema(dragged, onto: id)
              }
              return true
            } isTargeted: { targeted in
              dragTarget = targeted ? id : nil
            }
        }

        HStack(spacing: 8) {
          Button {
            showAddSheet = true
          } label: {
            Label("添加方案…", systemImage: "plus")
          }
          .disabled(availableToAdd.isEmpty)

          Button(role: .destructive) {
            removeSelectedSchema()
          } label: {
            Label("移除选中", systemImage: "minus")
          }
          .disabled(selectedSchema == nil || state.schemaList.count <= 1)

          Spacer()

          if let selected = selectedSchema, selected != state.schemaList.first {
            Button("设为默认方案") {
              state.setDefaultSchema(selected)
            }
          }
        }
        .controlSize(.small)
      } header: {
        Text("输入方案")
      } footer: {
        Text("排在第一位的方案为默认输入方案，支持直接上下拖拽调整顺序。")
      }

      // MARK: - 输入行为
      Section("输入行为") {
        if state.defaultSchema?.simplifiedSwitch != nil {
          Picker("默认简繁", selection: Binding(
            get: { state.simplifiedDefault },
            set: { state.simplifiedDefault = $0 }
          )) {
            Text("简体").tag(true)
            Text("繁體").tag(false)
          }
          .pickerStyle(.segmented)
          .frame(maxWidth: 260)
        } else {
          LabeledContent("默认简繁") {
            Text("当前方案不支持").foregroundStyle(.secondary)
          }
        }

        Toggle(isOn: $state.groupColors.preserveLanguageAcrossApps) {
          SettingRowLabel(
            "切换应用时保持当前中/英文状态",
            subtitle: "开启后切到终端、编辑器、聚焦搜索或其他应用时不再自动切回英文，所有应用共享当前中/英文状态；关闭则恢复按应用独立记忆及默认英文应用规则"
          )
        }

        if state.defaultSchema?.fullShapeSwitch != nil {
          Toggle("默认使用全角标点", isOn: Binding(
            get: { state.fullShapeDefault },
            set: { state.fullShapeDefault = $0 }
          ))
        } else {
          LabeledContent("默认使用全角标点") {
            Text("当前方案不支持").foregroundStyle(.secondary)
          }
        }

        if state.defaultSchema?.englishCandidatesSwitch != nil {
          Toggle(isOn: Binding(
            get: { state.englishCandidatesDefault },
            set: { state.englishCandidatesDefault = $0 }
          )) {
            SettingRowLabel(
              "中文模式英文联想",
              subtitle: "输入英文前缀自动补全高频单词（如 satis → satisfaction）"
            )
          }
        }

        if state.defaultSchema?.symbolCandidatesSwitch != nil {
          Toggle(isOn: Binding(
            get: { state.symbolCandidatesDefault },
            set: { state.symbolCandidatesDefault = $0 }
          )) {
            SettingRowLabel(
              "数学与希腊符号输入",
              subtitle: "支持 alpha / delta / mu / omega / jiaodu / deg 等直接输入，亦支持 /xl /sx /dw"
            )
          }
        }
      }

      // MARK: - 模糊拼音
      Section {
        Toggle(isOn: Binding(
          get: { state.fuzzyPinyin.enabled },
          set: { newVal in
            state.fuzzyPinyin.enabled = newVal
            if newVal && !state.fuzzyPinyin.hasAnyGroupEnabled {
              state.fuzzyPinyin.zhZ = true
              state.fuzzyPinyin.anAng = true
              state.fuzzyPinyin.enEng = true
            }
          }
        )) {
          SettingRowLabel(
            "启用模糊拼音",
            subtitle: "精确拼音优先占第 1 组（1~3 位），模糊候选初始落于第 2/3 组不抢位，高频选用后自动按正常词频上浮"
          )
        }

        if state.fuzzyPinyin.enabled {
          VStack(alignment: .leading, spacing: 10) {
            Text("按口音习惯勾选需要启用的模糊音分组（保存并应用后立即部署生效）：")
              .font(.caption)
              .foregroundStyle(.secondary)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
              fuzzyOptionToggle("平翘舌（z↔zh / c↔ch / s↔sh）", isOn: $state.fuzzyPinyin.zhZ)
              fuzzyOptionToggle("前后鼻音（an↔ang）", isOn: $state.fuzzyPinyin.anAng)
              fuzzyOptionToggle("前后鼻音（en↔eng / in↔ing）", isOn: $state.fuzzyPinyin.enEng)
              fuzzyOptionToggle("边鼻音（l↔n）", isOn: $state.fuzzyPinyin.lN)
              fuzzyOptionToggle("唇齿/舌根（f↔h）", isOn: $state.fuzzyPinyin.fH)
              fuzzyOptionToggle("卷舌/边音（r↔l）", isOn: $state.fuzzyPinyin.rL)
              fuzzyOptionToggle("复韵母（ian↔iang）", isOn: $state.fuzzyPinyin.ianIang)
              fuzzyOptionToggle("复韵母（uan↔uang）", isOn: $state.fuzzyPinyin.uanUang)
            }
          }
          .padding(.vertical, 4)
        }
      } header: {
        Text("模糊拼音")
      }
    }
    .formStyle(.grouped)
    .onAppear {
      if selectedSchema == nil || !state.schemaList.contains(selectedSchema ?? "") {
        selectedSchema = state.schemaList.first
      }
    }
    .sheet(isPresented: $showAddSheet) {
      AddSchemaSheet(selection: $selectedSchema)
        .environmentObject(state)
    }
  }

  private func schemaRow(_ id: String, isDefault: Bool, dropTargeted: Bool) -> some View {
    let isSelected = selectedSchema == id
    return HStack(spacing: 10) {
      Button {
        if !isDefault { state.setDefaultSchema(id) }
        selectedSchema = id
      } label: {
        Image(systemName: isDefault ? "checkmark.circle.fill" : "circle")
          .foregroundStyle(isDefault ? Color.accentColor : Color.secondary)
      }
      .buttonStyle(.plain)
      .help(isDefault ? "当前默认方案" : "设为默认方案")

      Label(schemaName(id), systemImage: "keyboard")
        .fontWeight(isDefault ? .medium : .regular)

      Spacer()

      if isDefault {
        Text("默认")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
    .padding(.vertical, 2)
    .padding(.horizontal, 4)
    .background(
      RoundedRectangle(cornerRadius: 6, style: .continuous)
        .fill(dropTargeted ? Color.accentColor.opacity(0.16)
              : (isSelected ? Color.accentColor.opacity(0.09) : Color.clear))
    )
    .contentShape(Rectangle())
    .onTapGesture {
      selectedSchema = id
    }
  }

  private func removeSelectedSchema() {
    guard let selected = selectedSchema, state.schemaList.count > 1 else { return }
    let wasDefault = selected == state.schemaList.first
    let index = state.schemaList.firstIndex(of: selected) ?? 0
    state.toggleSchema(selected)
    if wasDefault {
      selectedSchema = state.schemaList.first
    } else {
      selectedSchema = state.schemaList[min(index, state.schemaList.count - 1)]
    }
  }

  private var availableToAdd: [String] {
    let enabled = Set(state.schemaList)
    return state.schemas.map { $0.id }.filter { !enabled.contains($0) }
  }

  static let schemaGroups = ["拼音", "注音", "五笔 · 形码", "笔画", "其它"]

  static func groupOf(_ id: String) -> String {
    let g = id.lowercased()
    if g.hasPrefix("bopomofo") { return "注音" }
    if g.hasPrefix("cangjie") || g.hasPrefix("quick") { return "五笔 · 形码" }
    if g.hasPrefix("stroke") { return "笔画" }
    if g.hasPrefix("luna") || g.hasPrefix("terra") || g.hasPrefix("double") { return "拼音" }
    return "其它"
  }

  private func schemaName(_ id: String) -> String {
    state.schemas.first { $0.id == id }?.displayName ?? id
  }

  private func fuzzyOptionToggle(_ title: String, isOn: Binding<Bool>) -> some View {
    Toggle(title, isOn: Binding(
      get: { isOn.wrappedValue },
      set: { newVal in
        isOn.wrappedValue = newVal
        if !newVal && !state.fuzzyPinyin.hasAnyGroupEnabled {
          state.fuzzyPinyin.enabled = false
        }
      }
    ))
    .toggleStyle(.checkbox)
  }
}

/// 添加输入方案弹窗：原生 macOS 双栏列表 + 搜索框 + 原生底部操作条
struct AddSchemaSheet: View {
  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject private var state: AppState
  @Binding var selection: String?
  @State private var currentGroup: String = InputPage.schemaGroups[0]
  @State private var query = ""
  @State private var checked: Set<String> = []

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text("添加输入方案")
          .font(.headline)
        Spacer()
        TextField("搜索方案…", text: $query)
          .textFieldStyle(.roundedBorder)
          .frame(width: 200)
      }
      .padding(16)

      Divider()

      HSplitView {
        List(groupsWithItems, id: \.self, selection: Binding(
          get: { Optional(currentGroup) },
          set: { if let v = $0 { currentGroup = v } }
        )) { group in
          HStack {
            Text(group)
            Spacer()
            Text("\(items(in: group).count)")
              .font(.caption.monospacedDigit())
              .foregroundStyle(.secondary)
          }
          .tag(group)
        }
        .listStyle(.sidebar)
        .frame(minWidth: 140, idealWidth: 155, maxWidth: 190)

        List(displayedSchemas, id: \.id) { schema in
          let enabled = state.schemaList.contains(schema.id)
          HStack {
            Toggle(isOn: Binding(
              get: { enabled || checked.contains(schema.id) },
              set: { isOn in
                guard !enabled else { return }
                if isOn { checked.insert(schema.id) } else { checked.remove(schema.id) }
              }
            )) {
              VStack(alignment: .leading, spacing: 1) {
                Text(schema.displayName)
                Text(schema.id)
                  .font(.caption2.monospaced())
                  .foregroundStyle(.secondary)
              }
            }
            .toggleStyle(.checkbox)
            .disabled(enabled)

            Spacer()

            if enabled {
              Text("已启用")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
          }
        }
        .listStyle(.inset(alternatesRowBackgrounds: true))
      }

      Divider()

      HStack {
        if !checked.isEmpty {
          Text("已选择 \(checked.count) 个方案")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        Spacer()
        Button("取消") { dismiss() }
          .keyboardShortcut(.cancelAction)
        Button("添加\(checked.isEmpty ? "" : "（\(checked.count)）")") {
          for id in checked where !state.schemaList.contains(id) {
            state.toggleSchema(id)
          }
          selection = checked.sorted().last ?? selection
          dismiss()
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.defaultAction)
        .disabled(checked.isEmpty)
      }
      .padding(14)
    }
    .frame(width: 580, height: 440)
  }

  private var groupsWithItems: [String] {
    InputPage.schemaGroups.filter { !items(in: $0).isEmpty }
  }

  private func items(in group: String) -> [SchemaInfo] {
    state.schemas.filter { InputPage.groupOf($0.id) == group }.sorted { $0.id < $1.id }
  }

  private var displayedSchemas: [SchemaInfo] {
    if query.trimmingCharacters(in: .whitespaces).isEmpty {
      return items(in: currentGroup)
    }
    return state.schemas
      .filter {
        $0.displayName.localizedCaseInsensitiveContains(query)
          || $0.id.localizedCaseInsensitiveContains(query)
      }
      .sorted { $0.id < $1.id }
  }
}
