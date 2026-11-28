# WriteWise Keyboard (iOS)

An open-source, on-device writing keyboard for iPhone by Bobby Media Co: live grammar and spelling fixes,
tone rewrites, AI writing and voice dictation. Independent project, not affiliated with Grammarly.

- Bundle ID: `com.bobbymedia.writewise` (keyboard: `com.bobbymedia.writewise.keyboard`)
- iOS 16+ (Apple on-device AI on iOS 26 with Apple Intelligence)
- Unsigned IPA built by GitHub Actions (`.github/workflows/build-ipa.yml`), sideload with Sideloadly or AltStore.

## Features
- Full QWERTY keyboard: shift / caps lock, numbers & symbols, repeating delete, globe, return label, haptics, click sound, dark & light.
- Suggestion bar: live spelling (UITextChecker) and rule-based grammar fixes as tap-to-fix cards with a colored count badge.
- Autocorrect (undo with backspace), word predictions, double-space period, personal dictionary (long-press space to add).
- Rewrite: Improve, Shorten, Formal, Casual, Friendly, Confident, Fix all — offline rules always work, Apple Intelligence or your API when available.
- AI Write panel: prompt box typed with the keyboard's own keys, Write a reply, Compose, Improve, Shorten, Lengthen, tones, Summarize, Translate, Fix grammar, with Insert / Replace / Retry.
- Voice: mic button tries in-keyboard recognition (Full Access), else opens the app (`writewise://dictate`) for on-device dictation with live transcript, waveform and polish; the keyboard inserts the result when you come back.
- AI backends: Apple Foundation Models (on-device) or any OpenAI-compatible API (Groq, OpenRouter, OpenAI, Ollama, LM Studio presets).

## Build
Push to `main` or run the workflow manually; download the `WriteWise-ipa` artifact.
