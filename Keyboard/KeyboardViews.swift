import SwiftUI

struct Palette {
    let dark: Bool
    var background: Color { dark ? Color(white: 0.11) : Color(red: 0.82, green: 0.84, blue: 0.87) }
    var key: Color { dark ? Color(white: 0.38) : .white }
    var special: Color { dark ? Color(white: 0.24) : Color(red: 0.67, green: 0.70, blue: 0.75) }
    var pressed: Color { dark ? Color(white: 0.55) : Color(white: 0.85) }
    var text: Color { dark ? .white : .black }
    var subtle: Color { dark ? Color(white: 0.65) : Color(white: 0.38) }
    var card: Color { dark ? Color(white: 0.20) : Color.white.opacity(0.9) }
    var shadow: Color { dark ? .black.opacity(0.5) : Color(white: 0.45).opacity(0.5) }
}

// MARK: Root

struct KeyboardRootView: View {
    @ObservedObject var model: KeyboardModel

    var body: some View {
        let pal = Palette(dark: model.isDark)
        VStack(spacing: 0) {
            ToolbarView(model: model, pal: pal)
                .frame(height: 46)
            Group {
                switch model.panel {
                case .none:
                    KeysView(model: model, pal: pal)
                case .issues:
                    IssuesPanel(model: model, pal: pal)
                case .assistant:
                    if model.promptFocused {
                        VStack(spacing: 0) {
                            PromptBar(model: model, pal: pal).frame(height: 50)
                            KeysView(model: model, pal: pal)
                        }
                    } else {
                        AssistantPanel(model: model, pal: pal)
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(pal.background)
        .environment(\.colorScheme, model.isDark ? .dark : .light)
    }
}

// MARK: Toolbar

struct ToolbarView: View {
    @ObservedObject var model: KeyboardModel
    let pal: Palette

    var worstColor: Color {
        if model.issues.contains(where: { $0.kind == .spelling }) { return WritingIssue.Kind.spelling.color }
        if model.issues.contains(where: { $0.kind == .grammar }) { return WritingIssue.Kind.grammar.color }
        return model.issues.first?.kind.color ?? Brand.teal
    }

    var body: some View {
        HStack(spacing: 6) {
            Button(action: model.toggleIssues) {
                ZStack(alignment: .topTrailing) {
                    Circle().fill(Brand.accent).frame(width: 34, height: 34)
                        .overlay(Text("W").font(.system(size: 17, weight: .heavy, design: .rounded)).foregroundColor(.white))
                    if model.issues.isEmpty {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(Brand.teal)
                            .background(Circle().fill(pal.background))
                            .offset(x: 4, y: -3)
                    } else {
                        Text("\(model.issues.count)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(worstColor))
                            .overlay(Capsule().stroke(pal.background, lineWidth: 1.5))
                            .offset(x: 6, y: -4)
                    }
                }
            }
            .buttonStyle(.plain)

            center
                .frame(maxWidth: .infinity)

            ToolIcon(system: "wand.and.stars", active: model.panel == .assistant && model.tab == .rewrite, pal: pal) {
                model.openAssistant(.rewrite)
            }
            ToolIcon(system: "sparkles", active: model.panel == .assistant && model.tab == .ai, pal: pal) {
                model.openAssistant(.ai)
            }
            ToolIcon(system: model.listening ? "stop.circle.fill" : "mic.fill", active: model.listening, pal: pal, tint: model.listening ? .red : nil) {
                model.micTapped()
            }
        }
        .padding(.horizontal, 6)
    }

    @ViewBuilder var center: some View {
        if model.listening {
            HStack(spacing: 6) {
                Circle().fill(Color.red).frame(width: 8, height: 8)
                Text(model.liveTranscript.isEmpty ? "Listening…" : model.liveTranscript)
                    .font(.system(size: 14)).foregroundColor(pal.text).lineLimit(1).truncationMode(.head)
            }
        } else if let t = model.toast {
            Text(t).font(.system(size: 13, weight: .medium)).foregroundColor(pal.text).lineLimit(2).multilineTextAlignment(.center)
        } else if model.pasteChip {
            Button(action: model.pasteDictation) {
                Label("Paste dictation", systemImage: "doc.on.clipboard")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Capsule().fill(Brand.accent)).foregroundColor(.white)
            }.buttonStyle(.plain)
        } else if !model.issues.isEmpty && model.panel == .none {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(model.issues.prefix(8)) { issue in
                        IssueCard(issue: issue, pal: pal) { model.apply(issue) }
                    }
                }
            }
        } else {
            HStack(spacing: 0) {
                ForEach(Array(model.predictions.enumerated()), id: \.offset) { idx, w in
                    if idx > 0 { Rectangle().fill(pal.subtle.opacity(0.35)).frame(width: 1, height: 22) }
                    Button { model.choosePrediction(w) } label: {
                        Text(w).font(.system(size: 16)).foregroundColor(pal.text).lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}

struct ToolIcon: View {
    let system: String
    let active: Bool
    let pal: Palette
    var tint: Color? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(tint ?? (active ? .white : Brand.accent))
                .frame(width: 34, height: 34)
                .background(Circle().fill(active ? Brand.accent : pal.card))
        }
        .buttonStyle(.plain)
    }
}

struct IssueCard: View {
    let issue: WritingIssue
    let pal: Palette
    let action: () -> Void

    func show(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespaces).isEmpty ? String(repeating: "·", count: max(1, s.count)) : s
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                HStack(spacing: 4) {
                    Text(show(issue.original)).strikethrough().foregroundColor(pal.subtle).lineLimit(1)
                    Image(systemName: "arrow.right").font(.system(size: 9, weight: .bold)).foregroundColor(pal.subtle)
                    Text(show(issue.replacement)).fontWeight(.semibold).foregroundColor(pal.text).lineLimit(1)
                }
                .font(.system(size: 14))
                Capsule().fill(issue.kind.color).frame(height: 3)
            }
            .padding(.horizontal, 8).padding(.top, 5).padding(.bottom, 3)
            .background(RoundedRectangle(cornerRadius: 9).fill(pal.card))
        }
        .buttonStyle(.plain)
    }
}

// MARK: Keys

struct KeyCap<Label: View>: View {
    let bg: Color
    let pressedBG: Color
    let shadow: Color
    let action: () -> Void
    let label: Label
    @State private var pressed = false

    init(bg: Color, pressedBG: Color, shadow: Color, action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.bg = bg
        self.pressedBG = pressedBG
        self.shadow = shadow
        self.action = action
        self.label = label()
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .fill(pressed ? pressedBG : bg)
                .shadow(color: shadow, radius: 0, x: 0, y: 1)
            label
        }
        .padding(.horizontal, 3)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in if !pressed { pressed = true } }
                .onEnded { _ in
                    pressed = false
                    action()
                }
        )
    }
}

struct RepeatKey: View {
    let pal: Palette
    let action: () -> Void
    @State private var pressed = false
    @State private var timer: Timer?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .fill(pressed ? pal.key : pal.special)
                .shadow(color: pal.shadow, radius: 0, x: 0, y: 1)
            Image(systemName: pressed ? "delete.left.fill" : "delete.left")
                .font(.system(size: 19, weight: .regular))
                .foregroundColor(pal.text)
        }
        .padding(.horizontal, 3)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !pressed else { return }
                    pressed = true
                    action()
                    timer?.invalidate()
                    timer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { _ in
                        guard pressed else { return }
                        timer = Timer.scheduledTimer(withTimeInterval: 0.07, repeats: true) { _ in action() }
                    }
                }
                .onEnded { _ in
                    pressed = false
                    timer?.invalidate()
                    timer = nil
                }
        )
    }
}

struct KeysView: View {
    @ObservedObject var model: KeyboardModel
    let pal: Palette

    let lettersRows: [[String]] = [
        ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
        ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
        ["z", "x", "c", "v", "b", "n", "m"],
    ]
    let numberRows: [[String]] = [
        ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
        ["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""],
        [".", ",", "?", "!", "'"],
    ]
    let symbolRows: [[String]] = [
        ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="],
        ["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"],
        [".", ",", "?", "!", "'"],
    ]

    var rows: [[String]] {
        switch model.page {
        case .letters: return lettersRows
        case .numbers: return numberRows
        case .symbols: return symbolRows
        }
    }

    var body: some View {
        GeometryReader { geo in
            let unit = (geo.size.width - 6) / 10
            let rowH: CGFloat = 54
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(rows[0], id: \.self) { k in charKey(k).frame(width: unit, height: rowH) }
                }
                HStack(spacing: 0) {
                    ForEach(rows[1], id: \.self) { k in charKey(k).frame(width: unit, height: rowH) }
                }
                HStack(spacing: 0) {
                    if model.page == .letters {
                        shiftKey.frame(width: unit * 1.4, height: rowH)
                    } else {
                        textKey(model.page == .numbers ? "#+=" : "123", action: model.toggleSymbols)
                            .frame(width: unit * 1.4, height: rowH)
                    }
                    Spacer(minLength: 0)
                    ForEach(rows[2], id: \.self) { k in
                        charKey(k).frame(width: model.page == .letters ? unit : unit * 1.4, height: rowH)
                    }
                    Spacer(minLength: 0)
                    RepeatKey(pal: pal) { model.backspace() }
                        .frame(width: unit * 1.4, height: rowH)
                }
                HStack(spacing: 0) {
                    textKey(model.page == .letters ? "123" : "ABC", action: model.togglePage)
                        .frame(width: unit * 1.25, height: rowH)
                    if model.showGlobe {
                        KeyCap(bg: pal.special, pressedBG: pal.key, shadow: pal.shadow, action: model.nextKeyboard) {
                            Image(systemName: "globe").font(.system(size: 18)).foregroundColor(pal.text)
                        }
                        .frame(width: unit * 1.1, height: rowH)
                    }
                    KeyCap(bg: pal.key, pressedBG: pal.pressed, shadow: pal.shadow, action: model.space) {
                        Text("space").font(.system(size: 16)).foregroundColor(pal.text)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: rowH)
                    .simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in model.learnTrailingWord() })
                    KeyCap(bg: model.returnLabel == "return" ? pal.special : Brand.accent, pressedBG: pal.key, shadow: pal.shadow, action: model.returnKey) {
                        Text(model.promptFocused ? "write" : model.returnLabel)
                            .font(.system(size: 16, weight: model.returnLabel == "return" ? .regular : .semibold))
                            .foregroundColor(model.returnLabel == "return" && !model.promptFocused ? pal.text : .white)
                    }
                    .frame(width: unit * 2.2, height: rowH)
                }
            }
            .padding(.horizontal, 3)
            .padding(.top, 2)
        }
    }

    func label(_ k: String) -> String {
        (model.page == .letters && model.shift != .off) ? k.uppercased() : k
    }

    func charKey(_ k: String) -> some View {
        let l = label(k)
        return KeyCap(bg: pal.key, pressedBG: pal.pressed, shadow: pal.shadow, action: { model.tapKey(l) }) {
            Text(l).font(.system(size: 23)).foregroundColor(pal.text)
        }
    }

    func textKey(_ t: String, action: @escaping () -> Void) -> some View {
        KeyCap(bg: pal.special, pressedBG: pal.key, shadow: pal.shadow, action: action) {
            Text(t).font(.system(size: 16)).foregroundColor(pal.text)
        }
    }

    var shiftKey: some View {
        let icon: String
        switch model.shift {
        case .off: icon = "shift"
        case .on: icon = "shift.fill"
        case .locked: icon = "capslock.fill"
        }
        return KeyCap(bg: model.shift == .off ? pal.special : pal.key, pressedBG: pal.pressed, shadow: pal.shadow, action: model.tapShift) {
            Image(systemName: icon).font(.system(size: 18)).foregroundColor(pal.text)
        }
    }
}

// MARK: Issues panel

struct IssuesPanel: View {
    @ObservedObject var model: KeyboardModel
    let pal: Palette

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(model.issues.isEmpty ? "All clear" : "\(model.issues.count) suggestion\(model.issues.count == 1 ? "" : "s")")
                    .font(.system(size: 15, weight: .bold)).foregroundColor(pal.text)
                Spacer()
                if !model.issues.isEmpty {
                    Button(action: model.fixAllIssues) {
                        Label("Fix all", systemImage: "checkmark.seal.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().fill(Brand.accent)).foregroundColor(.white)
                    }.buttonStyle(.plain)
                }
                Button(action: model.closePanel) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 22)).foregroundColor(pal.subtle)
                }.buttonStyle(.plain)
            }
            if model.issues.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 30)).foregroundColor(Brand.teal)
                    Text("No spelling or grammar issues found.").foregroundColor(pal.text).font(.system(size: 14))
                    Text("Tip: long-press space to add the last word to your dictionary.").foregroundColor(pal.subtle).font(.system(size: 12))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(model.issues) { issue in
                            Button { model.apply(issue) } label: {
                                HStack(alignment: .top, spacing: 8) {
                                    Capsule().fill(issue.kind.color).frame(width: 4)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(issue.kind.label) · \(issue.message)").font(.system(size: 12)).foregroundColor(pal.subtle)
                                        HStack(spacing: 6) {
                                            Text(issue.original).strikethrough().foregroundColor(pal.subtle)
                                            Image(systemName: "arrow.right").font(.system(size: 10))
                                            Text(issue.replacement).fontWeight(.semibold).foregroundColor(pal.text)
                                        }.font(.system(size: 15)).lineLimit(1)
                                    }
                                    Spacer()
                                    Text("Accept").font(.system(size: 13, weight: .semibold)).foregroundColor(Brand.accent)
                                }
                                .padding(8)
                                .background(RoundedRectangle(cornerRadius: 10).fill(pal.card))
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(8)
    }
}

// MARK: Assistant (Rewrite + AI Write)

struct AssistantPanel: View {
    @ObservedObject var model: KeyboardModel
    let pal: Palette

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Picker("", selection: $model.tab) {
                    Text("Rewrite").tag(AssistantTab.rewrite)
                    Text("AI Write").tag(AssistantTab.ai)
                }
                .pickerStyle(.segmented)
                Button(action: model.closePanel) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 22)).foregroundColor(pal.subtle)
                }.buttonStyle(.plain)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(model.tab == .rewrite ? WriteAction.toneSet : WriteAction.aiQuick) { a in
                        Button { model.run(a) } label: {
                            Label(a.title, systemImage: a.icon)
                                .font(.system(size: 13, weight: .semibold))
                                .padding(.horizontal, 10).padding(.vertical, 7)
                                .background(Capsule().fill(model.lastAction == a && (model.busy || model.result != nil) ? Brand.accent : pal.card))
                                .foregroundColor(model.lastAction == a && (model.busy || model.result != nil) ? .white : pal.text)
                        }.buttonStyle(.plain)
                    }
                }
            }
            if model.tab == .ai {
                HStack(spacing: 6) {
                    Button { model.promptFocused = true } label: {
                        HStack {
                            Image(systemName: "sparkles").foregroundColor(Brand.accent)
                            Text(model.prompt.isEmpty ? "Ask AI to write anything…" : model.prompt)
                                .foregroundColor(model.prompt.isEmpty ? pal.subtle : pal.text)
                                .lineLimit(1)
                            Spacer()
                        }
                        .font(.system(size: 14))
                        .padding(.horizontal, 10).frame(height: 34)
                        .background(RoundedRectangle(cornerRadius: 17).fill(pal.card))
                    }.buttonStyle(.plain)
                    Button { model.run(.compose) } label: {
                        Image(systemName: "arrow.up.circle.fill").font(.system(size: 28)).foregroundColor(Brand.accent)
                    }.buttonStyle(.plain)
                }
            }
            resultArea
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(8)
    }

    @ViewBuilder var resultArea: some View {
        if model.busy {
            VStack(spacing: 6) {
                ProgressView()
                Text("Writing…").font(.system(size: 13)).foregroundColor(pal.subtle)
            }
        } else if let r = model.result {
            VStack(spacing: 6) {
                ScrollView {
                    Text(r).font(.system(size: 15)).foregroundColor(pal.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .background(RoundedRectangle(cornerRadius: 10).fill(pal.card))
                HStack(spacing: 8) {
                    ResultButton(title: "Insert", icon: "text.insert", filled: false, pal: pal, action: model.insertResult)
                    ResultButton(title: "Replace", icon: "arrow.2.squarepath", filled: true, pal: pal, action: model.replaceWithResult)
                    ResultButton(title: "Retry", icon: "arrow.clockwise", filled: false, pal: pal, action: model.retry)
                    Spacer(minLength: 0)
                    Text(model.resultEngine).font(.system(size: 10)).foregroundColor(pal.subtle).lineLimit(2)
                }
            }
        } else if let e = model.errorText {
            Text(e).font(.system(size: 13)).foregroundColor(.red).multilineTextAlignment(.center).padding(.horizontal)
        } else {
            VStack(spacing: 4) {
                Text(model.tab == .rewrite
                     ? "Rewrites the text in this box. Select text first to change only that part."
                     : "Write a reply uses the text here (or what you copied). Compose writes from your prompt.")
                    .font(.system(size: 12)).foregroundColor(pal.subtle).multilineTextAlignment(.center)
                Text("Engine: \(AIService.engineSummary(allowNetwork: model.fullAccess))")
                    .font(.system(size: 11, weight: .semibold)).foregroundColor(Brand.accent)
            }
            .padding(.horizontal)
        }
    }
}

struct ResultButton: View {
    let title: String
    let icon: String
    let filled: Bool
    let pal: Palette
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Capsule().fill(filled ? Brand.accent : pal.card))
                .foregroundColor(filled ? .white : pal.text)
        }.buttonStyle(.plain)
    }
}

struct PromptBar: View {
    @ObservedObject var model: KeyboardModel
    let pal: Palette

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "sparkles").foregroundColor(Brand.accent)
                Text(model.prompt.isEmpty ? "Ask AI to write anything…" : model.prompt)
                    .foregroundColor(model.prompt.isEmpty ? pal.subtle : pal.text)
                    .lineLimit(1).truncationMode(.head)
                Rectangle().fill(Brand.accent).frame(width: 2, height: 18)
                Spacer(minLength: 0)
            }
            .font(.system(size: 15))
            .padding(.horizontal, 10).frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 18).fill(pal.card))
            Button { model.promptFocused = false } label: {
                Text("Done").font(.system(size: 14, weight: .semibold)).foregroundColor(Brand.accent)
            }.buttonStyle(.plain)
            Button { model.run(.compose) } label: {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 28)).foregroundColor(Brand.accent)
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
    }
}
