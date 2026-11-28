import SwiftUI
import UIKit

// MARK: Checker (test field with the same engine as the keyboard)

struct CheckerView: View {
    @State private var text = "i dont think their going to the the meeting tomorow, its to late"
    @State private var issues: [WritingIssue] = []
    @State private var busy = false
    @State private var rewrite: String?
    @State private var rewriteEngine = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text)
                        .frame(minHeight: 140)
                        .onChange(of: text) { _ in recheck() }
                    if let t = ToneDetector.detect(text) {
                        Text("\(t.emoji) Sounds: \(t.label)").font(.subheadline)
                    }
                    HStack {
                        scoreBadge
                        Spacer()
                        Button("Fix all") {
                            text = GrammarEngine.shared.fixAll(text, endPunctuation: true)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(issues.isEmpty)
                    }
                } header: {
                    Text("Type or paste text")
                }

                if !issues.isEmpty {
                    Section("Suggestions") {
                        ForEach(issues) { issue in
                            Button {
                                text = GrammarEngine.shared.apply(issue, to: text)
                            } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Capsule().fill(issue.kind.color).frame(width: 4)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("\(issue.kind.label) · \(issue.message)").font(.caption).foregroundColor(.secondary)
                                        HStack(spacing: 6) {
                                            Text(issue.original).strikethrough().foregroundColor(.secondary)
                                            Image(systemName: "arrow.right").font(.caption)
                                            Text(issue.replacement).bold().foregroundColor(.primary)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Section("Tone & rewrite") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(WriteAction.toneSet) { a in
                                Button { run(a) } label: { Label(a.title, systemImage: a.icon) }
                                    .buttonStyle(.bordered)
                            }
                        }
                    }
                    if busy { ProgressView("Rewriting…") }
                    if let e = error { Text(e).foregroundColor(.red).font(.footnote) }
                    if let r = rewrite {
                        Text(r).textSelection(.enabled)
                        HStack {
                            Button("Use this") { text = r; rewrite = nil }.buttonStyle(.borderedProminent)
                            Button("Copy") { UIPasteboard.general.string = r }.buttonStyle(.bordered)
                            Spacer()
                            Text(rewriteEngine).font(.caption2).foregroundColor(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Write")
            .onAppear(perform: recheck)
        }
    }

    var scoreBadge: some View {
        let n = issues.count
        return HStack(spacing: 6) {
            Image(systemName: n == 0 ? "checkmark.seal.fill" : "exclamationmark.circle.fill")
                .foregroundColor(n == 0 ? Brand.teal : (issues.first?.kind.color ?? .orange))
            Text(n == 0 ? "Looks good" : "\(n) issue\(n == 1 ? "" : "s")").font(.subheadline.bold())
        }
    }

    func recheck() {
        issues = GrammarEngine.shared.check(text, ignoreTrailingWord: false, endPunctuation: true)
    }

    func run(_ a: WriteAction) {
        busy = true
        error = nil
        rewrite = nil
        let input = text
        Task {
            do {
                let out = try await AIService.run(a, text: input, allowNetwork: true)
                await MainActor.run { rewrite = out.text; rewriteEngine = out.engine; busy = false }
            } catch {
                let msg = error.localizedDescription
                await MainActor.run { self.error = msg; busy = false }
            }
        }
    }
}

// MARK: AI Write (full screen)

struct AIWriteView: View {
    @State private var action: WriteAction = .compose
    @State private var prompt = ""
    @State private var input = ""
    @State private var output = ""
    @State private var engine = ""
    @State private var busy = false
    @State private var error: String?
    @State private var detailed = true
    @State private var sent = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Action", selection: $action) {
                        ForEach(WriteAction.aiQuick) { a in Label(a.title, systemImage: a.icon).tag(a) }
                    }
                    TextField(action == .compose ? "What should I write? e.g. a birthday message for my sister" : "Extra instructions (optional)", text: $prompt, axis: .vertical)
                        .lineLimit(2...6)
                    if action == .translate {
                        TextField("Translate to", text: Binding(get: { SharedStore.shared.translateLanguage }, set: { SharedStore.shared.translateLanguage = $0 }))
                    }
                    Toggle("Allow longer, detailed output", isOn: $detailed)
                } header: {
                    Text("Request")
                } footer: {
                    Text("Engine: \(AIService.engineSummary(allowNetwork: true)). The app has more memory than the keyboard, so long texts work best here.")
                }

                Section(action == .reply ? "Message you got" : (action == .compose ? "Context (optional)" : "Your text")) {
                    TextEditor(text: $input).frame(minHeight: 110)
                    Button {
                        if let s = UIPasteboard.general.string { input = s }
                    } label: { Label("Paste", systemImage: "doc.on.clipboard") }
                }

                Section {
                    Button {
                        go()
                    } label: {
                        HStack {
                            Image(systemName: "sparkles")
                            Text(busy ? "Writing…" : "Write with AI").bold()
                            if busy { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(busy)
                }

                if let e = error {
                    Section { Text(e).foregroundColor(.red) }
                }

                if !output.isEmpty {
                    Section {
                        Text(output).textSelection(.enabled)
                        HStack {
                            Button { UIPasteboard.general.string = output } label: { Label("Copy", systemImage: "doc.on.doc") }
                                .buttonStyle(.bordered)
                            ShareLink(item: output) { Label("Share", systemImage: "square.and.arrow.up") }
                                .buttonStyle(.bordered)
                            Button {
                                SharedStore.shared.setPendingDictation(output)
                                UIPasteboard.general.string = output
                                sent = true
                            } label: { Label("To keyboard", systemImage: "keyboard") }
                                .buttonStyle(.borderedProminent)
                        }
                        if sent { Text("Ready. Go back to your app — the keyboard inserts it when it opens (or tap Paste dictation).").font(.footnote).foregroundColor(.secondary) }
                    } header: {
                        Text("Result")
                    } footer: {
                        Text(engine)
                    }
                }
            }
            .navigationTitle("AI Write")
        }
    }

    func go() {
        error = nil
        sent = false
        if action == .compose && prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            error = "Type what you want written."
            return
        }
        if action.needsText && input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            error = "Add your text first."
            return
        }
        busy = true
        let a = action, p = prompt, t = input, long = detailed
        Task {
            do {
                let out = try await AIService.run(a, text: t, prompt: p, allowNetwork: true, long: long)
                await MainActor.run { output = out.text; engine = out.engine; busy = false }
            } catch {
                let msg = error.localizedDescription
                await MainActor.run { self.error = msg; busy = false }
            }
        }
    }
}
