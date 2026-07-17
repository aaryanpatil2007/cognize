<p align="center">
  <img src="cognizelogo.jpg" alt="Cognize logo" width="220" />
</p>

<h1 align="center">Cognize</h1>

<p align="center">
  A private, on-device AI copilot for your Mac — it can see your screen, listen to your voice, and answer instantly from a Spotlight-style panel. Runs 100% locally with Ollama by default; no data leaves your machine unless you opt in to a cloud model.
</p>

---

## Install (one command)

Paste this into Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/aaryanpatil2007/cognize/main/get.sh | zsh
```

That's it. The installer will:

1. Download the source to `~/cognize` and build the app (needs the free Xcode Command Line Tools — it prompts you if they're missing).
2. Assemble and code-sign `Cognize.app` with a stable local certificate, so macOS remembers your permission grants across updates.
3. Install it to **/Applications**.
4. Set up the **local AI engine** automatically: installs [Ollama](https://ollama.com) if needed, starts it, and downloads a vision model sized to your Mac's RAM (32 GB+ → `qwen2.5vl:32b`, 12 GB+ → `qwen2.5vl:7b`, otherwise `minicpm-v`).
5. Launch Cognize.

Prefer to do it manually?

```sh
git clone https://github.com/aaryanpatil2007/cognize.git
cd cognize
./install.sh
```

### First launch

macOS will ask for a few permissions the first time you use each feature:

- **Screen Recording** — so Cognize can see what's on your screen when you ask about it.
- **Microphone & Speech Recognition** — for voice questions.

Grant them in the prompts (or in System Settings → Privacy & Security), and you're set.

## What Cognize does

Cognize lives in your menu bar and gives you an AI that has real context about what you're doing:

- **⌥ Space — Spotlight for AI.** A floating, Spotlight-style ask bar. Type a question and get a streamed answer in a resizable floating canvas that keeps the whole conversation. Follow-ups stay in the same thread.
- **⌘⌥ G — Assistant panel.** A full chat panel with your conversation history, past chats, and a dashboard.
- **⌘⌥ S — Ask about your selection.** Select text anywhere, hit the hotkey, and ask about it.
- **Hold ⌥ to talk.** Push-to-talk voice input with on-device speech recognition, plus spoken answers.
- **Screen awareness.** Cognize can capture and understand your screen (and recent screen history) so you can ask "what am I looking at?", "summarize this page", or "fix this error".
- **Local-first AI.** Uses Ollama vision models running entirely on your Mac — private by default. Optionally plug in your own OpenAI or Anthropic API key from the dashboard to use cloud models instead.
- **Built-in knowledge tools.** Live web search, Wikipedia, Hacker News, arXiv, dictionary, currency conversion, weather, and a calculator — the model calls them when your question needs fresh facts.
- **Memory.** Remembers useful facts across conversations so answers get more personal over time.
- **Nice touches.** Markdown and LaTeX math rendering, dark-panel design with hand-drawn fonts, fully re-bindable hotkeys, and a model manager for downloading/switching Ollama models.

All hotkeys are configurable in the app's settings.

## Requirements

- macOS 14 (Sonoma) or newer, Apple Silicon or Intel
- Xcode Command Line Tools (free; the installer prompts you)
- ~5–20 GB of disk for the local AI model, depending on which one is pulled

## Privacy

By default everything — screen captures, voice, chats, memory — is processed on your Mac by a local model and stored locally. Cloud models (OpenAI / Anthropic) are strictly opt-in and use your own API key. The built-in knowledge tools only send the specific search query you ask about.

## Building from source / development

```sh
git clone https://github.com/aaryanpatil2007/cognize.git
cd cognize
./build.sh        # builds and signs Cognize.app in the repo folder
open Cognize.app
```

`build.sh` produces the app bundle without installing to /Applications or touching Ollama — handy for development. The app is plain Swift (SwiftUI + AppKit) built with SwiftPM; the only dependency is [SwiftMath](https://github.com/mgriebling/SwiftMath) for LaTeX rendering.

## Uninstall

```sh
rm -rf /Applications/Cognize.app ~/cognize
```

Optionally remove Ollama and its models too: `brew uninstall ollama && rm -rf ~/.ollama`.

## License

MIT
