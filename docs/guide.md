# OpenSkydive user guide

[Installation](../README.md#install) · [Provider setup](#personal-ai) · [Permissions](#mac-permissions) · [Testing](#build-and-verify)

## Try it

Open **build/OpenSkydive.app**. Look for the small logo beside the camera cutout and the cursor icon in the menu bar.

- Hover over the notch to reveal the input. Click the logo or field to type, or press **Control–Space** to focus it directly. Press Escape to collapse it. Hover alone leaves the active app focused.
- Try **Open Vivaldi**. The app resolves the name locally, checks the launched bundle and keeps that browser for follow-up web requests. **Open YouTube**, **Search GitHub for SwiftUI** and **Open github.com in Vivaldi** use the browser directly. Naming another browser switches the conversation. New conversation clears the selection. Without a selection, the active supported browser or your system default is used. Your macOS default is left alone.
- **Open Downloads**, **please open calc for me** and **open Vivaldi and search for mac shortcuts** also run locally. A web search opens its results in your browser and sends your search terms to that site. Web searches without a named service use Google.
- Choose **Edit last request** in the menu bar to correct a request. Voice recognition uses installed app names as hints.
- Click the microphone at the right end of the input row. Pause to send, click the same mic to finish early, or click **×** to cancel listening.
- With device access enabled, try **Point to Clear** in Calculator, then **Click Clear**. Labels depend on the current app and language.
- **Actions run immediately by default.** A click or keystroke can send a message, delete a file or change an account. Enable **Review every step** in the menu bar to check planned input. Explicit local app, folder and website commands still open directly.
- In review mode, click **Allow once** or **Cancel**. Voice input stays off during review.
- Click **Stop** or say “Stop” while listening. Press **Esc** twice within one second while working. Global Escape detection requires macOS permission. Stop cancels future steps. It cannot undo an action already sent.
- Choose **New conversation** from the menu to clear in-memory history. You can also type **clear**.

## Give a voice instruction

Hover over the notch, click the microphone and say “Open Vivaldi and search for jazz on YouTube.” Keep speaking to extend the request. A pause of about 1.6 seconds submits it. The app waits longer for an unfinished phrase. After about eight seconds without recognized words it stops without submitting. Click again for “Click the first video and turn on captions.” If the app flags an incomplete request, hover over the notch to edit the draft.

Speech is transcribed on your Mac. OpenSkydive acts on a request in steps, reading the active app again between actions. For pages where labels are incomplete, the **Personal AI** settings for Claude and Codex have an optional **Include a primary display screenshot with every step** switch. Enabling it shares the primary screen, including other visible windows, with that provider. Text recognition works separately. Keep sensitive information out of view.

## Follow the cursor

While listening, the notch stays open and shows your transcript. Progress, errors and answers appear on the desktop. Use **Show last answer** in the menu bar after the answer fades. A stop ring appears on the right of the notch during work. On displays without a camera cutout, the controls appear at the top center.

The floating cursor stays visible when idle. Drag it to a preferred spot or choose **Reset cursor position** in the menu bar. Click it while idle to open the notch. When the app provides coordinates, the cursor moves to the target, lets input pass through, then returns to your saved spot. It leaves the physical pointing device available to you. Keyboard shortcuts and app launches can proceed without a visible target. Moving to a different app can interrupt the next step.

Choose **Cursor speed** in the menu bar to adjust the animation. **Typing shortcut** lets you switch away from Control–Space if macOS already uses it. In **Personal AI → Custom instructions**, you can save up to 1,500 characters of preferences. Your selected AI receives them for planning and drawing. Keep secrets out of these instructions.

Typing, clicking or dragging in another app while OpenSkydive is working can stop pending actions. Give a new instruction to continue. During a review, use the review controls. Actions already sent cannot be undone by stopping.

## Annotate a window

1. Bring a window with labeled controls to the front. Ask **Annotate this screen**. The app places up to four numbered arrows around controls in that window. This command runs locally. If fewer than two targets are available, **Read active window text** can add labels from visible text when Screen Recording is enabled.
2. Look at the numbers before asking **Click number two**. OpenSkydive checks that the same window and control are still there. It can act on enabled native controls. For text recognized from pixels or a reaction button, name the control and the action explicitly. A moved control needs a new guide.
3. Try **Circle the Play button in red**, **Draw a blue arrow to the Play button**, or **Write Start here at the top left in yellow on black**. The text is temporary. To edit a document, focus its text field and use **Type**.
4. Try **Draw a clock showing three o’clock in the center of my screen**. Complex drawings and unresolved shape requests go to your chosen model. It can propose up to 12 drawing instructions. The renderer ignores computer actions and cannot change the document underneath.
5. Say **Clear annotations**, press Escape while idle or use the close control that appears on hover. The marks also expire after about 30 seconds.

For more detail, ask **Explain this page** or **Show me how to change the layout**. Your model can place up to five numbered explanations beside visible controls. While a guide is visible, ask **What does number two do?** OpenSkydive compares the marks with a new observation of the same window. **Click it** works with one marked, enabled native control.

See [feature coverage and checks](feature-coverage.md) for the limits of voice input, screen reading and drawing.

## Work with results and cards

Try **Search Taare in Spotify**. With the results visible, say **Show me Play in the first row**. The assistant points to the button without pressing it. Say **Play the first song** to press it. A change from Play to Pause on that result is evidence of the player state. The assistant cannot hear whether audio reached your speakers.

The same approach works with other named lists and tables. Try **Click Preview in the second row** or **Click Preview next to Report.pdf**. Counting starts at the first visible row. Name a row if you have scrolled. The app checks the native window, button and row again before acting. Apps that draw a custom canvas or expose an incomplete control tree can still require a visual model or a more specific request.

- **Put a note on screen saying Review Friday’s draft** creates a temporary note locally.
- **Label the Search field with Start here** places your text near the field. The target needs a visible position.
- **Summarize this window in cards** asks your selected model for up to five short notes. The model receives visible window information under your current provider and screenshot settings. The card renderer accepts text only. It cannot execute actions returned by the model.
- **Clear cards** removes the notes. They also disappear after about 30 seconds, on the next command, when the foreground app changes or when a tracked native target moves. They let clicks pass through to the underlying app.

## Spoken replies

Spoken replies are off by default. You can still use the microphone for input. In the menu bar choose **Spoken replies** and select **All replies** to include typed requests, or **Off** to keep replies silent. Choose **Read aloud** from the menu to play the last answer. Playback never turns the microphone on. The app uses the Mac system voice and reads up to 1,600 characters aloud. Use headphones around other people if answers might be private.

## App and browser control

- **Open browser** uses your default HTTPS handler. **Open Vivaldi** chooses Vivaldi explicitly. Both work without screen and device access.
- **Open x.com here**, **Here, open x.com** and **In this tab, open x.com** ask Vivaldi to reuse the current tab. The app also recognizes “hear” or “hair” as a spoken “here” in website commands. The app checks the window, address bar and exact typed URL before pressing Return. If it cannot verify the address bar, it hands the URL to macOS, which may open a new tab. **Open browser and open x.com there** and **Open x.com in a new tab** route directly to the browser. These requests skip model planning. Return in an ordinary web form still requires review.

- Click into an editable field, press **Control–Space** if needed and enter **Type Hello, world!**. To preserve ambiguous wording, enclose the text in double quotes. Simple typed text stays local to the focused field. The command does not press Return. For a webpage field recognized through macOS, OpenSkydive sends text once and checks that the field settles on the expected value. If the site reformats it or hides the result, check what was entered before retrying.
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

This setup turns on **Read active window text**. Bring a window forward and ask “What text can you see in this window?” OpenSkydive can also use this fallback when controls are missing. It captures a still of one window of the foreground app and uses Apple Vision on your Mac. Recognized text can go to the selected AI with your request. Choose **On Device** to keep text local. You can turn off **Read active window text** from the menu. No continuous screen or system audio recording is used.

For a specific window or an image question, use **Share Window**. Clicking and typing require separate device access.

## See one window

Choose **Share Window** from the menu bar or click the small window button beside the sliders. Pick a single window in the macOS picker. Inspect the thumbnail, the number of recognized text regions and the destination next to it. Remove it with × or type a question such as “Which controls are available here?” and submit.

This attaches a single read-only snapshot to the next request. Selecting a window does not send it. When you submit, Claude and Codex receive the image and recognized text. Other external providers receive recognized text. The On Device profile reads text locally. Protected windows may be blank. Keep passwords and personal information out of the selected window.

**Open Wi-Fi settings**, **Open System Settings and go to Bluetooth**, **Open Privacy & Security** and **Show me Device Control** are local navigation shortcuts. They request a pane without changing a setting. Reading controls and making changes requires separate device access.

## Mac permissions

If the switches are on but the app still reports access off, use **Show in Finder** to identify the active copy. Only grant access to the copy you intend to use. The separate **OpenSkydive Tests** bundle is for development. [Apple explains](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/) how the system checks a code signature when matching an app to a previous approval. With ad hoc signing, a changed build can require new approval even at the same path. Use `npm start` to reopen an unchanged build.

OpenSkydive checks permissions while running. Setup panels appear only when requested, and close when the app detects access. A failed command can report missing access in its reply. Review prompts for individual actions are independent of these permissions. Drag its app icon into the macOS list if OpenSkydive is missing. Read controls and Keyboard indicate separate capabilities. Terminal permissions may differ from the app. In the OpenSkydive menu, select **Device Control and Data Access** (Accessibility on earlier systems). Add and enable the app if needed. **Show in Finder** reveals the running copy to drag into System Settings. Relaunch after granting access if macOS asks. The built copy is ad-hoc signed. Rebuilding it may require granting access again.

Microphone and Speech Recognition are requested on first voice use. Enable Dictation and download a supported language if on-device speech is unavailable. Screen Recording is optional. The On Device, Claude and Codex profiles also have separate, optional primary-display capture settings.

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
