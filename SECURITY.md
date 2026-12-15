# Security and privacy

OpenSkydive is an early-stage macOS computer-use assistant. It can read information from other apps and perform actions using the permissions you grant. Run a reviewed build, keep it in view, and try it on disposable data first.

## Report a vulnerability

[Open a private security report](https://github.com/Open-Dev-Society/OpenSkydive/security/advisories/new) for issues such as input reaching the wrong app, a review being skipped, unintended screen sharing, or exposure of a credential. Keep exploit details and personal data out of public issues.

Include the commit, macOS version, provider type, enabled permissions, minimal reproduction with synthetic data, expected behavior, and actual impact. Do not attach private keys, tokens, raw snapshots, personal documents, or real conversation histories. Reports against the current `main` branch are the most useful.

## Trust boundaries

- **Window content** can contain malicious instructions. The planner is told to treat it as data. Model output can still be wrong. Target and foreground checks cannot guarantee that an action matches your intent.
- **Desktop control** runs automatically by default. A click or keystroke can send, delete, publish, pay or authorize access. Supervise tasks. Enable **Review every step** to check planned actions. Local launch and navigation shortcuts can still run immediately.
- **Speech** is transcribed on the Mac. The microphone stays open through silence and may pick up nearby voices. Check the transcript before clicking **Send**. Click **×** to cancel without sending.
- **External models** can receive your request, recent actions, and window text. OCR processing happens locally, but recognized text can enter the model prompt. A submitted Share Window attachment can send an image to Claude or Codex. Full-display capture is a separate opt-in that can include other apps.
- **Credentials and local state** include API keys in Keychain and preferences in UserDefaults. Each CLI has its own authentication, configuration, retention, and billing. The desktop helper may store snapshots in `~/Library/Application Support/OpenSkydive/Desktop`. Treat that directory as private.
- **Browser sessions** in connected Vivaldi use a separate temporary profile. Websites can still receive anything entered in that window. Save work before closing it.

## Stop or revoke access

Use **Stop** in the panel, say “Stop” while listening, or press Escape twice quickly. If needed, quit OpenSkydive from its menu bar icon. Check what already happened in the target app. Cancellation cannot retract actions already delivered.

To revoke access, turn off OpenSkydive in **System Settings → Privacy & Security** under device control or Accessibility, screen recording, microphone, and speech recognition as appropriate. Remove any unwanted provider credentials in the relevant tool. If a secret was exposed, rotate it with its provider.
