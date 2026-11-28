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

## Tests
`swift test` runs the dictation, autocorrect and AI Reply unit tests (also run in CI before the IPA build).

## Build
Push to `main` or run the workflow manually; download the `WriteWise-ipa` artifact.

## Credits
- In-keyboard microphone capture adapted from [stephancill/ios-keyboard-dictation](https://github.com/stephancill/ios-keyboard-dictation) (MIT License).
- Emoji list generated from the Unicode `emoji-test.txt` 14.0 data file (Unicode License).
- Autocorrect word list derived from [hermitdave/FrequencyWords](https://github.com/hermitdave/FrequencyWords) (code MIT; word-frequency data CC BY-SA 4.0, from OpenSubtitles). `Shared/words_en.txt` is the top 30,000 lowercase English words from `en_50k.txt` and is shared under CC BY-SA 4.0.
