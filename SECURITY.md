# Security and privacy

OpenSkydive is an early-stage macOS computer-use assistant. It can read information from other apps and perform actions using the permissions you grant. Run a reviewed build, keep it in view, and try it on disposable data first.

## Report a vulnerability

[Open a private security report](https://github.com/Open-Dev-Society/OpenSkydive/security/advisories/new) for issues such as input reaching the wrong app, a review being skipped, unintended screen sharing, or exposure of a credential. Keep exploit details and personal data out of public issues.

Include the commit, macOS version, provider type, enabled permissions, minimal reproduction with synthetic data, expected behavior, and actual impact. Do not attach private keys, tokens, raw snapshots, personal documents, or real conversation histories. Reports against the current `main` branch are the most useful.

## Trust boundaries

- **Window content** can contain malicious instructions. The planner is told to treat it as data. Model output can still be wrong. Target and foreground checks cannot guarantee that an action matches your intent.
- **Desktop control** runs automatically by default. A click or keystroke can send, delete, publish, pay or authorize access. Supervise tasks. Enable **Review every step** to check planned actions. Local launch and navigation shortcuts can still run immediately.
- **Speech** is transcribed on your Mac. The optional Whisper worker reads audio from a private pipe and returns text to the app. It does not save recordings. The model and worker source downloads are SHA-256 checked. The app may read active-window accessibility controls while transcribing. Voice corrections are saved in the local memory file. The resulting command text can be sent to your configured AI. With the microphone on, actions can start while you speak. Nearby voices and incomplete recognition can cause unintended actions. Turn off the microphone when you finish. Accepted tasks continue even after the mic is off.
- **External models** can receive your request, recent actions, and window text. OCR processing happens locally, but recognized text can enter the model prompt. A submitted Share Window attachment can send an image to Claude or Codex. Full-display capture is a separate opt-in that can include other apps.
- **Memory** stores plain JSON at `~/Library/Application Support/OpenSkydive/memory.json` with owner-only file permissions. It is not encrypted separately. Direct preference statements, explicitly saved notes, named destinations and counts of requested app pairs can persist across sessions. Turn off automatic saving or delete entries in **Personal AI → Memory**. Sharing saved preferences and broader running-app context with external planners is off by default. Never save secrets. Memory deletion cannot recall data already sent to a provider.
- **Credentials and local state** include API keys in Keychain and preferences in UserDefaults. Each CLI has its own authentication, configuration, retention, and billing. The desktop helper may store snapshots in `~/Library/Application Support/OpenSkydive/Desktop`. Treat that directory as private.
- **Browser sessions** in connected Vivaldi use a separate temporary profile. Websites can still receive anything entered in that window. Save work before closing it.

## Stop or revoke access

Press Escape twice quickly to stop listening and cancel pending work. Say “Cancel task” while listening to cancel only current and queued work. If needed, quit OpenSkydive from its menu bar icon. Check what happened in the target app. Cancellation cannot retract actions already delivered.

To revoke access, turn off OpenSkydive in **System Settings → Privacy & Security** under device control or Accessibility, screen recording, microphone, and speech recognition as appropriate. Remove any unwanted provider credentials in the relevant tool. If a secret was exposed, rotate it with its provider.
