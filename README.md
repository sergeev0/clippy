# Clippy Voice for macOS

This fork adds a macOS voice mode to [Felix Rieseberg’s Clippy](https://github.com/felixrieseberg/clippy). The native app uses the original resting image and icon. The original Electron app still supports animated Clippy and local models. Voice mode has a separate chat and uses your **ChatGPT sign-in through Codex**. It needs internet access and uses your plan’s Codex allowance.

## Run it

On macOS 14 or newer with Xcode Command Line Tools, run the following from the repository root. No npm dependencies or local model are needed for the native app.

```sh
bash tools/build-voice.sh
open "out/Clippy Voice.app"
```

The build produces a locally signed app for your Mac. To keep it, drag it to Applications. It uses Codex bundled with ChatGPT for Mac when available, then looks for the standalone CLI in common Homebrew and user install locations. If prompted about authentication, run `codex login` in Terminal and choose ChatGPT. See [Codex authentication](https://developers.openai.com/codex/auth/) and [noninteractive mode](https://developers.openai.com/codex/noninteractive/). No API key is needed. A CLI session signed in with a key is refused.

For the full Electron app, run `npm ci` and `npm start` on a Mac with the same build tools, then choose **File → Talk to Clippy with Codex…**. Quitting Voice returns to local chat. You can also use `npm run voice` on its own.

## Talk and listen

- Click **Talk** or use **Option–Shift–Space**. Allow **Speech Recognition** and **Microphone** when prompted. Wait for “Listening…” and ask a question. Pause for about 1.6 seconds to send, or click Send. The microphone stops after 12 seconds without speech or after 55 seconds total.
- Choose **Balloon**, **Voice**, or **Both** in the middle button. Voice hides the balloon during playback. Click Clippy to interrupt or show the last answer. Use **Options → Read last answer aloud** to repeat it.
- **Options → Dictation language** includes English, Spanish, Russian, French, German and Italian. Speech output uses an installed macOS voice for the detected answer language. A missing voice falls back to text.
- **Options → Review before sending** lets you finish dictation with Done, edit, then press Return. A typed draft always triggers review. You can also just type and press Return.
- Drag Clippy to move him. Click to toggle the balloon. Right-click for options. Escape cancels the current activity or hides the balloon. **⌘T** toggles talk, **⌘N** clears the conversation, **⌘0** shows the balloon and **⌘Q** quits. Disable the global shortcut in Options if it conflicts with another app.

## Privacy and troubleshooting

Dictation stays on the Mac by default. If a language is unavailable, install it in **System Settings → Keyboard → Dictation**, change the language, or opt into **Allow Apple online recognition**. That option lets Apple process audio. Check **Privacy & Security → Microphone** and **Speech Recognition** if you previously denied access.

Clippy sends text and up to eight earlier question/answer pairs to OpenAI through a fresh `codex exec` process. It passes input over stdin, requests an ephemeral read-only session in an empty temporary directory and disables shell tools, web search, hooks, apps and subagents. The app keeps the conversation in memory and saves preferences and position. Codex and OpenAI have their own logging, usage and retention policies. The original offline-only description below applies to upstream local-model chat.

Run `bash tools/test-voice.sh` for offline checks using a simulated CLI. For a live smoke test, ask “What’s 17 times 23?”, follow with “Add 9 to that,” and verify 391 then 400. Test the microphone separately by turning on review, dictating a question and pressing Escape to cancel before sending.

---

# Clippy

[Clippy](https://felixrieseberg.github.io/clippy/) let's you run a variety of large language models (LLMs) locally on your computer while sticking with a user interface of the 1990s. Through Llama.cpp, it supports models in the popular GGUF format, which is to say most publicly available models. It comes with one-click installation support for Google's Gemma3, Meta's Llama 3.2, Microsoft's Phi-4, and Qwen's Qwen3.

It's a love letter and homage to the late, great Clippy, the assistant from Microsoft Office 1997. The character was designed by illustrator Kevan Atteberry, who created more than 15 potential characters for Microsoft's Office Assistants. This app is not affiliated, approved, or supported by Microsoft. Consider it software art. If you don't like it, consider it software satire.

It is also meant to be a reference implementation of [@electron/llm](https://github.com/electron/llm), hoping to help other developers of Electron apps make use of local language models.

## Features

- Simple, familiar, and classic chat interface. Send messages to your models, get a response.
- Batteries included: No complicated setup. Just open the app and chat away. Thanks to llama.cpp and `node-llama-cpp`, the app will automatically discover the most efficient way to run your models (Metal, CUDA, Vulkan, etc).
- Custom models, prompts, and parameters: Load your own downloaded models and play with the settings.
- Offline, local, free: Everything runs on your computers. The only network request Clippy makes is to check for updates (which you can disable).

## Non-Features

Countless little chat apps for local LLMs exist out there. Many of them are likely better - and that's okay. This project isn't trying to be your best chat bot. I'd like you to enjoy a weird mix of nostalgia for 1990s technology paired with one the most magical technologies we can run on our computers in 2025.

## Downloading More Models

Clippy supports (thanks to Llama.cpp) most GGUF models. You can find GGUF models in plenty of online sources - I tend to go with models quantized by [TheBloke](https://huggingface.co/thebloke) or [Unsloth](https://huggingface.co/unsloth).

## Acknowledgements

Thanks to:

- I am so grateful to Microsoft - not only for everything they've done for Electron, but also for giving us one of the most iconic characters and designs of computing history.
- [Kevan Atteberry](https://www.kevanatteberry.com/) for Clippy
- [Jordan Scales (@jdan)](https://github.com/jdan) for the Windows 98 design
- [Pooya Parsa (@pi0)](https://github.com/pi0) for being the (as far as I know) person to extract the length of each frame from the Clippy spritesheet.
- [node-llama-cpp](https://github.com/withcatai/node-llama-cpp) for squeezing llama.cpp into Node.js
