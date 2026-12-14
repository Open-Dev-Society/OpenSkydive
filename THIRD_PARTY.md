# Third-party components

The repository contains source code and lockfiles. The build obtains these dependencies separately.

| Component | Source and license | Use |
| --- | --- | --- |
| `agent-desktop` 1.4.1 | [Vercel Labs](https://github.com/vercel-labs/agent-desktop) · [Apache 2.0](Notices/agent-desktop-LICENSE) | The npm install script fetches native helpers for the platform. The Mac build copies and locally signs the executables. |
| `playwright-core` 1.66.0 | [Microsoft Playwright](https://github.com/microsoft/playwright) · [Apache 2.0](https://github.com/microsoft/playwright/blob/main/LICENSE) | The build copies the package, including its license and notices, into the main app for connected Vivaldi sessions. |
| `chess.js` 1.4.0 | [Jeff Hlywa and contributors](https://github.com/jhlywa/chess.js) · [BSD 2-Clause](https://github.com/jhlywa/chess.js/blob/master/LICENSE) | The practice board bundles the rules engine and includes the license text in the generated page. |

See the [main lockfile](package-lock.json) and [practice lockfile](Practice/package-lock.json) for pinned versions and integrity hashes.

Apple frameworks, Vivaldi, external AI accounts, CLI tools, and model weights are provided separately. Product names identify the integrations. OpenSkydive is an independent Open Dev Society project.
