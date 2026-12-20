# OpenSkydive user guide

[Installation](../README.md#install) · [Provider setup](#personal-ai) · [Permissions](#mac-permissions) · [Testing](#build-and-verify)

## Try it

Open **build/OpenSkydive.app**. Look for the small logo beside the camera cutout and the cursor icon in the menu bar.

- Hover at the top center of the display or press **Control–Space** to reveal the microphone. Hovering keeps the current app focused and leaves the microphone off. Press Escape to collapse the notch.
- Try **Open Vivaldi**. The app resolves the name locally, checks the launched bundle and keeps that browser for follow-up web requests. **Open YouTube**, **Search GitHub for SwiftUI** and **Open github.com in Vivaldi** use the browser directly. Naming another browser switches the conversation. New conversation clears the selection. Without a selection, the active supported browser or your system default is used. Your macOS default is left alone.
- **Open Downloads**, **please open calc for me** and **open Vivaldi and search for mac shortcuts** also run locally. A web search opens its results in your browser and sends your search terms to that site. Web searches without a named service use Google.
- The notch accepts voice and text. Click its keyboard or press **Control–Option–T** to switch from listening to typing. The bar grows to five lines. Use **Shift–Return** for a line break, **Return** to submit, or **Escape** to collapse. You can still ask OpenSkydive to type into an editable field in another app. Voice recognition uses installed app names as hints.
- **Control–Option–V** toggles the microphone globally. **Control–Option–T** opens or closes typing when idle. With the text field focused, **Command–D** starts voice without sending the draft. Shortcuts appear in the menu when available.
- The floating microphone bar appears on the pointer’s display while the notch is collapsed. It stays below the menu area as you move between Spaces. **Starting** means the microphone is opening. **Listening** means the Mac is delivering audio, including silence. The cyan meter reacts to the volume. **No audio** means the input stream stalled. After six seconds without buffers, capture ends with an error. Check your selected input in Sound settings and start voice again.
- Choose **Click to speak** once. Say complete instructions as you go. The app can begin one action while you are still giving the next instruction. Pauses leave the microphone on.
- With device access enabled, try **Point to Clear** in Calculator, then **Click Clear**. Labels depend on the current app and language.
- **Actions run immediately by default.** A click or keystroke can send a message, delete a file or change an account. Enable **Review every step** in the menu bar to check planned input. Explicit local app, folder and website commands still open directly.
- In review mode, click **Allow once** or **Cancel**. Additional instructions wait for the current task.
- Click the waveform or crossed microphone to stop listening. This discards an unfinished phrase and leaves accepted work running. Click the square in the floating bar, say **Cancel task** or choose it in the menu to cancel current and queued work while leaving voice on. Press **Esc twice** within one second to stop everything. Global Escape detection requires macOS permission. Already delivered actions cannot be undone.
- Choose **New conversation** from the menu to clear in-memory history. You can also say **clear**.

## Memory

Open the menu bar icon, then **Personal AI → Memory**. The two learning switches start on. You can turn off either, edit a saved item, remove one learned pair or clear the whole store. New conversation clears short-term history and keeps saved memories.

| Say or type | Result |
| --- | --- |
| I prefer brief replies | Saves a direct preference locally. To save another note explicitly, begin with “Remember that…” |
| I use Vivaldi as my browser | Saves an OpenSkydive browser choice for “Open my browser”. Your system default stays unchanged. |
| Remember my dashboard is localhost:3000 | Gives a site a local name. Use “Open my dashboard”. |
| Remember my setup is Notes then Calculator | Names a sequence of up to six apps and sites. “Open my setup” opens them in order. |
| What do you remember about replies? | Searches saved entries on your Mac. |
| Summarize my preferences | Uses Apple Intelligence on this Mac, if available. |
| What do I usually open next? | Looks for a repeated pattern after the current app. Only “Open my usual next app” launches the suggestion. |
| Forget my setup | Removes this named entry. |

Automatic learning counts pairs of direct app launches you request within three minutes of each other. The app needs at least two occurrences and a clear winner before suggesting a next app. It does not continuously observe your activity. The latest 48 distinct pairs and up to 60 entries are kept. The preferences area lets you inspect all entries. Do not save passwords or private keys.

The on-device planner can use saved preferences. External providers get up to eight recent preferences, capped at 720 characters, only if you turn that option on. A separate option includes names and visible window counts of running apps in external desktop planning. The normal active-window and screenshot settings still apply. Named setups resolve locally and only open apps and websites. A site receives a normal browser visit.

## Give a voice instruction

Start listening and say “Open Spotify and then search for Taare.” OpenSkydive can start opening Spotify as it hears the next clause. Once you see the results, say “Play the first song.” The microphone stays on throughout. Actions run one at a time so the next instruction can use the updated window. If a task fails, the app drops queued steps that might hit the wrong control.

Speech is transcribed on your Mac. OpenSkydive acts on a request in steps, reading the active app again between actions. For pages where labels are incomplete, the **Personal AI** settings for Claude and Codex have an optional **Include a primary display screenshot with every step** switch. Enabling it shares the primary screen, including other visible windows, with that provider. Text recognition works separately. Keep sensitive information out of view.

## Follow the cursor

The compact notch shows a cyan waveform when listening and a rotating ring around the microphone when working and listening together. When only work is running, the ring contains a stop square. Hover to see the current phrase or progress. Use **Show last answer** in the menu bar after an answer fades.

The pointer follows your mouse while listening and glides to a control when the app has coordinates. Input passes through it. The pointer disappears when both listening and work end. Your mouse stays under your control. Switching apps can interrupt the next step.

Choose **Cursor speed** in the menu bar to adjust the animation. **Notch shortcut** lets you switch away from Control–Space if macOS already uses it. In **Personal AI → Custom instructions**, you can save up to 1,500 characters of preferences. Your selected AI receives them for planning and drawing. Keep secrets out of these instructions.

Typing, clicking or dragging in another app while OpenSkydive is working can stop pending actions. Give a new instruction to continue. During a review, use the review controls. Actions already sent cannot be undone by stopping.

## Local transcription and spelling

[Install Whisper](../README.md#local-whisper-voice-mode) to use an English speech model running in a separate process on your Mac. Choose **Transcription** in the menu bar to switch engines. Switching stops recording. Start voice again with **Control–Option–V**. Apple Speech can use available on-device languages.

In the current source build, Whisper waits for about 360 ms of quiet after short commands and 530 ms after longer speech. The meter shows **Decoding…** during transcription. The microphone continues listening. A fully drained worker can stay warm across mic toggles. Stopping clears the input buffer. Leave a short pause between requests and keep each utterance under 27 seconds. Loud background noise can prevent detection of a pause. Whisper can still mishear a phrase. Use **Personal AI → Memory → Voice corrections** to save a spelling such as “Tare” to “Taare”. Corrections apply inside spoken requests, skip the leading command word and leave direct “type” commands alone. Choose **Clear memory** to remove all corrections, app pairs and saved entries.

While Whisper decodes, the app can prepare a local accessibility tree for the focused window. The next action checks the foreground app again. During multi-step interaction, macOS notifications can wake up the next observation when a menu, field or value changes. The app still reads the result before treating a change notification as useful. Apps with limited accessibility support can require additional time.

## Annotate a window

1. Bring a window with labeled controls to the front. Ask **Annotate this screen**. The app places up to four numbered arrows around controls in that window. This command runs locally. If fewer than two targets are available, **Read active window text** can add labels from visible text when Screen Recording is enabled.
2. Look at the numbers before asking **Click number two**. OpenSkydive checks that the same window and control are still there. It can act on enabled native controls. For text recognized from pixels or a reaction button, name the control and the action explicitly. A moved control needs a new guide.
3. Try **Circle the Play button in red**, **Draw a blue arrow to the Play button**, or **Write Start here at the top left in yellow on black**. The text is temporary. To edit a document, focus its text field and use **Type**.
4. Try **Draw a red circle around Search and an arrow to Explore**. Each name needs a visible match. For drawings independent of controls, try **Draw a flowchart from Request to Review to Release**, **Write hello on the screen**, or **Draw a blue circle in the center**. Drawings are temporary overlays. They do not edit the underlying document.
5. Try **Draw a clock showing three o’clock in the center of my screen**. Complex drawings and unresolved shape requests go to your chosen model. It can propose up to 12 drawing instructions. The renderer ignores computer actions and cannot change the document underneath.
6. Say **Clear annotations**, press Escape while idle or use the close control that appears on hover. The marks also expire after about two minutes.

For more detail, ask **Explain this page** or **Show me how to change the layout**. Your model can place up to five numbered explanations beside visible controls. While a guide is visible, ask **What does number two do?** OpenSkydive compares the marks with a new observation of the same window. **Click it** works with one marked, enabled native control.

See [feature coverage and checks](feature-coverage.md) for the limits of voice input, screen reading and drawing.

## Work with results and cards

Try **Search Taare in Spotify**. With the results visible, say **Show me Play in the first row**. The assistant points to the button without pressing it. Say **Play the first song** to press it. A change from Play to Pause on that result is evidence of the player state. The assistant cannot hear whether audio reached your speakers.

The same approach works with other named lists and tables. Try **Click Preview in the second row** or **Click Preview next to Report.pdf**. Counting starts at the first visible row. Name a row if you have scrolled. The app checks the native window, button and row again before acting. Apps that draw a custom canvas or expose an incomplete control tree can still require a visual model or a more specific request.

- **Put a note on screen saying Review Friday’s draft** creates a temporary note locally.
- **Label the Search field with Start here** places your text near the field. The target needs a visible position.
- **Summarize this window in cards** asks your selected model for up to five short notes. The model receives visible window information under your current provider and screenshot settings. The card renderer accepts text only. It cannot execute actions returned by the model.
- **Clear cards** removes the notes. They also disappear after about two minutes, on the next command, when the foreground app changes or when a tracked native target moves. They let clicks pass through to the underlying app.

## Spoken replies

Spoken replies are off by default. Playback is suppressed while the microphone is on to avoid picking up the assistant’s own words. Turn the mic off and choose **Read aloud** from the menu to play the last answer.

## App and browser control

The current source build shows work in progress in the notch and the microphone bar. Final answers and errors can appear over the desktop. If the planner is still deciding on its first action, a separate voice request such as **Actually, open Gmail** can redirect it. Ordinary follow-ups remain queued. Use **Cancel task** to stop an ongoing sequence.

A unique visible navigation link can be selected locally with a request like **Open Example Studio**. When a short interaction needs an external planner, the app sends up to 8,000 characters of ranked window controls and uses a 20-second timeout per provider call. Claude uses low effort for these short actions. Multi-step requests, analysis and drawings retain the larger context budget.

In the current source build, try **Open Gmail** in Vivaldi. For recognized sites OpenSkydive looks for a matching tab in the foreground window. It checks the selected tab and the page address when reusing a tab. If there is no unique match, it can open the site directly. **Switch to the Gmail tab** targets an existing tab only. If several tab titles match, give a more specific title. Explicit **in this tab** and **in a new tab** requests keep their placement.

Say **Open Gmail and then scroll down** to queue two steps. If opening fails, the dependent scroll is dropped. A separate request such as **Open Calculator** can still run. Saying **Cancel task** clears the queue.


- **Open browser** uses your default HTTPS handler. **Open Vivaldi** chooses Vivaldi explicitly. Both work without screen and device access.
- **Open x.com here**, **Here, open x.com** and **In this tab, open x.com** ask Vivaldi to reuse the current tab. The app also recognizes “hear” or “hair” as a spoken “here” in website commands. The app checks the window, address bar and exact typed URL before pressing Return. If it cannot verify the address bar, it hands the URL to macOS, which may open a new tab. **Open browser and open x.com there** and **Open x.com in a new tab** route directly to the browser. These requests skip model planning. Return in an ordinary web form still requires review.

- Click into an editable field, open the microphone and say **Type Hello, world!**. To preserve ambiguous wording, enclose the text in double quotes. Simple typed text stays local to the focused field. The command does not press Return. For a webpage field recognized through macOS, OpenSkydive sends text once and checks that the field settles on the expected value. If the site reformats it or hides the result, check what was entered before retrying.
- Say **Type Blue sky into the Search field** to target a named field. For several steps, try **Click Search then type Blue sky**. When two controls have the same name, give a more specific instruction. For literal text that contains a command, use double quotes, such as **Type "wait then click Play"**.
- Try **Next tab** or **Previous tab** in a browser. Say **Scroll down**, **Open a new tab** in a browser, or **Open TextEdit and make a new document and type Meeting notes**. If TextEdit presents a file dialog, finish opening the document before trying the typing step.
- Try **Find privacy on this page** to invoke the active app’s Find command and fill its search field. For a web search, try **Search for jazz in Vivaldi**. **Click Play** uses the current window and may require confirmation. Password fields and some custom controls do not accept direct text entry.
- **Enable device control** opens the macOS permission flow. Use the running copy shown in Finder. Screen recording and permission to control other apps are separate.
- Try **Enter 50 divided by 2 in Calculator**. Simple two-number expressions are evaluated locally. The app can send calculator keypad events to Calculator with device access, independently of whether the buttons appear in a snapshot. The calculation clears the current entry. The answer indicates whether the display was verified.
- OpenSkydive reads native macOS Accessibility controls first. It can press buttons, enter text and send shortcuts directly to the foreground app. The Vercel helper supplies fallback controls, especially for browsers. Changes to the foreground app can stop a pending action.
- **Open connected Vivaldi window** opens the last requested website or Google in an isolated temporary profile, using the installed Vivaldi engine with its Chromium interface and Playwright over a private pipe. It has no access to your normal session or cookies. You can use it without device control. Select the connected window to work in it. Closing the session discards its temporary browser profile. Save work first.
- In the separate window OpenSkydive reads main-page accessible labels, excluding child-frame controls. Custom canvases, advertising frames and some popups may be unavailable. External AI profiles can receive visible page labels alongside your requests. Sign in only when needed.

## App and window context

- **What apps are running?**, **Which windows are open?** and **Which app am I using?** use a fresh local snapshot. macOS can omit titles, hidden windows or protected content. Try **Switch to the window called Project Plan** with part of a unique title. A window and a browser tab are different targets.
- **In Finder, click Search** and **Scroll down in Notes** bring the named app forward and inspect it before acting. The planner gets the active app, the focused control’s role and window counts. The local model can see the running app list. External profiles get names and counts only for the foreground app and running apps named in your request. The local window inventory stays out of the planner’s history. Regular active-window labels, optional screenshots and speech replies follow your existing settings.
- **Search Taare in Spotify**, **In Spotify, search for Taare** and **Open Spotify and search Taare** use Spotify search. If Spotify isn’t installed, the app opens Spotify’s web search. Search terms go to Spotify. A search alone does not start playback.
- **Search for invoices in Finder** uses the Mac’s app list and Accessibility controls. The app looks for one clearly labeled search field, replaces the prior query and checks the resulting text. Some apps search as you type. If the app requires a separate submission, the result only confirms text entry. Ambiguous fields and unavailable controls can stop the action.
- An unqualified **Search for…** uses the frontmost non-browser app. Say **Search the web for…** to use Google or specify a site, such as **Search Taare on YouTube**. An unrecognized search destination can lead to a clarification. **Find privacy on this page** still uses the page’s Find command.
- For a follow-up like **Search Taare in Spotify and play the first song**, OpenSkydive checks that the search app is still active and gives the selected model the search context and current controls. Results depend on the model and the controls exposed by the app.

## Feed commands

- Say **Scroll** for one smooth downward movement, **Next reel** for a longer one or **Previous reel** to go back. Sites decide how much content moves and whether a video starts playing.
- **Click the Explore button** looks for a visible match. **Add a prompt saying Blue sky** enters the text without submitting it. For an unlabeled editor, focus it and say **Type Blue sky**.
- **Like this post** and **Click the Like button** expect one visible Like control. When several posts are visible, say **Like the first tweet**, **Like the second post** or **Like the third post**. Positions follow the visible controls in the order reported by the browser. Already liked posts keep their position.
- A clear request such as **Click Explore and like the first post** can finish without an **Allow once** prompt. OpenSkydive checks the selected button against your request, including buttons that show a Like count. With **Review every step** enabled you’ll still be asked first.
- To search a feed, try **Scroll and like the first post about agents**. To start on X, say **Open Vivaldi and search for X.com and like the first post about agents**. This opens an X search for “agents”. Your browser needs to be signed in.
- The topic command checks the current view plus up to five downward scrolls. It looks for the words you said in accessible article text, then checks the linked Like button again before pressing it. It checks for a selected state or an Unlike label afterward. If confirmation is missing, check the page yourself before retrying. Some sites hide article boundaries, change labels, or omit the selected state.
- Explicit Likes can change your account immediately. Turn on **Review every step** to check a proposed Like first. Press **Esc twice** to stop upcoming actions.
- **Find the best video on screen and play it** uses visible titles and labels. With several candidates, your provider picks a title. Include a topic for a better match. The app does not watch the clips to rank them.

## Read the active window

Choose **Screen Recording…** in the OpenSkydive menu. Use **Open Settings** to enable **OpenSkydive** under **Privacy & Security → Screen & System Audio Recording**. If the app is missing, **Show in Finder** reveals the running copy. Add that copy and choose **Quit & Reopen** if prompted. The menu shows a checkmark beside **Screen Recording…** when macOS reports access.

This setup turns on **Read active window text**. Bring a window forward and ask “What text can you see in this window?” OpenSkydive can also use this fallback when controls are missing. It captures a still of one window of the foreground app and uses Apple Vision on your Mac. Recognized text can go to the selected AI with your request. Choose **On Device** to keep text local. You can turn off **Read active window text** from the menu.

For a specific window, use the options in **Workspace**. Clicking and typing require separate device access.

## See one window

Choose **Workspace → Share Window Live…** and pick one window in the macOS picker. Ask “What do you see in these thumbnails?” then “Tell me more.” With Claude or Codex selected, visual questions can send the latest image of that window with the request. With no live share, choose **Share Window & Answer** to pick a window and resume the question. Choose **Stop Sharing Window** or say **Stop sharing** to end the capture. System audio is excluded.

Choose **Workspace → Share Snapshot…** to preview a still and attach it to your next question. Remove it with × or click the microphone and ask “Which controls are available here?”

This attaches a single read-only snapshot to the next request. Selecting a window does not send it. When you submit, Claude and Codex receive the image and recognized text. Other external providers receive recognized text. The On Device profile reads text locally. Protected windows may be blank. Keep passwords and personal information out of the selected window.

### Share all displays live

For a single desktop, choose **Workspace → Share Entire Display Live…** and pick the monitor in the macOS picker. The selected display can include windows from any app, and the picker grants access for that sharing session.

Choose **Workspace → Share All Displays Live…** or say **Share all displays live**. macOS requires Screen Recording permission for this mode. The notch shows a sharing indicator while the session is active. With Claude or Codex selected, ask **What’s visible on my screens?** or ask it to find a control in the app you’re using. Visual model requests can include the latest view of all displays, including other visible apps. Clicks use the intended foreground window. Choose **Stop Sharing All Displays** or say **Stop sharing** when you’re done.

**Open Wi-Fi settings**, **Open System Settings and go to Bluetooth**, **Open Privacy & Security** and **Show me Device Control** are local navigation shortcuts. They request a pane without changing a setting. Reading controls and making changes requires separate device access.

## Mac permissions

If the switches are on but the app still reports access off, use **Show in Finder** to identify the active copy. Only grant access to the copy you intend to use. The separate **OpenSkydive Tests** bundle is for development. [Apple explains](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/) how the system checks a code signature when matching an app to a previous approval. With ad hoc signing, a changed build can require new approval even at the same path. Use `npm start` to reopen an unchanged build.

OpenSkydive checks permissions while running. Setup panels appear only when requested, and close when the app detects access. A failed command can report missing access in its reply. Review prompts for individual actions are independent of these permissions. Drag its app icon into the macOS list if OpenSkydive is missing. Read controls and Keyboard indicate separate capabilities. Terminal permissions may differ from the app. In the OpenSkydive menu, select **Device Control and Data Access** (Accessibility on earlier systems). Add and enable the app if needed. **Show in Finder** reveals the running copy to drag into System Settings. Relaunch after granting access if macOS asks. The built copy is ad-hoc signed. Rebuilding it may require granting access again.

Both engines require the microphone. Apple Speech also requests Speech Recognition. Enable Dictation and download a supported language if on-device speech is unavailable. Screen Recording is optional. The On Device, Claude and Codex profiles also have separate, optional primary-display capture settings.

## Personal AI

Open the sliders button or choose **Personal AI** in the menu bar. Select a preset or **Add personal AI**. Choose a model, then **Save & use**. You can keep several named profiles. Selecting a profile in the menu changes the next request. **Test connection** saves edits and sends a synthetic test prompt without a screenshot or real window content. It can consume provider credits.

| Profile | Setup |
| --- | --- |
| On Device | Default. Enable Apple Intelligence. The optional visible-text setting processes a screenshot locally using Vision. |
| ChatGPT · Codex | Install the Codex CLI and use its login flow. The CLI uses its existing authentication, which can be API billing or ChatGPT. This adapter runs ephemeral read-only requests with user configuration ignored. |
| Claude | Sign in to Claude Code. Uses the local `claude` CLI in print mode with built-in tools disabled. |
| Antigravity | Sign in with agy login. Uses the CLI in sandboxed plan mode with streamed JSON. |
| OpenCode | Configure your account in OpenCode. Set a provider/model ID or leave it blank for the CLI default. |
| Ollama | Run Ollama, install a model and choose **Find models**. The default base URL is `http://127.0.0.1:11434/v1`. |
| Custom API | Enter an OpenAI-compatible base URL including /v1, a model ID, and a key if needed. Supports chat/completions and optional models discovery. Use HTTPS or loopback HTTP. |

CLI profiles share each tool’s active login. Changing a profile name does not create a separate account. API keys are stored in the macOS login Keychain per profile and endpoint. Profile names, model IDs, URLs and preferences use UserDefaults.

## Privacy and limits

For nonlocal providers, requests, recent actions and accessible text from the active window may leave the Mac. Claude or Codex can additionally receive an image of the entire primary display if you explicitly enable it. Check what is visible. Avoid private windows and secrets. Third-party CLIs can use their own configuration, tools, billing, caches and retention rules. Only use trusted installations. The Vercel helper may store snapshot data under `~/Library/Application Support/OpenSkydive/Desktop`.

The app plans one step at a time, up to 15 steps. It can open installed apps, point, click, double-click, right-click, drag between controls, scroll, type into accessible controls and send supported shortcuts. Accuracy and speed depend on the app, permissions and selected model. Some custom controls, protected content, dialogs, browser pages and additional displays may not be accessible. The active-window text option uses one window from the foreground app. With several windows open, use Share Window to pick the exact one. The optional full-display modes use the primary display only. The app checks the foreground process before input. For a chance to check planned input before it runs, enable **Review every step**.

## Build and verify

Use macOS 26 or newer, Xcode with a current macOS SDK, Node.js with npm, and Python 3 for the local HTTP test. Apple Intelligence needs a compatible Mac. Run these from the repository.

```sh
npm ci
npm test
npm start
```

Tests compile into build/test-run with separate bundle identifiers. Builds reuse the signed app when the recorded inputs are unchanged and its signature verifies. Changed Swift sources can still require new macOS grants with ad hoc signing. For development with an Apple signing identity, set SIGN_IDENTITY to the identity before building. Running npm start reuses the existing local app. Use npm run build after editing sources. The build includes the two native agent-desktop executables for the current architecture. Node is also required at runtime for connected Vivaldi windows. The current build checks /opt/homebrew/bin/node and /usr/local/bin/node. The test suite exercises the actual on-device planner when available, the bundled permissions helper, fixture responses from CLI providers and a temporary local chat-completions server. Live paid accounts and permission-gated input are outside the automated tests. Quit OpenSkydive before the optional smoke check. It opens Calculator, OpenSkydive settings and Vivaldi when installed, then verifies the foreground bundle identifier. Its settings screenshot can include profile names. Keep it private.

```sh
build/OpenSkydive.app/Contents/MacOS/OpenSkydive --smoke "$PWD/build/settings.png"
```


Run `bash Tests/interaction.sh` on an unlocked Mac for an optional test that brings a temporary form to the foreground. It uses a scripted local planner and verifies the actual field contents, button press, and resulting status. The test runner needs its own Accessibility access. Keep the temporary form in front until the test finishes. This check does not exercise microphone input or an external model.

Use `npm run test:browser` with Vivaldi installed for an optional local browser check. It runs a headless temporary profile against a local HTTP page and checks that a stale control cannot be clicked after typing.

For the normal macOS typing path in Vivaldi, run `bash Tests/interaction.sh --web-typing`. The test uses a local file and a fresh profile. It inserts Unicode text and checks that a site-modified value stops the action without a retry.
