import SwiftUI
import UIKit

struct EditScriptView: View {
    @Binding var text: String
    @Environment(\.dismiss) private var dismiss
    @State private var draftText: String

    init(text: Binding<String>) {
        _text = text
        _draftText = State(initialValue: text.wrappedValue)
    }

    var body: some View {
        NavigationStack {
            TextEditor(text: $draftText)
                .font(.system(size: 22, weight: .regular, design: .rounded))
                .scrollContentBackground(.hidden)
                .padding(16)
                .background(Color.black)
                .foregroundStyle(.white)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Отмена") {
                            dismiss()
                        }
                    }

                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Готово") {
                            text = draftText
                            dismiss()
                        }
                        .fontWeight(.semibold)
                    }

                    ToolbarItem(placement: .bottomBar) {
                        Button("Вставить из буфера") {
                            draftText = UIPasteboard.general.string ?? draftText
                        }
                    }
                }
                .navigationTitle("Текст суфлера")
                .navigationBarTitleDisplayMode(.inline)
                .background(Color.black.ignoresSafeArea())
        }
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
    }
}
