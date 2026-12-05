import SwiftUI
import UIKit

struct ChatMessage: Identifiable, Codable, Equatable {
    var id = UUID()
    var role: String          // "user" or "assistant"
    var text: String
}

final class ChatStore: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var busy = false
    @Published var error: String?
    @Published var engine = ""

    init() {
        if let d = UserDefaults.standard.data(forKey: "aiChat"),
           let a = try? JSONDecoder().decode([ChatMessage].self, from: d) { messages = a }
    }
    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(Array(messages.suffix(60))), forKey: "aiChat") }

    func send(_ raw: String) {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !busy else { return }
        messages.append(ChatMessage(role: "user", text: t))
        save()
        busy = true
        error = nil
        let turns = messages.map { (role: $0.role, text: $0.text) }
        Task {
            do {
                let out = try await AIService.chatReply(turns, allowNetwork: true)
                await MainActor.run {
                    self.messages.append(ChatMessage(role: "assistant", text: out.text))
                    self.engine = out.engine
                    self.busy = false
                    self.save()
                }
            } catch {
                let msg = error.localizedDescription
                await MainActor.run { self.error = msg; self.busy = false }
            }
        }
    }
    func clear() { messages = []; error = nil; save() }
}

struct ChatView: View {
    @StateObject private var chat = ChatStore()
    @State private var input = ""
    @State private var showChecker = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            if chat.messages.isEmpty {
                                Text("Ask anything: draft a message, explain something, plan your day. Answers are in clear standard English.")
                                    .font(.subheadline).foregroundColor(.secondary).padding(.top, 20)
                            }
                            ForEach(chat.messages) { m in bubble(m).id(m.id) }
                            if chat.busy { ProgressView().padding(.leading, 8).id("busy") }
                            if let e = chat.error { Text(e).font(.footnote).foregroundColor(.red) }
                        }
                        .padding()
                    }
                    .onChange(of: chat.messages.count) { _ in
                        if let last = chat.messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                    }
                }
                Divider()
                HStack(spacing: 8) {
                    TextField("Message WriteWise AI", text: $input, axis: .vertical)
                        .lineLimit(1...5)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 18).fill(Color(.secondarySystemBackground)))
                    Button {
                        chat.send(input)
                        input = ""
                    } label: {
                        Image(systemName: "arrow.up.circle.fill").font(.system(size: 32)).foregroundColor(Brand.accent)
                    }
                    .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || chat.busy)
                }
                .padding(10)
            }
            .navigationTitle("AI Chat")
            .sheet(isPresented: $showChecker) { CheckerView() }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { showChecker = true } label: { Label("Grammar", systemImage: "checkmark.seal") }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Clear") { chat.clear() }.disabled(chat.messages.isEmpty)
                }
            }
        }
    }

    @ViewBuilder func bubble(_ m: ChatMessage) -> some View {
        let mine = m.role == "user"
        HStack {
            if mine { Spacer(minLength: 40) }
            Text(m.text)
                .textSelection(.enabled)
                .padding(10)
                .foregroundColor(mine ? .white : .primary)
                .background(RoundedRectangle(cornerRadius: 16).fill(mine ? Brand.accent : Color(.secondarySystemBackground)))
                .contextMenu { Button("Copy") { UIPasteboard.general.string = m.text } }
            if !mine { Spacer(minLength: 40) }
        }
    }
}
