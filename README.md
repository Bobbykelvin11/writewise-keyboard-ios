# WriteWise Keyboard (iOS)

An open-source, on-device writing keyboard for iPhone by Bobby Media Co: live grammar and spelling fixes,
tone rewrites, AI writing and voice dictation. Independent project, not affiliated with Grammarly.

- Bundle ID: `com.bobbymedia.writewise` (keyboard: `com.bobbymedia.writewise.keyboard`)
- iOS 16+ (Apple on-device AI on iOS 26 with Apple Intelligence)
- Unsigned IPA built by GitHub Actions (`.github/workflows/build-ipa.yml`), sideload with Sideloadly or AltStore.

## Features
- Full QWERTY keyboard: shift / caps lock, numbers & symbols, repeating delete, globe, return label, haptics, click sound. Light-first look (Theme: System / Light / Dark).
- Suggestion bar: live spelling (UITextChecker) and rule-based grammar fixes as tap-to-fix cards with a colored count badge.
- Automatic autocorrect on space/punctuation (frequency word list + UITextChecker + keyboard-neighbour scoring), the pending fix highlighted in the middle slot, backspace right after reverts it (and stops re-correcting that word). Never touches personal-dictionary words, names, ALL-CAPS, URLs, emails or numbers. Auto-capitalization, i → I, contractions (dont → don't).
- Rewrite: Improve, Shorten, Formal, Casual, Friendly, Confident, Fix all — offline rules always work, Apple Intelligence or your API when available.
- AI Write panel: prompt box typed with the keyboard's own keys, Write a reply, Compose, Improve, Shorten, Lengthen, tones, Summarize, Translate, Fix grammar, with Insert / Replace / Retry.
- Voice typing inside the keyboard (Full Access): iOS blocks AVAudioEngine in keyboard extensions (error 561145187), so audio is captured by WebKit (`getUserMedia` in a 1×1 hidden web view) as 16 kHz PCM and fed to Apple Speech (on-device when supported), with a WAV-file fallback, step-by-step error details and a Mic diagnostics screen in Setup.
- AI backends: Apple Foundation Models (on-device) or any OpenAI-compatible API (Groq, OpenRouter, OpenAI, Ollama, LM Studio presets).

- Voice typing never loses words: pauses, recognizer restarts and errors only start a new segment (`Shared/DictationAccumulator.swift`, unit-tested with `swift test`); the text stays until Done.
- iOS key metrics (44 pt keys, 6 pt / 11 pt gaps, 5 pt corners), letters commit on touch-up with the balloon following your finger, bold labels.

- Zero-lag typing: letters are typed on touch-down (sliding to another key swaps the letter), no text-proxy reads or spell-checking on the key path (cached context; autocorrect is computed in the background and applied within 150 ms or skipped), per-key timing via os_signpost.
- AI Reply button: three reply options (Friendly / Short / Professional) for the message you copied, streamed from Apple's on-device model, then your API, then quick templates.
- Voice typing polish only fixes punctuation/capitals and drops um/uh — it never changes your words (`Shared/DictationPolish.swift`, unit-tested); duplicate words across recognition segments are removed.

- v1.5: bigger keys (Key size: Normal 44 pt / Large ~49 pt, the default / Extra large ~54 pt), uppercase bold key caps, return icon, toolbar tools in white circles. Hold the W badge for in-keyboard settings (key size, theme, autocorrect, labels, emoji suggestions).
- Emoji keyboard: smiley key next to 123, Recently Used + 8 categories (Unicode 14 emoji, `Keyboard/emoji.txt`), paged horizontal grid, category tabs, ABC and repeating delete, skin tones on long-press (remembered per emoji), emoji suggestions in the bar (love → ❤️, haha → 😂).
- AI Reply v2: pick up to 4 of 7 styles (Romantic, Keep it going, Friendly, Detailed, Flirty, Short, Professional; default Romantic / Keep it going / Friendly / Detailed). Written as you, length matched to the message, with a rolling conversation memory on the phone (copied messages + replies you insert, "Clear chat"), an instruction box ("make it sweeter", "ask her out") and Regenerate. Apple on-device model (streaming) → your API → templates (`Shared/ReplyCore.swift`, unit-tested).
- Autocorrect while typing: the fix is worked out after every key, shown highlighted in the middle slot while you type and applied the moment you press space/punctuation (late results up to 600 ms are still applied, re-typing anything typed after). Backspace undoes it (`Shared/SpellCore.swift`, unit-tested on teh, recieve, becuase, wierd, adn, im, dont, thier, alot, tomorow and more).

- v1.6: **live autocorrect while you type** — the raw letters you typed are re-decoded after every key on a background queue (`Shared/LiveCorrect.swift`): known typos (teh → the, dont → don't) are fixed the moment the last letter lands, slips are fixed mid-word (recie → recei… → receive) and an early guess is repaired by later letters. Anything that is a real word or the start of a common word is never touched (unit test: the 8,000 most common words typed letter by letter never change). One backspace undoes a fix and ignores that word; the corrected word flashes green in the bar. Sentence starts are capitalized; space/punctuation still runs the full spell-check pass.
- v1.6 look: soft light-grey tray, white rounded keys with hairline borders and soft shadows, green #15C47E accent (badge, highlights, return key, active shift), press-in key animation, SF Pro, light/dark following the iPhone by default. Suggestion bar: grammar chip (a/an, their/there, its/it's, repeated words, capitals) with a green underline + predictions; next-word predictions from a bundled bigram list (`Shared/bigrams_en.txt`).
- v1.7 (performance only, look and features unchanged): every key now inserts its text before any haptic, highlight or pop-up work; screen-edge gesture delays are switched off so edge keys (q, a, p, l, shift, delete) land on touch-down; the suggestion bar / grammar check runs latest-wins on a background queue from the cached context (no host-text read per key, ~50 ms coalescing, only changed fields are applied); stale live-autocorrect and spelling work is dropped before it runs (`Shared/TypingPipeline.swift`, with race and coalescing tests); shift changes relabel only the keys that change, with cached SF Symbols; word lists load ~6-17x faster and every engine is warmed off the main thread when the keyboard opens; personal-dictionary lookups are cached; 120 Hz ProMotion enabled.
- v1.8 settings (in the app and the keyboard — hold the W badge): Emoji Key, Suggest Emojis, Synonyms (long-press a word in the bar; bundled offline thesaurus `Shared/thesaurus_en.txt`, 165 KB), Show Synonyms After Delay, Swipe Typing (glide decoder `Shared/SwipeDecoder.swift` with a green trail and alternatives in the bar), Delete Swipe by Word, Completions Bar, Inline Completions (grey word ending in the bar), Auto-Capitalization, Enable Caps Lock, Autocorrection, Undo Autocorrection (off by default), Smart Formatting (math 12*3= → 36, units 5 km → 3.11 mi, phone numbers, dates), Character Preview, Show Lowercase Keys, Sound & Haptic Feedback (Use System Settings), “.” Shortcut and Personalized Corrections (learned on this iPhone only). Third-party data notices: THIRD_PARTY_NOTICES.md.
- v1.8 AI tools: the keyboard's AI Write tab has a green Write | Reply switch with Text Preferences (Email or Text Message; Short, Medium or Long; 12 writing tones) and 8 AI tools — Reply, Tone Changer, Continue Text, Check Grammar, Ask AI, Translate, Paraphrase, Find Synonyms — in the order you set on the Feature Order screen (app Settings > AI tools, or hold the W badge in the keyboard). The app home has In-app Features: Ask AI (a chat) and Email Writer, both with Copy and Share. Every tool uses Apple on-device AI first, then your own key, then offline rules where possible (`Shared/AITools.swift`).
- v1.9: the keyboard's AI Reply panel keeps all existing styles and adds the sparkles icon ("the stars") on the Reply button and header, plus a row of the other 7 Feature Order tools (Tone Changer, Continue Text, Check Grammar, Ask AI, Translate, Paraphrase, Find Synonyms) with the same green SF Symbols. Generate a reply, tap a tool to change the selected draft (or the copied message, e.g. Translate), then tap the card to insert.
- On-device intelligence uses Apple's UITextChecker + frequency word and bigram lists (tiny, fast, within the keyboard extension memory limit) and Apple Foundation Models for AI features; no Core ML model is bundled.

## Tests
`swift test` runs the dictation, autocorrect and AI Reply unit tests (also run in CI before the IPA build).

## Build
Push to `main` or run the workflow manually; download the `WriteWise-ipa` artifact.

## Credits
- In-keyboard microphone capture adapted from [stephancill/ios-keyboard-dictation](https://github.com/stephancill/ios-keyboard-dictation) (MIT License).
- Next-word list (`Shared/bigrams_en.txt`) counted from OpenSubtitles 2018 English (via OPUS, opus.nlpl.eu; P. Lison and J. Tiedemann, 2016), shared under CC BY-SA 4.0 like the word list.
- Emoji list generated from the Unicode `emoji-test.txt` 14.0 data file (Unicode License).
- Autocorrect word list derived from [hermitdave/FrequencyWords](https://github.com/hermitdave/FrequencyWords) (code MIT; word-frequency data CC BY-SA 4.0, from OpenSubtitles). `Shared/words_en.txt` is the top 30,000 lowercase English words from `en_50k.txt` and is shared under CC BY-SA 4.0.
