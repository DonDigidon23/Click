import SwiftUI

struct ScenarioCreator: View {
    var create: (String, ScenarioIcon, ScenarioTemplate) -> Void
    @ViewState private var selectedID = ScenarioTemplate.catalog.first?.id ?? ""
    @ViewState private var name = ScenarioTemplate.catalog.first?.title ?? ""
    @ViewState private var icon = ScenarioTemplate.catalog.first?.icon ?? ScenarioIcon.list
    @Environment(\.dismiss) private var dismiss

    private var selected: ScenarioTemplate? { ScenarioTemplate.catalog.first { $0.id == selectedID } }
    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Новый сценарий").font(.title2.bold())
                Spacer()
                Button("Отмена") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(24)
            Divider()
            HStack(alignment: .top, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Шаблоны").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            .padding(.horizontal, 10).padding(.bottom, 5)
                        ForEach(ScenarioTemplate.catalog) { template in
                            Button { select(template) } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: template.icon.symbol).frame(width: 19)
                                    Text(template.title).multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                }
                                .font(.system(size: 13, weight: selectedID == template.id ? .semibold : .regular))
                                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                                .background(selectedID == template.id ? accent.opacity(0.13) : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 7))
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }.padding(13)
                }.frame(width: 210, height: 330)
                Divider()
                VStack(alignment: .leading, spacing: 19) {
                    if let selected {
                        Text(selected.title).font(.headline)
                        Text(selected.detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Название").font(.subheadline.weight(.medium))
                        TextField("Название сценария", text: $name).textFieldStyle(.roundedBorder)
                    }
                    ScenarioIconPicker(selection: $icon)
                    Spacer(minLength: 0)
                }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                Spacer()
                Button("Создать сценарий") {
                    guard let selected else { return }
                    create(trimmedName, icon, selected)
                    dismiss()
                }
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                .disabled(trimmedName.isEmpty || selected == nil)
            }.padding(18)
        }.frame(width: 660)
    }

    private func select(_ template: ScenarioTemplate) {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name == selected?.title {
            name = template.title
        }
        selectedID = template.id
        icon = template.icon
    }
}

struct ScenarioDetailsEditor: View {
    @ViewState private var name: String
    @ViewState private var icon: ScenarioIcon
    var save: (String, ScenarioIcon) -> Void
    @Environment(\.dismiss) private var dismiss

    init(scenario: Scenario, save: @escaping (String, ScenarioIcon) -> Void) {
        _name = State(initialValue: scenario.name)
        _icon = State(initialValue: scenario.displayIcon)
        self.save = save
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Название и значок").font(.title2.bold())
            TextField("Название сценария", text: $name).textFieldStyle(.roundedBorder)
            ScenarioIconPicker(selection: $icon)
            HStack {
                Spacer()
                Button("Отмена") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Сохранить") {
                    save(name.trimmingCharacters(in: .whitespacesAndNewlines), icon)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(width: 400)
    }
}

private struct ScenarioIconPicker: View {
    @Binding var selection: ScenarioIcon

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Значок").font(.subheadline.weight(.medium))
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(38), spacing: 7), count: 6), alignment: .leading, spacing: 7) {
                ForEach(ScenarioIcon.allCases) { icon in
                    Button { selection = icon } label: {
                        Image(systemName: icon.symbol).font(.system(size: 16))
                            .frame(width: 36, height: 34)
                            .foregroundStyle(selection == icon ? accent : Color.primary)
                            .background(selection == icon ? accent.opacity(0.15) : Color.primary.opacity(0.045),
                                        in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain).help(icon.title).accessibilityLabel(icon.title)
                    .accessibilityAddTraits(selection == icon ? .isSelected : [])
                }
            }
        }
    }
}
