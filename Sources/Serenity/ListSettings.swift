import SerenityCore
import SwiftUI
import UniformTypeIdentifiers

struct ListSettings: View {
    @Bindable var model: AppModel
    @State private var selection: UUID?
    @State private var isImporting = false
    @State private var isConfirming = false
    @State private var isRemoving = false
    @AppStorage("listSidebarWidth") private var sidebarWidth = 176.0
    @State private var dragStart: Double?
    private let sidebarRange = 140.0...200.0

    private var selected: Binding<BlockList>? {
        $model.config.lists.first { $0.id == (selection ?? model.config.lists.first?.id) }
    }

    private var removalMessage: String {
        guard let list = selected?.wrappedValue, let next = model.config.lists.first(where: { $0.id != list.id }) else { return "" }
        let isUsed = model.config.defaultListID == list.id || model.config.schedules.contains { $0.listID == list.id }
        let effect = next.mode == .block ? ", a block list, so they will be less strict" : ", an allow list, so they will be much stricter"
        return "Schedules and quick focus that use it switch to “\(next.name)”\(isUsed && next.mode != list.mode ? effect : "")."
    }

    var body: some View {
        VStack(spacing: 0) {
            // A list that touches the title bar extends under it, and that part lights up on hover. The lock bar also separates them.
            if !model.isLocked { Divider() }
            content
        }
    }

    private var content: some View {
        HStack(spacing: 0) {
            List(model.config.lists, selection: Binding { selection ?? model.config.lists.first?.id } set: { selection = $0 }) { list in
                Label(list.name, systemImage: list.mode == .block ? "nosign" : "checkmark.circle")
                    .badge(model.drafts[list.id] == nil ? nil : Text("Edited"))
            }
            .listStyle(.sidebar)
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Button("Add List", systemImage: "plus") { selection = model.addList() }
                    Button("Remove List", systemImage: "minus") { isRemoving = true }
                        .disabled(model.config.lists.count < 2)
                        .confirmationDialog("Remove “\(selected?.wrappedValue.name ?? "")”?", isPresented: $isRemoving) {
                            Button("Remove", role: .destructive) {
                                if let id = selected?.wrappedValue.id {
                                    selection = nil
                                    model.removeList(id)
                                }
                            }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text(removalMessage)
                        }
                    Spacer()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .tint(nil)
                .padding(Layout.bar)
                .disabled(model.isLocked)
            }
            .frame(width: sidebarWidth.clamped(to: sidebarRange))
            Divider()
                .overlay {
                    Color.clear
                        .frame(width: 9)
                        .contentShape(.rect)
                        .pointerStyle(.columnResize)
                        .gesture(DragGesture(coordinateSpace: .global).onChanged { drag in
                            let start = dragStart ?? sidebarWidth
                            dragStart = start
                            sidebarWidth = (start + drag.translation.width).clamped(to: sidebarRange)
                        }.onEnded { _ in dragStart = nil })
                }
            if let selected {
                editor(for: selected)
            }
        }
    }

    private func editor(for list: Binding<BlockList>) -> some View {
        let id = list.wrappedValue.id
        let draft = Binding { model.draft(id) } set: { model.setDraft($0, for: id) }
        let isEdited = model.drafts[id] != nil
        return VStack(alignment: .leading, spacing: 10) {
            TextField("List name", text: draft.name)
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .disabled(model.isLocked)
            ModePicker(mode: draft.mode)
                .disabled(model.isLocked)

            RuleEditor(text: draft.text, isEditable: !model.isLocked)
                .id(id)
                .clipShape(.rect(cornerRadius: 6))
                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.separator) }

            VStack(alignment: .leading, spacing: 2) {
                Text(draft.wrappedValue.mode == .block
                    ? "One site per line. Start a line with + to allow something anyway, such as a YouTube channel."
                    : "One site or YouTube channel per line. Everything else is blocked.")
                Text(isEdited ? "Edited. Nothing changes until you save." : model.summary(of: id))
            }
            .hint()
            HStack {
                Button("Import…") { isImporting = true }
                    .tint(nil)
                Spacer()
                Button("Revert") { model.setDraft(nil, for: id) }
                    .tint(nil)
                    .disabled(!isEdited)
                Button("Save") {
                    if model.isBlocking(with: id) { isConfirming = true } else { model.save(id) }
                }
                .keyboardShortcut("s")
                .buttonStyle(.borderedProminent)
                .disabled(!isEdited)
            }
            .disabled(model.isLocked)
        }
        .confirmationDialog("“\(list.wrappedValue.name)” is blocking right now", isPresented: $isConfirming) {
            Button("Save and Apply Now") { model.save(id) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The new rules apply to your open tabs at once.")
        }
        .padding(Layout.margin)
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.plainText], allowsMultipleSelection: true) { result in
            guard let urls = try? result.get() else { return }
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let text = try? String(contentsOf: url, encoding: .utf8) { model.append(text, toDraftOf: id) }
            }
        }
    }
}
