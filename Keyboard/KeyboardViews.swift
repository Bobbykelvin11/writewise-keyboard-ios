import SwiftUI

struct Palette {
    let dark: Bool
    // matches KeyTheme: soft light-grey tray, white cards, green accent; graphite in dark mode
    var background: Color { dark ? Color(red: 0.106, green: 0.110, blue: 0.118) : Color(red: 0.925, green: 0.933, blue: 0.945) }
    var text: Color { dark ? .white : Color(red: 0.07, green: 0.08, blue: 0.09) }
    var subtle: Color { dark ? Color(white: 0.66) : Color(white: 0.40) }
    var card: Color { dark ? Color(red: 0.267, green: 0.271, blue: 0.282) : Color.white }
    var cardShadow: Color { .black.opacity(dark ? 0.35 : 0.08) }
    var highlight: Color { dark ? Color(white: 0.34) : Color.white }
}

// MARK: Shared panel chrome (Your text preview + result actions)

struct SourcePreview: View {
    let kind: TextSourceKind
    let text: String
    let pal: Palette
    var emptyHint: String = "Type or select some text in the field, or copy a message."

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Your text")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(pal.subtle)
                if kind != .empty {
                    Text(kind.title)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(kind.isInField ? .white : Brand.accent)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(kind.isInField ? Brand.accent : Brand.accent.opacity(0.16)))
                }
                Spacer(minLength: 0)
            }
            ScrollView(showsIndicators: true) {
                Text(text.isEmpty ? emptyHint : text)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(text.isEmpty ? pal.subtle : pal.text)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if kind == .draft || kind == .selected {
                Text("Showing the text around the cursor. Keyboards can't always see a long field.")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(pal.subtle)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 108, maxHeight: 200, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(pal.card).shadow(color: pal.cardShadow, radius: 1, y: 1))
    }
}

struct ResultActions: View {
    let pal: Palette
    var replacePrimary: Bool
    var enabled: Bool
    let onReplace: () -> Void
    let onInsert: () -> Void
    let onCopy: () -> Void
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                action("Replace", "arrow.2.squarepath", filled: replacePrimary, action: onReplace)
                action("Insert", "text.insert", filled: !replacePrimary, action: onInsert)
            }
            HStack(spacing: 8) {
                action("Copy", "doc.on.doc", filled: false, action: onCopy)
                action("Try again", "arrow.clockwise", filled: false, action: onRetry)
            }
        }
    }

    func action(_ title: String, _ icon: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 16, weight: .bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(Capsule().fill(filled && enabled ? Brand.accent : pal.card))
                .foregroundColor(!enabled ? pal.subtle : (filled ? .white : pal.text))
        }
        .buttonStyle(PressScale())
        .disabled(!enabled)
    }
}

func panelSection(_ title: String, pal: Palette) -> some View {
    Text(title)
        .font(.system(size: 13, weight: .bold))
        .foregroundColor(pal.subtle)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
}

// MARK: Top bar (toolbar + optional AI prompt bar)

struct TopBarView: View {
    let model: KeyboardModel
    @ObservedObject var ui: UIState
    @ObservedObject var dict: DictationState

    var body: some View {
        let pal = Palette(dark: ui.isDark)
        VStack(spacing: 0) {
            ToolbarView(model: model, ui: ui, dict: dict, pal: pal)
                .frame(height: KeyboardViewController.toolbarHeight)
            if ui.promptFocused {
                PromptBar(model: model, ui: ui, pal: pal)
                    .frame(height: KeyboardViewController.promptHeight)
            } else if ui.panel != .none {
                ActionStrip(model: model, ui: ui, dict: dict, pal: pal)
                    .frame(height: KeyboardViewController.stripContent)
            } else if ui.undoVisible {
                UndoChipStrip(model: model, ui: ui, pal: pal)
                    .frame(height: KeyboardViewController.stripCompact)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(pal.background)
        .environment(\.colorScheme, ui.isDark ? .dark : .light)
    }
}

struct UndoChipStrip: View {
    let model: KeyboardModel
    @ObservedObject var ui: UIState
    let pal: Palette

    var body: some View {
        HStack(spacing: 10) {
            if ui.undoIsFixed {
                Text("Fixed")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Capsule().fill(Brand.teal))
            } else {
                Text(ui.undoLabel)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(pal.text)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button(action: model.undoLastChange) {
                Text("Undo")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(Capsule().fill(Brand.accent))
            }
            .buttonStyle(PressScale())
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(pal.background)
    }
}

struct ActionStrip: View {
    let model: KeyboardModel
    @ObservedObject var ui: UIState
    @ObservedObject var dict: DictationState
    let pal: Palette

    var body: some View {
        Group {
            switch ui.panel {
            case .menu: menuGrid
            case .reply: replyPreview
            case .assistant: toolPreview
            case .summary: toolPreview
            case .dictation: voiceStrip
            case .settings: KeyboardSettingsPanel(model: model, ui: ui, pal: pal)
            case .issues: IssuesPanel(model: model, ui: ui, pal: pal)
            case .none: EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(pal.background)
    }

    var menuGrid: some View {
        VStack(spacing: 6) {
            HStack {
                Text("Tools").font(.system(size: 15, weight: .bold)).foregroundColor(pal.text)
                Spacer()
                Button(action: model.closePanel) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 22)).foregroundColor(pal.subtle)
                }.buttonStyle(PressScale())
            }
            .padding(.horizontal, 10)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(ui.toolOrder) { t in
                    Button { model.chooseMenuTool(t) } label: {
                        VStack(spacing: 3) {
                            Image(systemName: t.icon)
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 36, height: 36)
                                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Brand.accent))
                            Text(t.title)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(pal.text)
                                .lineLimit(2)
                                .minimumScaleFactor(0.75)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, minHeight: 54)
                    }
                    .buttonStyle(PressScale())
                }
            }
            .padding(.horizontal, 8)
        }
        .padding(.vertical, 4)
    }

    var previewText: String {
        if ui.panel == .reply { return ui.replyText }
        if !ui.summaryText.isEmpty { return ui.summaryText }
        return ui.result ?? ""
    }

    var previewBusy: Bool {
        if ui.panel == .reply { return ui.replyBusy }
        if ui.panel == .summary { return ui.summaryBusy }
        return ui.busy
    }

    var previewError: String? {
        if ui.panel == .reply { return ui.replyError }
        if ui.panel == .summary { return ui.summaryError }
        return ui.errorText
    }

    var replyPreview: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("Reply").font(.system(size: 14, weight: .bold)).foregroundColor(pal.text)
                Spacer()
                close
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(ui.replyStyles, id: \.self) { id in
                        let on = ui.replyBlendIDs.contains(id)
                        Button { model.toggleBlendStyle(id) } label: {
                            Text(ReplyCore.style(id)?.title ?? id)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(on ? .white : pal.text)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Capsule().fill(on ? Brand.accent : pal.card))
                        }
                        .buttonStyle(PressScale())
                    }
                }
            }
            previewBody
        }
        .padding(.horizontal, 10).padding(.vertical, 4)
    }

    var toolPreview: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(ui.activeTool?.title ?? (ui.panel == .summary ? "Result" : "Result"))
                    .font(.system(size: 14, weight: .bold)).foregroundColor(pal.text)
                Spacer()
                close
            }
            previewBody
        }
        .padding(.horizontal, 10).padding(.vertical, 4)
    }

    var previewBody: some View {
        VStack(alignment: .leading, spacing: 4) {
            if previewBusy {
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.85)
                    Text("Writing…").font(.system(size: 16, weight: .semibold)).foregroundColor(pal.subtle)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else if let e = previewError, previewText.isEmpty {
                Text(e).font(.system(size: 14, weight: .semibold)).foregroundColor(.red).lineLimit(3)
            } else {
                Text(previewText.isEmpty ? "Pick a tool. Nothing is changed until you tap Apply." : previewText)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(previewText.isEmpty ? pal.subtle : pal.text)
                    .lineLimit(4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            HStack(spacing: 8) {
                Button(action: model.applyPreviewResult) {
                    Text("Apply")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16).padding(.vertical, 7)
                        .background(Capsule().fill(Brand.teal.opacity(previewText.isEmpty || previewBusy ? 0.45 : 1)))
                }
                .disabled(previewText.isEmpty || previewBusy)
                .buttonStyle(PressScale())
                if !previewText.isEmpty {
                    Button { model.copyOutput(previewText, errorSlot: ui.panel == .reply ? .reply : .assistant) } label: {
                        Text("Copy").font(.system(size: 14, weight: .bold)).foregroundColor(pal.text)
                    }.buttonStyle(PressScale())
                    Button {
                        if ui.panel == .reply { model.generateReplies() }
                        else if let a = ui.lastAction { model.run(a) }
                        else { model.retrySummary() }
                    } label: {
                        Text("Retry").font(.system(size: 14, weight: .bold)).foregroundColor(pal.text)
                    }.buttonStyle(PressScale())
                }
                Spacer()
            }
        }
    }

    var close: some View {
        Button(action: model.closePanel) {
            Image(systemName: "xmark.circle.fill").font(.system(size: 22)).foregroundColor(pal.subtle)
        }.buttonStyle(PressScale())
    }

    var voiceStrip: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(titleForVoice)
                    .font(.system(size: 14, weight: .bold)).foregroundColor(pal.text)
                Spacer()
                Picker("", selection: Binding(get: { dict.voiceMode }, set: { model.setVoiceMode($0) })) {
                    ForEach(VoiceMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 210)
                close
            }
            if case .error(let e) = dict.phase {
                ScrollView {
                    Text(e.message).font(.system(size: 14, weight: .semibold)).foregroundColor(pal.text)
                }
                Button(action: model.micHandoff) {
                    Text("Open WriteWise to dictate")
                        .font(.system(size: 13, weight: .bold)).foregroundColor(Brand.accent)
                }.buttonStyle(PressScale())
            } else if !dict.readyText.isEmpty {
                Text(dict.readyText)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(pal.text)
                    .lineLimit(4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                Button(action: model.insertReadyTranscript) {
                    Text("Insert")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 18).padding(.vertical, 7)
                        .background(Capsule().fill(Brand.teal))
                }.buttonStyle(PressScale())
            } else {
                Text(dict.transcript.isEmpty ? "Listening… keys stay visible. Tap the mic when you’re done." : dict.transcript)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(dict.transcript.isEmpty ? pal.subtle : pal.text)
                    .lineLimit(4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 4)
    }

    var titleForVoice: String {
        if case .error = dict.phase { return "Voice" }
        if !dict.readyText.isEmpty { return "Voice" }
        if case .finishing = dict.phase { return "Finishing" }
        if case .starting = dict.phase { return "Starting" }
        return "Listening"
    }
}

struct ToolbarView: View {
    let model: KeyboardModel
    @ObservedObject var ui: UIState
    @ObservedObject var dict: DictationState
    let pal: Palette
    @State private var micPulse = false

    /// In-keyboard recording (not the error / fallback state).
    var recording: Bool {
        if ui.panel != .dictation { return false }
        if case .error = dict.phase { return false }
        return true
    }

    var worstColor: Color {
        if ui.issues.contains(where: { $0.kind == .spelling }) { return WritingIssue.Kind.spelling.color }
        if ui.issues.contains(where: { $0.kind == .grammar }) { return WritingIssue.Kind.grammar.color }
        return ui.issues.first?.kind.color ?? Brand.teal
    }

    var body: some View {
        // Grammarly order: logo menu on the left, predictions in the middle, sparkle then mic on the right.
        HStack(spacing: 8) {
            badge
                .onTapGesture { model.toggleAIMenu() }
                .onLongPressGesture(minimumDuration: 0.4, perform: { model.openSettings() })
            center
                .frame(maxWidth: .infinity)
                .clipped()
            sparkleButton
            micButton
        }
        .padding(.horizontal, 8)
        .onChange(of: recording) { on in
            micPulse = false
            if on { DispatchQueue.main.async { micPulse = true } }
        }
        .onAppear { if recording { micPulse = true } }
    }

    /// White circular mic — starts in-keyboard voice typing. Pulses red while recording; tap again to stop.
    var micButton: some View {
        Button(action: model.micTapped) {
            ZStack {
                if recording {
                    Circle()
                        .stroke(Color.red.opacity(0.55), lineWidth: 3)
                        .frame(width: 42, height: 42)
                        .scaleEffect(micPulse ? 1.28 : 1.0)
                        .opacity(micPulse ? 0.2 : 0.9)
                }
                Image(systemName: recording ? "stop.fill" : "mic.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(recording ? .white : Color(white: 0.12))
                    .frame(width: 42, height: 42)
                    .background(
                        Circle()
                            .fill(recording ? Color.red : Color.white)
                            .shadow(color: pal.cardShadow, radius: 0.5, y: 0.5)
                    )
                    .overlay(Circle().stroke(recording ? Color.clear : Color(white: 0.85), lineWidth: ui.isDark ? 0 : 0.5))
                    .scaleEffect(recording ? 1 + dict.level * 0.12 : 1)
            }
            .frame(width: 44, height: 44)
            .animation(recording ? .easeInOut(duration: 0.75).repeatForever(autoreverses: true) : .default, value: micPulse)
            .animation(.spring(response: 0.18, dampingFraction: 0.6), value: dict.level)
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(recording ? "Stop dictation" : "Dictate")
    }

    /// Grey circular sparkle — improves or summarizes the text already in the message field, in place.
    var sparkleButton: some View {
        Button(action: model.sparkleTapped) {
            Image(systemName: "sparkles")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 42, height: 42)
                .background(Circle().fill(ui.sparkleBusy ? Brand.accent : Color(white: ui.isDark ? 0.42 : 0.62)).shadow(color: pal.cardShadow, radius: 0.5, y: 0.5))
                .opacity(ui.sparkleBusy ? 0.85 : 1)
        }
        .buttonStyle(PressScale())
        .onLongPressGesture(minimumDuration: 0.4, perform: { model.undoLastChange() })
        .accessibilityLabel("Improve or summarize in the message field")
        .disabled(ui.sparkleBusy)
    }

    var badge: some View {
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Brand.accent)
                .frame(width: 42, height: 42)
                .overlay(Text("W").font(.system(size: 22, weight: .heavy, design: .rounded)).foregroundColor(.white))
                .shadow(color: pal.cardShadow, radius: 0.5, y: 0.5)
            if ui.issues.isEmpty {
                Group {
                    if let t = ui.tone {
                        Text(t.emoji).font(.system(size: 12))
                    } else {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 13, weight: .bold)).foregroundColor(Brand.teal)
                    }
                }
                .background(Circle().fill(pal.background).padding(-1))
                .offset(x: 6, y: -5)
                .transition(.scale.combined(with: .opacity))
            } else {
                Text("\(ui.issues.count)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(worstColor))
                    .overlay(Capsule().stroke(pal.background, lineWidth: 1.5))
                    .offset(x: 7, y: -5)
                    .transition(.scale.combined(with: .opacity))
                    .id(ui.issues.count)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: ui.issues.count)
    }

    var dictationBarText: String {
        if !dict.transcript.isEmpty { return dict.transcript }
        switch dict.phase {
        case .starting: return "Starting the microphone…"
        case .listening: return "Listening… tap the mic to stop"
        case .finishing: return "Finishing…"
        case .error(let e): return e.message
        }
    }

    @ViewBuilder var center: some View {
        if let t = ui.toast {
            Text(t).font(.system(size: 13, weight: .medium)).foregroundColor(pal.text)
                .lineLimit(2).multilineTextAlignment(.center)
                .transition(.opacity)
        } else if ui.panel == .dictation {
            HStack(spacing: 8) {
                if recording {
                    Circle().fill(Color.red).frame(width: 8, height: 8)
                        .scaleEffect(micPulse ? 1.25 : 0.85)
                        .opacity(micPulse ? 1 : 0.45)
                }
                Text(dictationBarText)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(dict.transcript.isEmpty ? pal.subtle : pal.text)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("Live dictation")
        } else if let f = ui.flashWord {
            // the word just corrected while typing, flashed green
            HStack(spacing: 5) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 14, weight: .bold))
                Text(f).font(.system(size: 16, weight: .semibold)).lineLimit(1)
            }
            .foregroundColor(.white)
            .padding(.horizontal, 12).frame(height: 36)
            .background(Capsule().fill(Brand.accent))
            .transition(.scale(scale: 0.85).combined(with: .opacity))
        } else {
            HStack(spacing: 0) {
                if let issue = ui.issues.first, ui.panel == .none, ui.correctionIndex == nil {
                    IssueCard(issue: issue, pal: pal) { model.apply(issue) }
                        .padding(.trailing, 4)
                        .transition(.asymmetric(insertion: .move(edge: .leading).combined(with: .opacity),
                                                removal: .scale(scale: 0.8).combined(with: .opacity)))
                }
                let shown = ui.prefs[.completionsBar] ? ui.predictions : []
                let preds = (ui.issues.isEmpty || ui.panel != .none || ui.correctionIndex != nil) ? shown : Array(shown.prefix(2))
                ForEach(Array(preds.enumerated()), id: \.offset) { idx, w in
                    let isFix = ui.correctionIndex == idx || ui.smartIndex == idx
                    if idx > 0 { Rectangle().fill(pal.subtle.opacity(0.25)).frame(width: 0.5, height: 24) }
                    Button { model.choosePrediction(w) } label: {
                        chipText(w, idx: idx, isFix: isFix)
                            .font(.system(size: 17, weight: isFix ? .bold : .semibold))
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(isFix ? Brand.accentSoft : Color.clear)
                                    .padding(.horizontal, 3)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressScale())
                    // long-press a word: its synonyms
                    .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in model.showSynonyms(for: w) })
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: ui.issues.first?.id)
        }
    }

    /// Inline completion: typed letters normal, the rest grey. Synonyms get a small "≈".
    func chipText(_ w: String, idx: Int, isFix: Bool) -> Text {
        if ui.prefs[.inlineCompletions], ui.completionIndex == idx, ui.completionTyped > 0, ui.completionTyped < w.count {
            return Text(String(w.prefix(ui.completionTyped))).foregroundColor(pal.text)
                + Text(String(w.dropFirst(ui.completionTyped))).foregroundColor(pal.subtle.opacity(0.75))
        }
        if ui.barKind == .synonyms, !w.isEmpty {
            return Text("≈ ").foregroundColor(pal.subtle) + Text(w).foregroundColor(pal.text)
        }
        return Text(w).foregroundColor(isFix ? Brand.accent : pal.text)
    }
}

struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct ToolIcon: View {
    let system: String
    var badge: String? = nil
    let active: Bool
    let pal: Palette
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: system)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(active ? .white : Brand.accent)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(active ? Brand.accent : pal.card).shadow(color: pal.cardShadow, radius: 0.5, y: 0.5))
                if let badge {
                    Image(systemName: badge)
                        .font(.system(size: 8, weight: .heavy))
                        .foregroundColor(active ? Brand.accent : .white)
                        .padding(2)
                        .background(Circle().fill(active ? Color.white : Brand.accent))
                        .offset(x: 3, y: -3)
                }
            }
            .frame(width: 32, height: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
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
                    Text(show(issue.original)).strikethrough(color: pal.subtle).foregroundColor(pal.subtle).lineLimit(1)
                    Image(systemName: "arrow.right").font(.system(size: 9, weight: .bold)).foregroundColor(pal.subtle)
                    Text(show(issue.replacement)).fontWeight(.semibold).foregroundColor(pal.text).lineLimit(1)
                }
                .font(.system(size: 14))
                Capsule().fill(Brand.accent).frame(height: 2.5)
            }
            .padding(.horizontal, 9).padding(.top, 4).padding(.bottom, 2)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(pal.card).shadow(color: pal.cardShadow, radius: 0.5, y: 0.5))
        }
        .buttonStyle(PressScale())
    }
}

struct PromptBar: View {
    let model: KeyboardModel
    @ObservedObject var ui: UIState
    let pal: Palette

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: ui.promptTarget == .reply ? "arrowshape.turn.up.left.fill" : (ui.promptTarget == .ask ? "bubble.left.and.text.bubble.right.fill" : "sparkles")).foregroundColor(Brand.accent)
                Text(ui.prompt.isEmpty ? PromptBar.placeholder(ui) : ui.prompt)
                    .foregroundColor(ui.prompt.isEmpty ? pal.subtle : pal.text)
                    .lineLimit(1).truncationMode(.head)
                BlinkingCaret()
                Spacer(minLength: 0)
            }
            .font(.system(size: 15))
            .padding(.horizontal, 10).frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 18).fill(pal.card))
            Button { model.setPromptFocused(false) } label: {
                Text("Done").font(.system(size: 14, weight: .semibold)).foregroundColor(Brand.accent)
            }.buttonStyle(PressScale())
            Button { model.submitPrompt() } label: {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 28)).foregroundColor(Brand.accent)
            }.buttonStyle(PressScale())
        }
        .padding(.horizontal, 8)
    }
}

extension PromptBar {
    static func placeholder(_ ui: UIState) -> String {
        switch ui.promptTarget {
        case .reply: return "How should I reply? e.g. make it sweeter, ask her out"
        case .ask:
            return ui.panel == .reply
                ? "Ask AI to change this reply, or about the message…"
                : "Ask AI anything… the answer can be inserted"
        case .ai:
            if ui.tab == .ai && ui.replyMode { return "What should the reply say? (optional)" }
            if ui.tab == .ai { return "What should I write? \(ui.textPrefs.type.title) · \(ui.textPrefs.tone.emoji)" }
            return "Ask AI to write anything…"
        }
    }
}

struct BlinkingCaret: View {
    @State private var on = true
    var body: some View {
        Rectangle().fill(Brand.accent).frame(width: 2, height: 18)
            .opacity(on ? 1 : 0)
            .onAppear { withAnimation(.easeInOut(duration: 0.5).repeatForever()) { on = false } }
    }
}

// MARK: Overlay over the keys (issues, rewrite/AI, voice)

struct OverlayView: View {
    let model: KeyboardModel
    @ObservedObject var ui: UIState
    let dict: DictationState

    var body: some View {
        let pal = Palette(dark: ui.isDark)
        Group {
            switch ui.panel {
            case .none: Color.clear
            case .issues: IssuesPanel(model: model, ui: ui, pal: pal)
            case .assistant: AssistantPanel(model: model, ui: ui, pal: pal)
            case .dictation: DictationOverlay(model: model, dict: dict, pal: pal)
            case .reply: ReplyPanel(model: model, ui: ui, pal: pal)
            case .settings: KeyboardSettingsPanel(model: model, ui: ui, pal: pal)
            case .menu: AIMenuPanel(model: model, ui: ui, pal: pal)
            case .summary: SummaryPanel(model: model, ui: ui, pal: pal)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(pal.background)
        .environment(\.colorScheme, ui.isDark ? .dark : .light)
    }
}

// MARK: AI Reply panel (one blended box; tap chips to combine styles)

struct ReplyPanel: View {
    let model: KeyboardModel
    @ObservedObject var ui: UIState
    let pal: Palette

    var visibleStyles: [ReplyStyle] { ReplyCore.styles.filter { ui.replyStyles.contains($0.id) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").font(.system(size: 16, weight: .bold)).foregroundColor(Brand.accent)
                Image(systemName: "arrowshape.turn.up.left.fill").font(.system(size: 16, weight: .bold)).foregroundColor(Brand.accent)
                Text("AI Reply")
                    .font(.system(size: 18, weight: .bold)).foregroundColor(pal.text)
                Spacer(minLength: 4)
                Button(action: model.generateReplies) {
                    Label("Regenerate", systemImage: "arrow.clockwise")
                        .font(.system(size: 15, weight: .bold))
                        .padding(.horizontal, 11).padding(.vertical, 7)
                        .background(Capsule().fill(Brand.accent.opacity(0.14)))
                        .foregroundColor(Brand.accent)
                }
                .buttonStyle(PressScale())
                .disabled(ui.replyBusy || ui.replyBlendIDs.isEmpty)
                Button(action: model.closePanel) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 24)).foregroundColor(pal.subtle)
                }.buttonStyle(PressScale())
            }
            SourcePreview(kind: ui.sourceKind, text: ui.sourceText, pal: pal)
            panelSection("Styles", pal: pal)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    Button(action: model.editReplyInstruction) {
                        Label(ui.replyInstruction.isEmpty ? "Tell AI how…" : ui.replyInstruction, systemImage: "pencil")
                            .lineLimit(1)
                            .font(.system(size: 15, weight: .bold))
                            .padding(.horizontal, 11).padding(.vertical, 7)
                            .background(Capsule().fill(ui.replyInstruction.isEmpty ? pal.card : Brand.accent.opacity(0.18)))
                            .foregroundColor(ui.replyInstruction.isEmpty ? pal.text : Brand.accent)
                    }.buttonStyle(PressScale())
                    if !ui.replyInstruction.isEmpty {
                        Button(action: model.clearReplyInstruction) {
                            Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundColor(pal.subtle)
                                .padding(6).background(Circle().fill(pal.card))
                        }.buttonStyle(PressScale())
                    }
                    ForEach(visibleStyles, id: \.id) { s in
                        let on = ui.replyBlendIDs.contains(s.id)
                        Button { model.toggleBlendStyle(s.id) } label: {
                            HStack(spacing: 3) {
                                Image(systemName: s.icon).font(.system(size: 13, weight: .bold))
                                Text(s.title).font(.system(size: 15, weight: .bold))
                            }
                            .padding(.horizontal, 11).padding(.vertical, 7)
                            .background(Capsule().fill(on ? Brand.accent : pal.card))
                            .foregroundColor(on ? .white : pal.text)
                        }.buttonStyle(PressScale())
                    }
                    if ui.convoCount > 0 {
                        Button(action: model.clearConversation) {
                            Label("Clear chat (\(ui.convoCount))", systemImage: "trash")
                                .font(.system(size: 15, weight: .bold))
                                .padding(.horizontal, 11).padding(.vertical, 7)
                                .background(Capsule().fill(pal.card))
                                .foregroundColor(pal.subtle)
                        }.buttonStyle(PressScale())
                    }
                }
            }
            panelSection("Tools", pal: pal)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(AITool.replyPanelTools(ui.toolOrder)) { t in
                        let on = ui.replyActiveTool == t && (ui.replyToolBusy || ui.replyPicker != .none || !ui.replySynonymResults.isEmpty)
                        Button { model.useReplyTool(t) } label: {
                            HStack(spacing: 4) {
                                Image(systemName: t.icon).font(.system(size: 14, weight: .bold)).foregroundColor(on ? .white : Brand.accent)
                                Text(t.title).font(.system(size: 15, weight: .bold))
                            }
                            .padding(.horizontal, 11).padding(.vertical, 7)
                            .background(Capsule().fill(on ? Brand.accent : pal.card))
                            .foregroundColor(on ? .white : pal.text)
                        }.buttonStyle(PressScale()).disabled(ui.replyBusy)
                    }
                }
            }
            if ui.replyPicker == .tone {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(WritingTone.allCases) { t in
                            Button { model.changeReplyTone(t) } label: {
                                Text("\(t.emoji) \(t.title)")
                                    .font(.system(size: 15, weight: .bold))
                                    .padding(.horizontal, 11).padding(.vertical, 7)
                                    .background(Capsule().fill(pal.card))
                                    .foregroundColor(pal.text)
                            }.buttonStyle(PressScale()).disabled(ui.replyToolBusy)
                        }
                    }
                }
            } else if ui.replyPicker == .translate {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(Languages.all, id: \.self) { l in
                            let on = l == ui.translateLanguage
                            Button { model.translateReply(to: l) } label: {
                                Text(l)
                                    .font(.system(size: 15, weight: .bold))
                                    .padding(.horizontal, 11).padding(.vertical, 7)
                                    .background(Capsule().fill(on ? Brand.accent : pal.card))
                                    .foregroundColor(on ? .white : pal.text)
                            }.buttonStyle(PressScale()).disabled(ui.replyToolBusy)
                        }
                    }
                }
            } else if !ui.replySynonymResults.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        Text("“\(ui.replySynonymWord)” →").font(.system(size: 15, weight: .bold)).foregroundColor(pal.subtle)
                        ForEach(ui.replySynonymResults, id: \.self) { w in
                            Button { model.chooseReplySynonym(w) } label: {
                                Text(w)
                                    .font(.system(size: 15, weight: .bold))
                                    .padding(.horizontal, 11).padding(.vertical, 7)
                                    .background(Capsule().fill(pal.card))
                                    .foregroundColor(pal.text)
                            }.buttonStyle(PressScale())
                        }
                    }
                }
            }
            if let te = ui.replyToolError {
                Text(te).font(.system(size: 13, weight: .medium)).foregroundColor(.red).lineLimit(3)
            }
            panelSection("Result", pal: pal)
            replyBox
            ResultActions(pal: pal, replacePrimary: ui.sourceKind.isInField, enabled: !ui.replyText.isEmpty && !ui.replyBusy,
                          onReplace: model.replaceCurrentReply, onInsert: model.insertCurrentReply,
                          onCopy: model.copyCurrentReply, onRetry: model.retryReply)
            if !ui.replyEngine.isEmpty {
                Text("\(ui.replyEngine) · \(ui.convoCount > 1 ? "remembers \(ui.convoCount) messages" : "from the \(ui.replyFrom)")")
                    .font(.system(size: 12, weight: .medium)).foregroundColor(pal.subtle).lineLimit(2)
            }
        }
        .padding(14)
    }

    var replyBox: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(pal.card)
                .shadow(color: pal.cardShadow, radius: 1, y: 1)
            if ui.replyBusy && ui.replyText.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.8)
                    Text("Writing…").font(.system(size: 16, weight: .semibold)).foregroundColor(pal.subtle)
                }
            } else if !ui.replyText.isEmpty {
                ScrollView(showsIndicators: false) {
                    Text(ui.replyText)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(pal.text)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                if ui.replyBusy {
                    VStack {
                        HStack { Spacer(); ProgressView().scaleEffect(0.7).padding(8) }
                        Spacer()
                    }
                }
            } else if let e = ui.replyError {
                Text(e)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(pal.subtle)
                    .multilineTextAlignment(.center)
                    .padding(12)
            } else {
                Text("Pick a style above")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(pal.subtle)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: Logo menu (Feature Order tools as a tidy vertical list)

struct AIMenuPanel: View {
    let model: KeyboardModel
    @ObservedObject var ui: UIState
    let pal: Palette

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Brand.accent)
                    .frame(width: 36, height: 36)
                    .overlay(Text("W").font(.system(size: 18, weight: .heavy, design: .rounded)).foregroundColor(.white))
                Text("WriteWise").font(.system(size: 20, weight: .bold)).foregroundColor(pal.text)
                Spacer()
                Button(action: model.closePanel) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 24)).foregroundColor(pal.subtle)
                }.buttonStyle(PressScale())
            }
            SourcePreview(kind: ui.sourceKind, text: ui.sourceText, pal: pal)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    panelSection("AI tools", pal: pal)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 4)
                    ForEach(ui.toolOrder) { t in
                        menuRow(title: t.title, icon: t.icon) { model.chooseMenuTool(t) }
                    }
                    menuDivider
                    panelSection("More", pal: pal)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 4)
                    menuRow(title: "Voice typing", icon: "mic.fill", accent: false) { model.micTapped() }
                    menuRow(title: ui.issues.isEmpty ? "Writing issues" : "Writing issues (\(ui.issues.count))",
                            icon: "checkmark.seal.fill", accent: false) { model.toggleIssues() }
                    menuRow(title: "Keyboard settings", icon: "gearshape.fill", accent: false) { model.openSettings() }
                    menuRow(title: "Rewrite", icon: "wand.and.stars", accent: false) { model.openAssistant(.rewrite) }
                    menuRow(title: "AI Write", icon: "square.and.pencil", accent: false) { model.openAssistant(.ai) }
                }
            }
        }
        .padding(14)
    }

    var menuDivider: some View {
        Rectangle().fill(pal.subtle.opacity(0.18)).frame(height: 0.5).padding(.vertical, 4).padding(.horizontal, 12)
    }

    func menuRow(title: String, icon: String, accent: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(accent ? Brand.accent : Color(white: ui.isDark ? 0.38 : 0.62)))
                Text(title).font(.system(size: 18, weight: .bold)).foregroundColor(pal.text)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).foregroundColor(pal.subtle)
            }
            .padding(.horizontal, 14).padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
    }
}

// MARK: Sparkle summarize / improve card

struct SummaryPanel: View {
    let model: KeyboardModel
    @ObservedObject var ui: UIState
    let pal: Palette

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").font(.system(size: 16, weight: .bold)).foregroundColor(Brand.accent)
                Text("Summarize").font(.system(size: 18, weight: .bold)).foregroundColor(pal.text)
                Spacer()
                Button(action: model.closePanel) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 24)).foregroundColor(pal.subtle)
                }.buttonStyle(PressScale())
            }
            SourcePreview(kind: ui.sourceKind, text: ui.sourceText, pal: pal)
            panelSection("Result", pal: pal)
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(pal.card)
                    .shadow(color: pal.cardShadow, radius: 1, y: 1)
                if ui.summaryBusy && ui.summaryText.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView().scaleEffect(0.9)
                        Text("Writing…").font(.system(size: 16, weight: .semibold)).foregroundColor(pal.subtle)
                    }
                } else if !ui.summaryText.isEmpty {
                    ScrollView(showsIndicators: false) {
                        Text(ui.summaryText)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(pal.text)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                    }
                    if ui.summaryBusy {
                        VStack {
                            HStack { Spacer(); ProgressView().scaleEffect(0.7).padding(8) }
                            Spacer()
                        }
                    }
                } else if let e = ui.summaryError {
                    Text(e)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(pal.subtle)
                        .multilineTextAlignment(.center)
                        .padding(14)
                } else {
                    Text("A short summary will appear here.")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(pal.subtle)
                        .multilineTextAlignment(.center)
                        .padding(14)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let e = ui.summaryError, !ui.summaryText.isEmpty {
                Text(e).font(.system(size: 13, weight: .medium)).foregroundColor(.red).lineLimit(3)
            }
            if ui.summaryCanImprove {
                Button(action: model.improveDraft) {
                    Label("Improve my draft", systemImage: "wand.and.stars")
                        .font(.system(size: 16, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Capsule().fill(Brand.accent.opacity(0.14)))
                        .foregroundColor(Brand.accent)
                }
                .buttonStyle(PressScale())
                .disabled(ui.summaryBusy)
            }
            ResultActions(pal: pal, replacePrimary: ui.sourceKind.isInField, enabled: !ui.summaryText.isEmpty && !ui.summaryBusy,
                          onReplace: model.replaceSummary, onInsert: model.insertSummary,
                          onCopy: model.copySummary, onRetry: model.retrySummary)
            if !ui.summaryEngine.isEmpty {
                Text(ui.summaryEngine).font(.system(size: 12, weight: .medium)).foregroundColor(pal.subtle).lineLimit(1)
            }
        }
        .padding(14)
    }
}

// MARK: Keyboard settings (inside the keyboard: a free Apple ID can't share the app's settings)

struct KeyboardSettingsPanel: View {
    let model: KeyboardModel
    @ObservedObject var ui: UIState
    let pal: Palette

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Keyboard settings").font(.system(size: 15, weight: .bold)).foregroundColor(pal.text)
                Spacer()
                Button(action: model.closePanel) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 22)).foregroundColor(pal.subtle)
                }.buttonStyle(PressScale())
            }
            ScrollView(showsIndicators: false) {
                VStack(spacing: 8) {
                    row("Key size") {
                        Picker("", selection: Binding(get: { ui.keySize }, set: { model.setKeySize($0) })) {
                            ForEach(KeySize.allCases) { Text($0.title).tag($0) }
                        }.pickerStyle(.segmented)
                    }
                    row("Theme") {
                        Picker("", selection: Binding(get: { ui.theme }, set: { model.setTheme($0) })) {
                            ForEach(AppTheme.allCases) { Text($0.title).tag($0) }
                        }.pickerStyle(.segmented)
                    }
                    toggle("Auto Grammar", ui.autoGrammarOn, model.setAutoGrammar)
                    row("Voice Mode") {
                        Picker("", selection: Binding(get: { ui.voiceMode }, set: { model.setVoiceMode($0) })) {
                            ForEach(VoiceMode.allCases) { Text($0.title).tag($0) }
                        }.pickerStyle(.segmented)
                    }
                    toggle("Bold keys", ui.boldKeys, model.setBoldKeys)
                    navRow("Feature Order", "Drag to order the AI tools: " + ui.toolOrder.prefix(3).map(\.title).joined(separator: ", ") + "…") {
                        draftOrder = ui.toolOrder
                        screen = 3
                    }
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(pal.card))
                    navRow("AI Reply styles", ui.replyStyles.isEmpty
                           ? "All off — turn a style on to show it in the Reply panel"
                           : "On: " + ui.replyStyles.compactMap { ReplyCore.style($0)?.title }.joined(separator: ", ")) {
                        screen = 4
                    }
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(pal.card))
                    ForEach(Array(Pref.groups.enumerated()), id: \.offset) { _, group in
                        VStack(spacing: 0) {
                            ForEach(group, id: \.self) { r in prefRow(r) }
                        }
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(pal.card))
                    }
                }
            }
        }
        .padding(8)
        .overlay(subScreen)
    }

    @State private var screen = 0      // 0 = main, 1 = Smart Formatting, 2 = Sound & Haptic, 3 = Feature Order, 4 = AI Reply styles
    @State private var draftOrder: [AITool] = []

    @ViewBuilder var subScreen: some View {
        if screen == 3 {
            VStack(spacing: 4) {
                HStack {
                    Button { screen = 0 } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "chevron.left").font(.system(size: 15, weight: .semibold))
                            Text("Feature Order").font(.system(size: 15, weight: .bold))
                        }.foregroundColor(pal.text)
                    }.buttonStyle(PressScale())
                    Spacer()
                    Button {
                        model.saveToolOrder(draftOrder)
                        screen = 0
                    } label: {
                        Text("Save").font(.system(size: 15, weight: .bold)).foregroundColor(Brand.accent)
                    }.buttonStyle(PressScale())
                }
                .padding(.horizontal, 8).padding(.top, 8)
                FeatureOrderList(order: $draftOrder)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(pal.background)
        } else if screen == 4 {
            VStack(spacing: 8) {
                HStack {
                    Button { screen = 0 } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "chevron.left").font(.system(size: 15, weight: .semibold))
                            Text("AI Reply styles").font(.system(size: 15, weight: .bold))
                        }.foregroundColor(pal.text)
                    }.buttonStyle(PressScale())
                    Spacer()
                }
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(ReplyCore.styles, id: \.id) { st in
                            Toggle(isOn: Binding(get: { ui.replyStyles.contains(st.id) },
                                                 set: { model.setReplyStyle(st.id, on: $0) })) {
                                Label(st.title, systemImage: st.icon)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(pal.text)
                            }
                            .tint(Brand.accent)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(pal.card))
                    Text("Styles that are on appear as chips in the AI Reply panel. Tap chips to blend them into one reply. Styles that are off stay listed here.")
                        .font(.system(size: 11)).foregroundColor(pal.subtle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 6)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(pal.background)
        } else if screen != 0 {
            VStack(spacing: 8) {
                HStack {
                    Button { screen = 0 } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "chevron.left").font(.system(size: 15, weight: .semibold))
                            Text(screen == 1 ? Pref.smartFormatting.title : Pref.feedbackTitle).font(.system(size: 15, weight: .bold))
                        }.foregroundColor(pal.text)
                    }.buttonStyle(PressScale())
                    Spacer()
                }
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(screen == 1 ? Pref.smartScreen : Pref.feedbackScreen, id: \.self) { p in prefToggle(p) }
                    }
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(pal.card))
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(pal.background)
        }
    }

    @ViewBuilder func prefRow(_ r: Pref.Row) -> some View {
        switch r {
        case .toggle(let p): prefToggle(p)
        case .smartFormatting: navRow(Pref.smartFormatting.title, Pref.smartFormatting.caption ?? "") { screen = 1 }
        case .feedback: navRow(Pref.feedbackTitle, "") { screen = 2 }
        }
    }

    func navRow(_ title: String, _ sub: String, _ open: @escaping () -> Void) -> some View {
        Button(action: open) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 14, weight: .semibold)).foregroundColor(pal.text)
                    if !sub.isEmpty { Text(sub).font(.system(size: 11)).foregroundColor(pal.subtle) }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundColor(pal.subtle)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
    }

    func prefToggle(_ p: Pref) -> some View {
        let disabled = ui.prefs.isDisabled(p)
        return VStack(alignment: .leading, spacing: 1) {
            Toggle(isOn: Binding(get: { ui.prefs[p] }, set: { model.setPref(p, $0) })) {
                Text(p.title).font(.system(size: 14, weight: .semibold)).foregroundColor(pal.text)
            }
            .tint(Brand.accent)
            if let c = p.caption, p != .smartFormatting {
                Text(c).font(.system(size: 11)).foregroundColor(pal.subtle).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
    }

    func row<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundColor(pal.text).frame(width: 70, alignment: .leading)
            content()
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(pal.card))
    }

    func toggle(_ title: String, _ on: Bool, _ set: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { on }, set: { set($0) })) {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundColor(pal.text)
        }
        .tint(Brand.accent)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(pal.card))
    }
}

struct ToneLine: View {
    let model: KeyboardModel
    let tone: ToneResult?
    let pal: Palette

    var body: some View {
        if let t = tone {
            HStack(spacing: 6) {
                Text(t.emoji)
                Text("Sounds: ").foregroundColor(pal.subtle) + Text(t.label).bold().foregroundColor(pal.text)
                Spacer(minLength: 4)
                if let s = t.suggestion {
                    Button { model.run(s) } label: {
                        Text("Make it \(s.title.lowercased())")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Capsule().fill(Brand.accent.opacity(0.15)))
                            .foregroundColor(Brand.accent)
                    }.buttonStyle(PressScale())
                }
            }
            .font(.system(size: 13))
        }
    }
}

struct IssuesPanel: View {
    let model: KeyboardModel
    @ObservedObject var ui: UIState
    let pal: Palette

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(ui.issues.isEmpty ? "All clear" : "\(ui.issues.count) suggestion\(ui.issues.count == 1 ? "" : "s")")
                    .font(.system(size: 15, weight: .bold)).foregroundColor(pal.text)
                Spacer()
                if !ui.issues.isEmpty {
                    Button(action: model.fixAllIssues) {
                        Label("Fix all", systemImage: "checkmark.seal.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().fill(Brand.accent)).foregroundColor(.white)
                    }.buttonStyle(PressScale())
                }
                Button(action: model.openSettings) {
                    Image(systemName: "gearshape.fill").font(.system(size: 19)).foregroundColor(pal.subtle)
                }.buttonStyle(PressScale())
                Button(action: model.closePanel) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 22)).foregroundColor(pal.subtle)
                }.buttonStyle(PressScale())
            }
            ToneLine(model: model, tone: ui.tone, pal: pal)
            if ui.issues.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 30)).foregroundColor(Brand.teal)
                    Text("No spelling or grammar issues found.").foregroundColor(pal.text).font(.system(size: 14))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(ui.issues) { issue in
                            HStack(alignment: .center, spacing: 8) {
                                Capsule().fill(issue.kind.color).frame(width: 4, height: 34)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(issue.kind.label) · \(issue.message)").font(.system(size: 12)).foregroundColor(pal.subtle).lineLimit(1)
                                    HStack(spacing: 6) {
                                        Text(issue.original).strikethrough().foregroundColor(pal.subtle)
                                        Image(systemName: "arrow.right").font(.system(size: 10))
                                        Text(issue.replacement).fontWeight(.semibold).foregroundColor(pal.text)
                                    }.font(.system(size: 15)).lineLimit(1)
                                }
                                Spacer()
                                if issue.kind == .spelling {
                                    Button { model.addToDictionary(issue) } label: {
                                        Image(systemName: "book.closed").foregroundColor(pal.subtle)
                                    }.buttonStyle(PressScale())
                                }
                                Button { model.apply(issue) } label: {
                                    Text("Accept").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                                        .padding(.horizontal, 10).padding(.vertical, 5)
                                        .background(Capsule().fill(Brand.accent))
                                }.buttonStyle(PressScale())
                            }
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(pal.card))
                            .transition(.opacity.combined(with: .move(edge: .leading)))
                        }
                    }
                }
            }
        }
        .padding(8)
    }
}

struct AssistantPanel: View {
    let model: KeyboardModel
    @ObservedObject var ui: UIState
    let pal: Palette

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Picker("", selection: $ui.tab) {
                    Text("Rewrite").tag(AssistantTab.rewrite)
                    Text("AI Write").tag(AssistantTab.ai)
                }
                .pickerStyle(.segmented)
                Button(action: model.closePanel) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 24)).foregroundColor(pal.subtle)
                }.buttonStyle(PressScale())
            }
            SourcePreview(kind: ui.sourceKind, text: ui.sourceText, pal: pal)
            if ui.tab == .ai {
                aiTab
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(WriteAction.toneSet) { a in actionChip(a) }
                    }
                }
                if ui.result == nil && !ui.busy {
                    ToneLine(model: model, tone: ui.tone, pal: pal)
                }
            }
            resultArea.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(14)
        .overlay(alignment: .bottom) {
            if ui.showTextPrefs && ui.tab == .ai { textPrefsSheet.transition(.move(edge: .bottom)) }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.9), value: ui.showTextPrefs)
    }

    func actionChip(_ a: WriteAction) -> some View {
        let on = ui.lastAction == a && (ui.busy || ui.result != nil)
        return Button { model.run(a) } label: {
            Label(a.title, systemImage: a.icon)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Capsule().fill(on ? Brand.accent : pal.card))
                .foregroundColor(on ? .white : pal.text)
        }.buttonStyle(PressScale())
    }

    func chip(_ title: String, icon: String?, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let i = icon { Image(systemName: i) }
                Text(title)
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Capsule().fill(on ? Brand.accent : pal.card))
            .foregroundColor(on ? .white : pal.text)
        }.buttonStyle(PressScale())
    }

    /// AI Write tab: Write | Reply + Text Preferences, the AI tools in your Feature Order, then the prompt.
    @ViewBuilder var aiTab: some View {
        HStack(spacing: 6) {
            WriteReplyPill(isReply: Binding(get: { ui.replyMode }, set: { model.setReplyMode($0) }), track: pal.card, text: pal.text)
            Spacer(minLength: 4)
            Button(action: model.toggleTextPrefs) {
                HStack(spacing: 4) {
                    Text(ui.textPrefs.tone.emoji)
                    Text("Text Preferences").lineLimit(1)
                    Image(systemName: "slider.horizontal.3")
                }
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 9).padding(.vertical, 6)
                .background(Capsule().fill(ui.showTextPrefs ? Brand.accentSoft : pal.card))
                .overlay(Capsule().stroke(ui.showTextPrefs ? Brand.accent : Color.clear, lineWidth: 1))
                .foregroundColor(pal.text)
            }.buttonStyle(PressScale())
        }
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(ui.toolOrder) { t in
                    chip(t.title, icon: t.icon, on: ui.activeTool == t && (ui.busy || ui.result != nil || ui.toolPicker != .none || !ui.synonymResults.isEmpty)) { model.useTool(t) }
                }
                Rectangle().fill(pal.subtle.opacity(0.4)).frame(width: 1, height: 22)
                ForEach(WriteAction.aiQuick) { a in actionChip(a) }
            }
        }
        if ui.toolPicker == .tone {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(WritingTone.allCases) { t in chip("\(t.emoji) \(t.title)", icon: nil, on: false) { model.changeTone(t) } }
                }
            }
        } else if ui.toolPicker == .translate {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Languages.all, id: \.self) { l in chip(l, icon: nil, on: l == ui.translateLanguage) { model.translate(to: l) } }
                }
            }
        } else if !ui.synonymResults.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Text("“\(ui.synonymWord)” →").font(.system(size: 12, weight: .semibold)).foregroundColor(pal.subtle)
                    ForEach(ui.synonymResults, id: \.self) { w in chip(w, icon: nil, on: false) { model.chooseSynonym(w) } }
                }
            }
        } else {
            HStack(spacing: 6) {
                Button { model.setPromptFocused(true) } label: {
                    HStack {
                        Image(systemName: ui.replyMode ? "arrowshape.turn.up.left.fill" : "sparkles").foregroundColor(Brand.accent)
                        Text(ui.prompt.isEmpty ? (ui.replyMode ? "Reply to the copied message (optional: what to say)" : "What should I write? e.g. ask for Friday off") : ui.prompt)
                            .foregroundColor(ui.prompt.isEmpty ? pal.subtle : pal.text).lineLimit(1)
                        Spacer()
                    }
                    .font(.system(size: 14))
                    .padding(.horizontal, 10).frame(height: 34)
                    .background(RoundedRectangle(cornerRadius: 17).fill(pal.card))
                }.buttonStyle(.plain)
                Button {
                    let p = ui.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
                    if ui.replyMode { model.replyWithPrefs(instruction: p) }
                    else if p.isEmpty { model.setPromptFocused(true) }
                    else { model.writeWithPrefs(p) }
                } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 28)).foregroundColor(Brand.accent)
                }.buttonStyle(PressScale())
            }
        }
    }

    var textPrefsSheet: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Text Preferences").font(.system(size: 15, weight: .bold)).foregroundColor(pal.text)
                Spacer()
                Button(action: model.toggleTextPrefs) {
                    Text("Done").font(.system(size: 14, weight: .semibold)).foregroundColor(Brand.accent)
                }.buttonStyle(PressScale())
            }
            ScrollView(showsIndicators: false) {
                TextPrefsForm(prefs: Binding(get: { ui.textPrefs }, set: { model.setTextPrefs($0) }), showType: true, text: pal.text, card: pal.card,
                              replyStyles: Binding(get: { ui.replyStyles }, set: { model.setReplyStyles($0) }))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(pal.background).shadow(color: pal.cardShadow, radius: 8, y: -2))
        .padding(.top, 6)
    }

    @ViewBuilder var resultArea: some View {
        if ui.busy && ui.result == nil {
            VStack(spacing: 8) {
                ProgressView()
                Text("Writing…").font(.system(size: 16, weight: .semibold)).foregroundColor(pal.subtle)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let r = ui.result {
            VStack(alignment: .leading, spacing: 10) {
                panelSection("Result", pal: pal)
                ScrollView {
                    Text(r)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(pal.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                }
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(pal.card).shadow(color: pal.cardShadow, radius: 1, y: 1))
                if ui.busy {
                    HStack { Spacer(); ProgressView().scaleEffect(0.8) }
                }
                ResultActions(pal: pal, replacePrimary: ui.sourceKind.isInField, enabled: !ui.busy,
                              onReplace: model.replaceWithResult, onInsert: model.insertResult,
                              onCopy: model.copyResult, onRetry: model.retry)
                if !ui.resultEngine.isEmpty {
                    Text(ui.resultEngine).font(.system(size: 12, weight: .medium)).foregroundColor(pal.subtle).lineLimit(2)
                }
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if let e = ui.errorText {
            Text(e).font(.system(size: 16, weight: .medium)).foregroundColor(.red).multilineTextAlignment(.center).padding(.horizontal)
        } else {
            VStack(spacing: 6) {
                Text(ui.tab == .rewrite
                     ? "Rewrites the selected text, or your draft in the field."
                     : (ui.replyMode
                        ? "Reply answers the selected text, your draft, or a copied message, using your Text Preferences."
                        : "Pick an AI tool, or type what to write. Uses the selected text or your draft."))
                    .font(.system(size: 15, weight: .medium)).foregroundColor(pal.subtle).multilineTextAlignment(.center)
                Text("Engine: \(AIService.engineSummary(allowNetwork: ui.fullAccess))")
                    .font(.system(size: 13, weight: .semibold)).foregroundColor(Brand.accent)
            }
            .padding(.horizontal)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        }.buttonStyle(PressScale())
    }
}

// MARK: Voice typing overlay (on top of the keys, never leaves the keyboard)

struct DictationOverlay: View {
    let model: KeyboardModel
    @ObservedObject var dict: DictationState
    let pal: Palette

    var body: some View {
        if case .error(let e) = dict.phase {
            errorView(e)
        } else {
            VStack(spacing: 8) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle().fill(Brand.accent.opacity(0.18))
                            .frame(width: 58, height: 58)
                            .scaleEffect(1 + dict.level * 0.6)
                        Circle().fill(Brand.accent).frame(width: 44, height: 44)
                        Image(systemName: "mic.fill").font(.system(size: 20, weight: .semibold)).foregroundColor(.white)
                    }
                    .animation(.spring(response: 0.18, dampingFraction: 0.6), value: dict.level)
                    WaveBars(levels: dict.levels, color: Brand.accent)
                        .frame(height: 40)
                }
                .padding(.horizontal, 12)
                .padding(.top, 6)

                ScrollViewReader { proxy in
                    ScrollView {
                        Text(transcriptText)
                            .font(.system(size: 17))
                            .foregroundColor(dict.transcript.isEmpty ? pal.subtle : pal.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .id("end")
                    }
                    .onChange(of: dict.transcript) { _ in proxy.scrollTo("end", anchor: .bottom) }
                }
                .frame(maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(pal.card))
                .padding(.horizontal, 10)

                HStack(spacing: 10) {
                    Button(action: model.cancelDictation) {
                        Text("Cancel").font(.system(size: 15, weight: .semibold)).foregroundColor(pal.text)
                            .padding(.horizontal, 16).padding(.vertical, 9)
                            .background(Capsule().fill(pal.card))
                    }.buttonStyle(PressScale())
                    Spacer()
                    Button { dict.polish.toggle() } label: {
                        Label("Polish", systemImage: dict.polish ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(dict.polish ? Brand.accent : pal.subtle)
                    }.buttonStyle(PressScale())
                    Spacer()
                    Button(action: model.finishDictation) {
                        HStack(spacing: 6) {
                            if dict.phase == .finishing { ProgressView().tint(.white) }
                            Text("Done").font(.system(size: 15, weight: .bold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 20).padding(.vertical, 9)
                        .background(Capsule().fill(Brand.accent))
                    }.buttonStyle(PressScale())
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            }
        }
    }

    var transcriptText: String {
        if !dict.transcript.isEmpty { return dict.transcript }
        switch dict.phase {
        case .starting: return "Starting the microphone…"
        case .listening: return dict.onDevice ? "Listening… (on-device)" : "Listening…"
        case .finishing: return "Finishing…"
        case .error: return ""
        }
    }

    func errorView(_ e: DictationError) -> some View {
        VStack(spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: e.isFullAccess ? "lock.shield" : "mic.slash.fill")
                    .font(.system(size: 22)).foregroundColor(Brand.accent)
                Text(e.message).font(.system(size: 13, weight: .medium)).foregroundColor(pal.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.top, 8)
            ScrollView {
                Text(e.detail)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(pal.subtle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(pal.card))
            .padding(.horizontal, 10)
            HStack(spacing: 8) {
                Button("Close", action: model.cancelDictation)
                    .font(.system(size: 14, weight: .semibold)).foregroundColor(pal.text)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Capsule().fill(pal.card))
                if !e.isFullAccess {
                    Button("Copy details") { model.copyDictationDetails(e) }
                        .font(.system(size: 14, weight: .semibold)).foregroundColor(pal.text)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Capsule().fill(pal.card))
                }
                Spacer()
                Button("Try again", action: model.startDictation)
                    .font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Capsule().fill(Brand.accent))
            }
            .padding(.horizontal, 10)
            // In-keyboard voice is the default. Offer the app Dictate tab only when it can't start.
            VStack(spacing: 4) {
                Button(action: model.micHandoff) {
                    Text("Dictate in the WriteWise app instead")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Capsule().fill(Brand.accent.opacity(0.92)))
                }.buttonStyle(PressScale())
                Text(e.isFullAccess
                     ? "Turn on Allow Full Access to dictate in the keyboard, or use the app and come back — the text will be inserted."
                     : "If in-keyboard voice typing isn't available, dictate in the app and come back — the text will be inserted.")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(pal.subtle)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
            }
            .padding(.top, 2)
            if !e.isFullAccess {
                Button { model.openApp("diagnostics") } label: {
                    Text("Open WriteWise > Mic diagnostics").font(.system(size: 11)).underline().foregroundColor(pal.subtle)
                }
                .padding(.bottom, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct WaveBars: View {
    let levels: [CGFloat]
    let color: Color

    var body: some View {
        GeometryReader { geo in
            HStack(alignment: .center, spacing: 3) {
                ForEach(Array(levels.enumerated()), id: \.offset) { _, l in
                    Capsule().fill(color.opacity(0.35 + 0.65 * Double(l)))
                        .frame(height: max(4, geo.size.height * l))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeOut(duration: 0.1), value: levels)
        }
    }
}
