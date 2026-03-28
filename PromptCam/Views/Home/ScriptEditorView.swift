import SwiftUI

struct ScriptEditorView: View {
    @EnvironmentObject var storage: StorageService
    @Environment(\.dismiss) private var dismiss
    
    @State var script: Script
    let isNew: Bool
    @State private var content: String
    @FocusState private var isFocused: Bool
    
    init(script: Script, isNew: Bool) {
        self._script = State(initialValue: script)
        self.isNew = isNew
        self._content = State(initialValue: script.content)
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                Color.bgPrimary.ignoresSafeArea()
                
                VStack(spacing: 0) {
                    // Char count
                    HStack {
                        Spacer()
                        Text("\(content.count) 字")
                            .font(.system(size: 13))
                            .foregroundColor(.textTertiary)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    
                    // Text Editor
                    TextEditor(text: $content)
                        .focused($isFocused)
                        .font(.system(size: 17))
                        .foregroundColor(.textPrimary)
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                }
            }
            .navigationTitle(isNew ? "新建台词" : "编辑台词")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.bgPrimary, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") {
                        dismiss()
                    }
                    .foregroundColor(.textSecondary)
                }
                
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        saveScript()
                    }
                    .foregroundColor(.brandBlue)
                    .font(.system(size: 16, weight: .semibold))
                }
            }
            .onAppear {
                isFocused = true
            }
        }
    }
    
    private func saveScript() {
        if isNew {
            var newScript = script
            newScript = Script(
                id: script.id,
                title: String(content.prefix(20)),
                content: content,
                createdAt: Date(),
                updatedAt: Date()
            )
            storage.addScript(newScript)
        } else {
            let updated = Script(
                id: script.id,
                title: String(content.prefix(20)),
                content: content,
                createdAt: script.createdAt,
                updatedAt: Date()
            )
            storage.updateScript(updated)
        }
        dismiss()
    }
}
