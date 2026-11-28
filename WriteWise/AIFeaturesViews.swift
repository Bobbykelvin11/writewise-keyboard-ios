import SwiftUI
import UIKit

// MARK: Feature Order (drag to reorder the keyboard's AI tools)

struct FeatureOrderScreen: View {
    @Environment(\.dismiss) private var dismiss
    @State private var order = SharedStore.shared.toolOrder

    var body: some View {
        FeatureOrderList(order: $order)
            .navigationTitle("Feature Order")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        SharedStore.shared.toolOrder = order
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .tint(Brand.accent)
                }
            }
    }
}

struct TextPrefsScreen: View {
    @State private var prefs = SharedStore.shared.textPrefs
    @State private var replyStyles = SharedStore.shared.replyStyleIDs

    var body: some View {
        ScrollView {
            TextPrefsForm(prefs: $prefs, replyStyles: $replyStyles).padding()
            Text("Used by Write and Reply in the keyboard's AI panel. If it doesn't reach the keyboard (free Apple ID sideloads can't share settings), set it from Text Preferences or hold the W badge in the keyboard.")
                .font(.footnote).foregroundColor(.secondary).padding(.horizontal)
        }
        .navigationTitle("Text Preferences")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: prefs) { p in SharedStore.shared.textPrefs = p }
        .onChange(of: replyStyles) { v in SharedStore.shared.replyStyleIDs = v }
    }
}

// MARK: In-app Features home cards

struct InAppFeatureCard: View {
    let title: String
    let subtitle: String
    let icon: String
    let colors: [Color]

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.22)).frame(width: 54, height: 54)
                Image(systemName: icon).font(.system(size: 26, weight: .semibold)).foregroundColor(.white)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.title3.bold()).foregroundColor(.white)
                Text(subtitle).font(.subheadline).foregroundColor(.white.opacity(0.9))
            }
            Spacer()
            Image(systemName: "chevron.right").font(.headline).foregroundColor(.white.opacity(0.85))
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 92)
        .background(
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        )
        .shadow(color: colors.last!.opacity(0.3), radius: 8, y: 4)
    }

    static let green = [Color(red: 0.13, green: 0.85, blue: 0.55), Color(red: 0.04, green: 0.62, blue: 0.42)]
    static let blue = [Color(red: 0.33, green: 0.62, blue: 1.0), Color(red: 0.16, green: 0.36, blue: 0.92)]
}

/// Copy + Share buttons for a piece of generated text.
struct CopyShareRow: View {
    let text: String
    @State private var copied = false

    var body: some View {
        HStack(spacing: 10) {
            Button {
                UIPasteboard.general.string = text
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
            } label: {
                Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
            }
            ShareLink(item: text) { Label("Share", systemImage: "square.and.arrow.up") }
        }
        .font(.footnote.weight(.semibold))
        .buttonStyle(.bordered)
        .tint(Brand.accent)
    }
}

// MARK: Ask AI (chat)

struct AskAIChatView: View {
    struct Msg: Identifiable, Equatable {
        let id = UUID()
        let mine: Bool
        let text: String
        var engine = ""
    }

    @State private var msgs: [Msg] = []
    @State private var input = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if msgs.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "note.text").font(.system(size: 40)).foregroundColor(Brand.accent)
                                Text("Ask something to WriteWise").font(.headline)
                                Text("Ideas, answers, captions, explanations… Copy or share any answer.")
                                    .font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center)
                                Text("Engine: \(AIService.engineSummary(allowNetwork: true))").font(.caption.weight(.semibold)).foregroundColor(Brand.accent)
                            }
                            .frame(maxWidth: .infinity).padding(.top, 60)
                        }
                        ForEach(msgs) { m in bubble(m).id(m.id) }
                        if busy { ProgressView().padding(.leading, 8).id("busy") }
                        if let e = error { Text(e).font(.footnote).foregroundColor(.red) }
                    }
                    .padding()
                }
                .onChange(of: msgs) { _ in
                    if let l = msgs.last { withAnimation { proxy.scrollTo(l.id, anchor: .bottom) } }
                }
            }
            Divider()
            HStack(spacing: 8) {
                TextField("Ask anything…", text: $input, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($focused)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 20).fill(Color(.secondarySystemBackground)))
                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 32)).foregroundColor(Brand.accent)
                }
                .disabled(busy || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(10)
        }
        .navigationTitle("Ask AI")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !msgs.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button("Clear") { msgs = []; error = nil }
                }
            }
        }
    }

    @ViewBuilder func bubble(_ m: Msg) -> some View {
        if m.mine {
            HStack {
                Spacer(minLength: 40)
                Text(m.text).padding(10).foregroundColor(.white)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Brand.accent))
                    .textSelection(.enabled)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text(m.text).padding(10)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
                    .textSelection(.enabled)
                HStack {
                    CopyShareRow(text: m.text)
                    Spacer()
                    Text(m.engine).font(.caption2).foregroundColor(.secondary).lineLimit(1)
                }
            }
            .padding(.trailing, 30)
        }
    }

    private func send() {
        let q = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !busy else { return }
        // the last few turns give the AI context for follow-ups
        let context = msgs.suffix(6).map { ($0.mine ? "Me: " : "WriteWise: ") + $0.text }.joined(separator: "\n")
        msgs.append(Msg(mine: true, text: q))
        input = ""
        error = nil
        busy = true
        Task {
            do {
                let out = try await AIService.runTask(.ask(question: q, context: String(context.suffix(3000))), allowNetwork: true)
                await MainActor.run {
                    msgs.append(Msg(mine: false, text: out.text, engine: out.engine))
                    busy = false
                }
            } catch {
                let e = error.localizedDescription
                await MainActor.run { self.error = e; busy = false }
            }
        }
    }
}

// MARK: Email Writer

struct EmailWriterView: View {
    @State private var replyMode = false
    @State private var about = ""
    @State private var original = ""
    @State private var prefs: TextPrefs = {
        var p = SharedStore.shared.textPrefs
        p.type = .email
        if p.length == .short { p.length = .medium }
        return p
    }()
    @State private var result = ""
    @State private var engine = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    WriteReplyPill(isReply: $replyMode)
                    Spacer()
                }
                if replyMode {
                    field("Email you got", text: $original, placeholder: "Paste the email you're replying to")
                    HStack {
                        Spacer()
                        Button {
                            if let s = UIPasteboard.general.string { original = s }
                        } label: { Label("Paste", systemImage: "doc.on.clipboard") }
                            .font(.footnote.weight(.semibold)).tint(Brand.accent)
                    }
                    field("What to say (optional)", text: $about, placeholder: "e.g. accept, and ask to move it to 3pm")
                } else {
                    field("Write me an Email about…", text: $about, placeholder: "e.g. ask my manager for Friday off for a family event")
                }
                TextPrefsForm(prefs: $prefs, showType: false)
                Button(action: generate) {
                    HStack {
                        if busy { ProgressView().tint(.white) } else { Image(systemName: "envelope.fill") }
                        Text(busy ? "Writing…" : (replyMode ? "Write Reply" : "Write Email")).bold()
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 13)
                    .background(RoundedRectangle(cornerRadius: 14).fill(LinearGradient(colors: InAppFeatureCard.blue, startPoint: .leading, endPoint: .trailing)))
                    .foregroundColor(.white)
                }
                .disabled(busy)
                if let e = error { Text(e).font(.footnote).foregroundColor(.red) }
                if !result.isEmpty {
                    Text("Your email (tap to edit)").font(.subheadline.weight(.semibold)).foregroundColor(.secondary)
                    TextEditor(text: $result)
                        .frame(minHeight: 260)
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
                    HStack {
                        CopyShareRow(text: result)
                        Spacer()
                        Text(engine).font(.caption2).foregroundColor(.secondary).lineLimit(2)
                    }
                }
            }
            .padding()
        }
        .navigationTitle("Email Writer")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
    }

    func field(_ title: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundColor(.secondary)
            TextField(placeholder, text: text, axis: .vertical)
                .lineLimit(2...8)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
        }
    }

    private func generate() {
        let a = about.trimmingCharacters(in: .whitespacesAndNewlines)
        let o = original.trimmingCharacters(in: .whitespacesAndNewlines)
        if replyMode && o.isEmpty { error = "Paste the email you're replying to."; return }
        if !replyMode && a.isEmpty { error = "Say what the email is about."; return }
        var p = prefs
        p.type = .email
        let task: AITask = replyMode ? .reply(message: String(o.suffix(4000)), prefs: p, instruction: a) : .write(prompt: a, prefs: p)
        error = nil
        busy = true
        Task {
            do {
                let out = try await AIService.runTask(task, allowNetwork: true)
                await MainActor.run { result = out.text; engine = out.engine; busy = false }
            } catch {
                let e = error.localizedDescription
                await MainActor.run { self.error = e; busy = false }
            }
        }
    }
}
