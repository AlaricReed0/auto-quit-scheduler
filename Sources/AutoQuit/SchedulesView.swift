import AutoQuitCore
import SwiftUI

struct SchedulesTabView: View {
    @ObservedObject var manager: RunningAppsManager
    @State private var editingRule: ScheduleRule?
    @State private var isCreatingNew = false

    var body: some View {
        VStack(spacing: 0) {
            if isCreatingNew {
                ScheduleEditorView(
                    manager: manager,
                    existingRule: nil,
                    onSave: { newRule in
                        manager.addSchedule(newRule)
                        isCreatingNew = false
                    },
                    onCancel: {
                        isCreatingNew = false
                    }
                )
            } else if let editing = editingRule {
                ScheduleEditorView(
                    manager: manager,
                    existingRule: editing,
                    onSave: { updated in
                        manager.updateSchedule(updated)
                        editingRule = nil
                    },
                    onCancel: {
                        editingRule = nil
                    }
                )
            } else {
                ruleListView
            }
        }
    }

    private var ruleListView: some View {
        VStack(spacing: 8) {
            HStack {
                Text("定点关闭规则")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    isCreatingNew = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus.circle.fill")
                        Text("新建规则")
                    }
                    .font(.callout)
                    .fontWeight(.medium)
                    .foregroundStyle(.white)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            if manager.schedules.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(.secondary)
                    Text("暂无定时规则")
                        .font(.headline)
                    Text("点击右上角“新建规则”，设置每天或工作日固定时间自动关闭指定应用。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .padding(.horizontal, 20)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(manager.schedules) { rule in
                            ScheduleRuleRow(
                                rule: rule,
                                onToggle: { enabled in
                                    var updated = rule
                                    updated.isEnabled = enabled
                                    manager.updateSchedule(updated)
                                },
                                onSkipToday: {
                                    manager.skipScheduleToday(id: rule.id)
                                },
                                onEdit: {
                                    editingRule = rule
                                },
                                onDelete: {
                                    manager.deleteSchedule(id: rule.id)
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
                }
                .frame(maxHeight: 280)
            }
        }
    }
}

private struct ScheduleRuleRow: View {
    let rule: ScheduleRule
    let onToggle: (Bool) -> Void
    let onSkipToday: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    private var isHandledToday: Bool {
        rule.lastHandledDayKey == ScheduleEngine.dayKey(for: Date())
    }

    private var nextTriggerText: String {
        guard rule.isEnabled else { return "已暂停" }
        if let snoozed = rule.snoozedUntil, snoozed > Date() {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            return "已推迟至 \(f.string(from: snoozed))"
        }
        if let next = ScheduleEngine.nextTriggerDate(for: rule, after: Date()) {
            let f = DateFormatter()
            f.dateFormat = Calendar.current.isDateInToday(next) ? "今天 HH:mm" : "MM/dd HH:mm"
            return "下次: \(f.string(from: next))"
        }
        return "无排期"
    }

    var body: some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { rule.isEnabled },
                set: { onToggle($0) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(rule.formattedTime)
                        .font(.system(.body, design: .monospaced))
                        .fontWeight(.semibold)
                    Text(rule.repeatMode.displayLabel)
                        .font(.caption2)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                        .foregroundStyle(Color.accentColor)
                }
                Text(rule.displayTitle)
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(nextTriggerText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if rule.isEnabled && !isHandledToday {
                Button(action: onSkipToday) {
                    Text("跳过今天")
                        .font(.caption2)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("今天不再触发此规则，明天自动恢复")
            }

            Button(action: onEdit) {
                Image(systemName: "pencil")
            }
            .buttonStyle(.borderless)
            .help("编辑规则")

            Button(action: onDelete) {
                Image(systemName: "trash")
                    .foregroundStyle(.red)
            }
            .buttonStyle(.borderless)
            .help("删除规则")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.primary.opacity(0.04)))
    }
}

private struct ScheduleEditorView: View {
    @ObservedObject var manager: RunningAppsManager
    let existingRule: ScheduleRule?
    let onSave: (ScheduleRule) -> Void
    let onCancel: () -> Void

    @State private var name: String = ""
    @State private var time: Date = Date()
    @State private var repeatChoice: RepeatChoice = .daily
    @State private var customDays: Set<Int> = [2, 3, 4, 5, 6]
    @State private var selectedKeys: Set<String> = []
    @State private var availableApps: [TargetAppRef] = []
    @State private var searchText: String = ""

    enum RepeatChoice: String, CaseIterable, Identifiable {
        case daily = "每天"
        case weekdays = "工作日"
        case weekends = "周末"
        case custom = "自定义"
        var id: String { rawValue }
    }

    private var filteredApps: [TargetAppRef] {
        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return availableApps
        }
        return availableApps.filter {
            $0.displayName.localizedCaseInsensitiveContains(searchText)
                || $0.toggleKey.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(existingRule == nil ? "新建定时规则" : "编辑定时规则")
                    .font(.headline)
                Spacer()
                Button("取消", action: onCancel)
                    .buttonStyle(.borderless)
            }

            HStack {
                Text("关闭时间")
                    .font(.callout)
                Spacer()
                DatePicker("", selection: $time, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .datePickerStyle(.stepperField)
            }

            Picker("重复", selection: $repeatChoice) {
                ForEach(RepeatChoice.allCases) { choice in
                    Text(choice.rawValue).tag(choice)
                }
            }
            .pickerStyle(.segmented)

            if repeatChoice == .custom {
                HStack(spacing: 4) {
                    ForEach([(2, "一"), (3, "二"), (4, "三"), (5, "四"), (6, "五"), (7, "六"), (1, "日")], id: \.0) { day, label in
                        let selected = customDays.contains(day)
                        Button(label) {
                            if selected { customDays.remove(day) } else { customDays.insert(day) }
                        }
                        .buttonStyle(.bordered)
                        .tint(selected ? .accentColor : .secondary)
                        .controlSize(.small)
                    }
                }
            }

            TextField("规则备注（可选，例如：下班关娱乐软件）", text: $name)
                .textFieldStyle(.roundedBorder)
                .font(.callout)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("选择目标应用（已选 \(selectedKeys.count) 个）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                TextField("搜索应用名称...", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)

                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(filteredApps) { app in
                            let isSelected = selectedKeys.contains(app.toggleKey)
                            Button {
                                if isSelected {
                                    selectedKeys.remove(app.toggleKey)
                                } else {
                                    selectedKeys.insert(app.toggleKey)
                                }
                            } label: {
                                HStack {
                                    Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                                    Text(app.displayName)
                                        .font(.callout)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.vertical, 3)
                                .padding(.horizontal, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(height: 130)
                .background(RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(0.03)))
            }

            HStack {
                Spacer()
                Button("保存规则") {
                    let comps = Calendar.current.dateComponents([.hour, .minute], from: time)
                    let repeatMode: ScheduleRepeat
                    switch repeatChoice {
                    case .daily: repeatMode = .daily
                    case .weekdays: repeatMode = .weekdays
                    case .weekends: repeatMode = .weekends
                    case .custom: repeatMode = .custom(Array(customDays).sorted())
                    }
                    let chosen = availableApps.filter { selectedKeys.contains($0.toggleKey) }
                    var rule = existingRule ?? ScheduleRule(
                        targetApps: chosen,
                        hour: comps.hour ?? 23,
                        minute: comps.minute ?? 0
                    )
                    rule.name = name
                    rule.targetApps = chosen
                    rule.hour = comps.hour ?? 23
                    rule.minute = comps.minute ?? 0
                    rule.repeatMode = repeatMode
                    rule.lastHandledDayKey = nil
                    rule.snoozedUntil = nil
                    rule.warnedForDayKey = nil
                    onSave(rule)
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedKeys.isEmpty)
            }
        }
        .padding(12)
        .onAppear {
            availableApps = manager.availableAppsToSchedule()
            if let existing = existingRule {
                name = existing.name
                selectedKeys = Set(existing.targetApps.map(\.toggleKey))
                time = ScheduleEngine.scheduledDate(on: Date(), hour: existing.hour, minute: existing.minute) ?? Date()
                switch existing.repeatMode {
                case .daily: repeatChoice = .daily
                case .weekdays: repeatChoice = .weekdays
                case .weekends: repeatChoice = .weekends
                case .custom(let days):
                    repeatChoice = .custom
                    customDays = Set(days)
                }
            } else {
                time = ScheduleEngine.scheduledDate(on: Date(), hour: 23, minute: 0) ?? Date()
            }
        }
    }
}
