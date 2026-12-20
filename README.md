<p align="center">
  <img src="docs/images/openskydive.jpg" width="100%" alt="OpenSkydive by Open Dev Society. The microphone expands from the camera notch." />
</p>

<p align="center">
  <a href="https://github.com/Open-Dev-Society/OpenSkydive/actions/workflows/macos.yml"><img alt="macOS build and tests" src="https://github.com/Open-Dev-Society/OpenSkydive/actions/workflows/macos.yml/badge.svg" /></a>
  <a href="#install"><img alt="macOS 26 or later" src="https://img.shields.io/badge/macOS-26%2B-1c2535?logo=apple" /></a>
  <a href="#how-it-works"><img alt="Swift and SwiftUI" src="https://img.shields.io/badge/Swift-SwiftUI-f05238?logo=swift&amp;logoColor=white" /></a>
  <a href="LICENSE"><img alt="AGPL version 3" src="https://img.shields.io/badge/license-AGPLv3-225ad6" /></a>
</p>

<p align="center">
  <a href="https://openskydive.opendevsociety.org/"><strong>Website</strong></a> ·
  <a href="https://openskydive.opendevsociety.org/#demo">Interactive demo</a> ·
  <a href="https://openskydive.opendevsociety.org/compare/">Compare alternatives</a> ·
  <a href="#install"><strong>Install</strong></a> ·
  <a href="#first-run">First run</a> ·
  <a href="#choose-your-ai">AI providers</a> ·
  <a href="docs/guide.md">User guide</a> ·
  <a href="docs/feature-coverage.md">Feature coverage</a> ·
  <a href="CONTRIBUTING.md">Contribute</a>
</p>

# OpenSkydive

**Teach your Mac how you speak.** Save a spelling correction, name a group of apps and open it tomorrow by voice or text. OpenSkydive is a native SwiftUI assistant that lives in the Mac notch. It can find text on a page, type into a focused field, click a labeled control, or point to something you can't find.

> “Remember my setup is Notes then Calculator.”<br>
> “Open my setup.”<br>
> “What do you remember?”

This example runs locally without a provider account. [Install from source](#build-from-source) · [See how memory works](docs/guide.md#memory)

OpenSkydive can open the browser and point to a uniquely labeled button locally. When a request needs context, it asks your chosen model for the next step. You can use Apple Intelligence, run a model through Ollama, or connect an existing AI account.

[Open Dev Society](https://github.com/Open-Dev-Society) builds OpenSkydive independently. The project takes inspiration from [OpenAI’s Skydive](https://openai.com/index/meet-skydive/). The current source build transcribes speech on the Mac and can keep a selected window live for the next step or follow-up question.

**[Download the early preview for Apple silicon](https://github.com/Open-Dev-Society/OpenSkydive/releases/download/v0.1.0-preview.2/OpenSkydive-0.1.0-preview-arm64.dmg)** · macOS 26+ · 11 MB · [Release notes](https://github.com/Open-Dev-Society/OpenSkydive/releases/tag/v0.1.0-preview.2) · [SHA-256](https://github.com/Open-Dev-Society/OpenSkydive/releases/download/v0.1.0-preview.2/OpenSkydive-0.1.0-preview-arm64.dmg.sha256)

**This preview is ad-hoc signed and has no Apple notarization. macOS may block the first launch.** Supervise actions. Support varies by app, model, language, and the controls macOS exposes.

## Watch a task run

<p align="center">
  <img src="docs/images/memory.gif" width="100%" alt="The notch accepts an app setup, recalls it after a fresh session and forgets it on request." />
</p>

[16-second walkthrough](docs/images/memory.mp4) rendered from the app’s views with sample data.

**Control–Option–T** opens or closes typing. You can also click the keyboard button while listening. Switching to typing stops the microphone. Return runs the command and Shift–Return adds a line.

**Control–Option–V** starts or stops voice. You can also hover over the notch or press **Control–Space** and choose **Click to speak**. The floating waveform shows the transcript and listening status, including in full screen. Ask follow-ups without restarting the mic. With spoken replies on and echo cancellation available, speaking interrupts playback. Speech is transcribed on the Mac. Your selected AI may receive the resulting text.

Navigation uses the active app. Say **Go to home** while browsing X in Vivaldi to stay in the same tab, or say **Launch the Home app** to open Apple Home. It tries a visible matching control before planning with your selected AI. Claude profiles with an empty model field use Sonnet 5.5. If Claude reaches its usage limit, supported Macs can answer or plan from readable controls using Apple Intelligence.

Open **Conversation → Conversation History** to search, resume, or delete past conversations. History is stored on this Mac and can be turned off in that window. OpenSkydive sends recent context only to the conversation’s selected AI when it needs model help. References such as **last time** can bring in a short excerpt from an earlier chat on the same profile. Setup for personal preferences and voice corrections remains under **Personal AI → Memory**.

When an action needs review, choose **Continue** or **Cancel** in the on-screen review card.

For debugging, open **Workspace → Show Run Inspector**. It shows the current voice transcript or typed command, the app or site chosen for it, and the actions as they happen. A checkmark means OpenSkydive verified that step. **Sent** means it delivered the action and could not verify the result. The inspector keeps the latest run in memory.

Tasks keep their original app and window when you switch away. The connected browser also keeps the task’s tab. When a desktop action needs macOS keyboard or pointer input, the inspector shows which window or tab it is waiting for. Use **Cancel task** to stop a run.

Click the waveform to stop listening. Accepted tasks continue. While OpenSkydive works, say **Actually, scroll up** to change direction at the next safe point. The floating bar’s square stop button cancels the task and queued requests while keeping the mic on. You can also say **Cancel task**. **Esc twice** stops both the microphone and pending work.

The pointer follows your mouse while you speak and moves to controls when a task runs. Hover to see the current phrase or task. Progress and answers appear on the desktop. Try **Explain this page**, then **What does number two do?**

**Memory** stays on this Mac. By default, direct preference statements and pairs of app launches you request can be saved. Review or turn off learning in **Personal AI → Memory**. Sharing saved preferences or the broader list of running apps with an external planner is opt-in.

## Install

On Apple silicon with macOS 26 or later, see [installation and trust notes](https://openskydive.opendevsociety.org/install/) and the [available previews](https://github.com/Open-Dev-Society/OpenSkydive/releases). The compact preview uses macOS speech out of the box. Add Whisper or Caramel-2 whenever you need them. The connected Vivaldi integration requires Node.js and Vivaldi.

### Build from source

Use a Mac running **macOS 26 or later**, Xcode with the macOS 26 SDK or newer, Git, and Node.js with npm. Node 24 is a good starting point. Python 3 is needed for the main tests. Apple Intelligence is optional unless you use the on-device planner.

```sh
git clone https://github.com/Open-Dev-Society/OpenSkydive.git
cd OpenSkydive
npm ci
npm run build
npm start
```

The build creates `build/OpenSkydive.app`. After the first build, you can open OpenSkydive from Finder or run `npm start` again.

The first install needs internet access. The pinned `agent-desktop` package downloads its platform helpers during installation. Review [the dependencies](THIRD_PARTY.md) before granting desktop access.

### Local Whisper voice mode

The compact installer includes the Whisper engine. Choose **OpenSkydive → Preferences → Transcription → Download Whisper Turbo (574 MB)**. The app checks the file before installing it and uses Whisper starting with the next voice session.

To add the Whisper engine and [Whisper large-v3-turbo](https://huggingface.co/openai/whisper-large-v3-turbo) from source, install CMake and run the following from your checkout:

```sh
brew install cmake
bash Scripts/install-whisper.sh
npm start
```

The script downloads a checksum-verified 574 MB model and builds a pinned [whisper.cpp](https://github.com/ggml-org/whisper.cpp/tree/v1.9.6) worker with Metal. Select **Transcription** in the menu bar to switch engines. Whisper can start decoding a short command during the pause and waits for the pause to settle before delivering it. If speech resumes, it discards that early result. This follows [Opensky’s published voice approach](https://github.com/saadkamal/opensky/blob/main/docs/fast-voice.md). Microphone access starts only when you start voice.

If a name keeps coming out wrong, type **Voice correction Tare means Taare** once. Then say **Search for Taare in Spotify**. Inspect or remove the spelling under **Personal AI → Memory → Voice corrections**. The dictionary stays on this Mac. Corrected requests can still reach your selected AI and the app you ask to search.

### Local Caramel-2 voice

[Caramel-2](https://github.com/naklecha/caramel-2) streams spoken replies offline in either of two English voices. On Apple silicon, install `uv` and allow about 4 GB of disk space for the download and local runtime. If you installed the compact preview in Applications, run:

```sh
brew install uv
bash "/Applications/OpenSkydive.app/Contents/Resources/setup-caramel.sh"
```

From a source checkout, use the same setup script in the repository:

```sh
bash Scripts/setup-caramel.sh
```

Open **Preferences → Spoken replies → Reply voice** in the menu bar, select either Caramel voice and choose **Play voice sample**. Select **Voice requests** or **All replies** to have the app speak automatically. **Off** keeps automatic replies silent. Replies use the system voice if Caramel cannot start. During playback, microphone audio is held out of recognition and resumes after the reply finishes. Use **Stop speaking** to interrupt playback and keep listening.

## First run

### Local Swooplet

Swooplet is an optional on-device model for selecting controls and answering short questions. To install it from a source checkout, run `bash Scripts/setup-swooplet.sh`, then select **Swooplet · Local** from **Personal AI**. Add `--with-vision` to include the optional screenshot weights and enable the screenshot option for the profile. From an installed app, use the same script in `/Applications/OpenSkydive.app/Contents/Resources`. macOS grants are still required to see or act on the desktop.


1. Hover over the notch or press **Control–Space** and click the microphone. Allow microphone and speech access if macOS asks.
2. Say **Open Downloads**. The folder opens while the mic stays on. Click the waveform to turn the mic off before continuing setup.
3. Open an empty document in TextEdit, put the caret in it, then choose **Device Control and Data Access** in the OpenSkydive menu. Enable the running app in System Settings. Return to the document.
4. Start listening again. Say **“Type pick up the library books at four.”** Check the document. The direct typing command leaves Return to you.
5. For a task that needs reasoning, choose **Personal AI** in the menu, select a provider, and use **Save & use**.

The microphone can pick up nearby voices. Turn it off when you finish. Stopping a task cannot undo input already sent.

## What to try

| Say | What to expect |
| --- | --- |
| **Search Taare in Spotify** | Opens search results in the installed Spotify app. Uses Spotify’s website if the app is missing. |
| **Search for invoices in Finder** | Brings Finder forward and looks for a search field. Stops if the field cannot be identified. |
| **Which windows are open?** | Lists windows locally. Try **Switch to the window called Project Plan** to focus a unique title. |
| **In Finder, click Search** | Checks that Finder came forward before looking for a control. |
| **Browser** or **Open browser** | Brings your default browser forward. If OpenSkydive can verify it’s already in front, it tells you. |
| **Open x.com here** | Tries the current Vivaldi tab, with a direct browser URL handoff as a fallback. |
| **Open Wi-Fi settings** | Opens the requested pane without changing a setting. |
| **Enter 50 divided by 2 in Calculator** | Clears Calculator’s current entry, sends the expression, and tries to verify the displayed result. |
| **Find privacy on this page** | Opens Find in the foreground app and checks for an editable field before entering the search. |
| **Type Blue sky into the Search field** | Locates a uniquely labeled field. Leaves Return to you. |
| **Type jazz then click Play** | Types into the focused field, reads the window again and looks for a unique Play control. |
| **Open TextEdit and make a new document and type Hello** | Waits for a new document in TextEdit before typing. A system dialog can interrupt this sequence. |
| **Play the first song** | Looks for Play inside the first visible result. Checks for Pause on the same result before reporting playback. |
| **Click Preview next to Report.pdf** | Matches a named row and its button, even if other rows also have Preview buttons. |
| **Label the Search field with Start here** | Draws a click-through note and outline beside the field. |
| **Annotate this screen** | Draws up to four numbered arrows beside visible controls or text in the front window. This runs locally. Say **Clear annotations** to remove them. |
| **Click number two** | Rechecks the numbered control in the same window before clicking. Text recognized from pixels is for orientation only. |
| **Circle the Play button in red** | Draws over a matching control. Try **Draw a blue arrow to the Play button** too. |
| **Write Start here at the top left in yellow on black** | Places temporary text over the window. Use **Type** to enter text in an editable field. |
| **Draw a clock showing three o’clock in the center of my screen** | Asks the selected model for a temporary drawing. The renderer only accepts shape and text instructions. |
| **Summarize this window in cards** | Asks the selected AI for up to five read-only annotations. Say **Clear cards** to dismiss them. |
| **Scroll** or **Next reel** | Moves the indicator to the window center and scrolls smoothly. A reel gets a longer scroll. |
| **Click the Explore button** | Finds a visible Explore control. Also recognizes “expore”. |
| **Add a prompt saying Blue sky** | Enters a draft into a recognized prompt field without submitting it. |
| **Like this post** or **Click the Like button** | Looks for one visible Like button and checks whether the post is already liked. |
| **Like the first tweet** | Selects the first visible Like control, including one shown as a checkbox with a count. Say “second” or “third” to pick another post. |
| **Scroll and like the first post about agents** | Looks through the current view and up to five scrolls for an article containing “agents”. Checks the Like state after clicking. |
| **Find the best video on screen and play it** | Asks the selected provider to choose among visible video titles when there are multiple candidates. |
| **Point to Play** | Marks the matching control so you can inspect it first. |
| **What text can you see in this window?** | Uses accessible labels and optional local text recognition. |

**How OpenSkydive chooses an app.** A named destination takes priority over the foreground app. For follow-ups, a plain search uses the active non-browser app. Say **Search the web for…** to request a web search. [How app and window context works](docs/guide.md#app-and-window-context)

**Likes affect your account.** An explicit Like command can act immediately. Enable **Review every step** to confirm first. [Feed commands and limits](docs/guide.md#feed-commands)

For Vivaldi, ordinary requests use your installed browser. **Open connected Vivaldi window** starts a separate, temporary profile that can read and operate page controls through Playwright. Your normal tabs, cookies, and sign-ins stay separate. Closing that session discards the temporary profile.

## Choose your AI

Open **Personal AI** with the sliders button. Profiles remember a provider, model, and optional endpoint. **Test connection** sends a synthetic prompt and can consume provider credits. It omits desktop content.

| Profile | What you need | What it can receive |
| --- | --- | --- |
| On Device | Apple Intelligence enabled on a supported Mac | Text processed locally, including optional OCR |
| ChatGPT · Codex | A signed-in `codex` CLI | Text and optional images |
| Claude | A signed-in Claude Code CLI | Text and optional images |
| Antigravity | A configured `agy` CLI | Text |
| OpenCode | A configured `opencode` CLI | Text |
| Ollama | A running server and a local model | Text at your configured endpoint |
| Custom API | A chat-completions endpoint, model ID, and optional key | Text at your configured endpoint |

CLI profiles use the tool’s active login. For Ollama, the default endpoint is `http://127.0.0.1:11434/v1`. Other endpoints require HTTPS unless they use loopback HTTP. API keys use the macOS Keychain. See the [provider guide](docs/guide.md#personal-ai) for setup details.

## What can it see and do?

<img align="right" width="310" src="docs/images/review.jpg" alt="Optional Review every step mode showing a proposed TextEdit action" />

**Device control** lets OpenSkydive read controls and send input. This is broad access. In some macOS versions the setting is named **Accessibility**. Use **Show in Finder** to identify the exact copy you launched.

**Screen Recording** enables visual features. With **Read active window text** enabled, Apple Vision can extract text locally when an app exposes few controls. The selected model may receive that text.

**Workspace → Share Window Live…** keeps one selected window available across tasks and follow-up questions. Choose **Stop Sharing Window** or say **Stop sharing** to end it. An explicit visual question can send the latest frame of that window to Claude or Codex. If you haven’t shared a window, **Share Window & Answer** lets you pick one and resumes the question. **Share Snapshot…** attaches one still to a read-only question.

**Workspace → Share All Displays Live…** keeps a current view of every connected display. Claude and Codex can use that view to answer questions and choose the next action. Before a visual click, OpenSkydive maps it to the correct display and checks the target window and latest image. Live capture stays in memory on the Mac. The provider receives a current image when a model step uses vision. Use **Stop Sharing All Displays** or say **Stop sharing** to end the session.

**Workspace → Share Entire Display Live…** opens the macOS picker for one whole desktop, including visible windows from different apps. The picker authorizes that display for the sharing session.

**Full-display images** are a separate opt-in for Claude and Codex. Enabling this can send the entire primary display on each planning step, including unrelated windows.

<br clear="right" />

> [!IMPORTANT]
> **Actions run immediately by default**, including clicks that could send, publish or delete something. Enable **Review every step** to check planned actions first. Direct navigation can still run immediately. macOS permissions are separate. Keep passwords and sensitive documents out of view. An external provider can receive your request, recent actions and window text even with screenshots off.

[Privacy, permissions, and troubleshooting](docs/guide.md#mac-permissions) · [Security policy](SECURITY.md)

## How it works

1. [Voice](Sources/Voice.swift) uses Apple Speech or [local Whisper](Sources/LocalWhisper.swift). [LiveSpeech](Sources/LiveSpeech.swift) recognizes complete instructions, tracks words already acted on and queues follow-ups while the current task runs.
2. The [intent router](Sources/Intent.swift) handles direct commands. For short interactions, a [small on-device language model](Sources/InteractionModel.swift) ranks visible controls by comparing English sentence embeddings. Uncertain matches fall back to normal planning. Your selected AI still handles open-ended requests.
3. For other requests, the assistant reads native [Accessibility controls](Sources/Native.swift) first. [Vercel’s agent-desktop](https://github.com/vercel-labs/agent-desktop) can fill gaps. The connected browser has its own [page adapter](Browser.cjs).
4. The [interface map](Sources/InterfaceMap.swift) keeps the section, row, bounds, focus and state of controls together. It ranks controls before limiting the model input and preserves their original IDs. [Desktop cards](Sources/DesktopCards.swift) use the same positions to draw explanations beside a control.
5. The [planner](Sources/Planner.swift) asks for one structured action. The app checks the target, evaluates review rules, and checks the foreground process before desktop input.
6. After an action, the session can inspect the updated window and plan again. It pauses on repeated steps and stops after 15 iterations.

See [timing measurements and design references](docs/latency.md) for details on the local and model-driven paths.

Some apps draw their own controls. OCR may identify a label without exposing a writable field. If the app reports missing controls, try pointing first, sharing a window for a question, or using the connected browser for a web task.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| I can’t see the microphone | Hover at the top center or use **Show microphone** in the menu bar. |
| I can read a window but cannot type | Check device control, focus an editable field, and retry. Password fields and some custom editors are unsupported. |
| Permissions changed after a rebuild | The default build is ad hoc signed. Use **Show in Finder**, check the current copy in System Settings, then reopen it if prompted. Use `npm start` for normal launches. |
| A CLI is installed but the app cannot find it | Compare its path with the [executable search paths](Sources/Providers.swift). Finder launches can have a different environment from your shell. |
| I want to test without a cloud account | Start with direct commands, or the test suite below. |

## Development

```sh
npm test
```

The main suite covers command routing, permission handling, text recognition, provider fixtures, and a local HTTP test. Tests have separate app identifiers. A passing suite does not demonstrate that a particular cloud account, microphone, or third-party app works.

With Vivaldi installed, `npm run test:browser` checks typing, stale references and clicking against a local page in an isolated headless session.

For an optional desktop integration check, run `npm run test:interaction` on an unlocked Mac. It brings up a temporary form, types a test string, clicks **Play**, and reads back the result twice. One run uses a scripted planner and one uses local commands. The test also sends click and Return events through the notch, checks that annotations appear and clear, and verifies Unicode input and scroll delivery. The runner needs Accessibility permission.

[Contributing](CONTRIBUTING.md) · [Report a bug](https://github.com/Open-Dev-Society/OpenSkydive/issues/new/choose) · [Report a vulnerability privately](https://github.com/Open-Dev-Society/OpenSkydive/security/advisories/new)

## License

OpenSkydive is licensed under the [GNU Affero General Public License v3.0](LICENSE). Third-party components retain their [own licenses](THIRD_PARTY.md).

Built by [Open Dev Society](https://github.com/Open-Dev-Society).

## Releases

See the [Mac installer and update release workflow](docs/releases.md).
