import SwiftUI

/// The saved texts, searched and pasted like the clipboard history.
struct SnippetsPage: View {
    @Bindable var model: NotchModel
    let controller: NotchController
    @FocusState private var isSearching: Bool

    var body: some View {
        let snippets = model.snippets
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.white.opacity(0.6))
                TextField("Pretraži tekstove", text: $model.query)
                    .textFieldStyle(.plain)
                    .focused($isSearching)
                Button("Novi") { controller.edit(Snippet(title: "", text: ""), isNew: true) }
                    .buttonStyle(NotchButtonStyle())
            }
            .font(.system(size: 13))
            .padding(.horizontal, 10)
            .frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.11)))

            if SnippetStore.shared.isMemoryOnly {
                NoticeRow(text: "Keychain nije dostupan, pa se tekstovi gube kad zatvoriš aplikaciju.")
            }
            if snippets.isEmpty {
                Text(model.query.isEmpty ? "Još nema gotovih tekstova." : "Nema rezultata.")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(snippets.enumerated()), id: \.element.id) { index, snippet in
                                SnippetRow(snippet: snippet, number: index + 1, isSelected: index == model.clipIndex, controller: controller)
                                    .id(snippet.id)
                            }
                        }
                    }
                    .frame(height: min(CGFloat(snippets.count) * 46, 260))
                    .onChange(of: model.clipIndex) { _, index in
                        if snippets.indices.contains(index) { proxy.scrollTo(snippets[index].id) }
                    }
                }
                Text("Enter lepi   ⌘1 do ⌘9 lepi po broju")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .onAppear { isSearching = true }
    }
}

private struct SnippetRow: View {
    let snippet: Snippet
    let number: Int
    let isSelected: Bool
    let controller: NotchController
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(snippet.name).font(.system(size: 13)).lineLimit(1)
                Text(snippet.text.replacingOccurrences(of: "\n", with: " "))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if isHovering {
                Button { controller.edit(snippet, isNew: false) } label: { Image(systemName: "pencil") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Izmeni")
            } else if number <= 9 {
                Text("⌘\(number)")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 44)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.75) : Color.white.opacity(isHovering ? 0.12 : 0))
        )
        .contentShape(Rectangle())
        .onTapGesture { controller.use(snippet) }
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

struct SnippetEditorPage: View {
    @Bindable var model: NotchModel
    let controller: NotchController
    @FocusState private var isNaming: Bool

    var body: some View {
        let isEmpty = model.draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        VStack(alignment: .leading, spacing: 8) {
            TextField("Naziv", text: $model.draft.title)
                .textFieldStyle(.plain)
                .focused($isNaming)
                .padding(.horizontal, 10)
                .frame(height: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.11)))
            TextEditor(text: $model.draft.text)
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(height: 170)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.11)))
                .accessibilityLabel("Tekst")
            HStack(spacing: 8) {
                Button("Sačuvaj") { controller.saveDraft() }
                    .disabled(isEmpty)
                Spacer(minLength: 0)
                if !model.isNewDraft {
                    Button("Obriši tekst") { controller.removeDraft() }
                }
            }
            .buttonStyle(NotchButtonStyle())
        }
        .font(.system(size: 13))
        .onAppear { isNaming = true }
    }
}
