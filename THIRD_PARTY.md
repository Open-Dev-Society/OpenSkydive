# Third-party components

The repository contains source code and lockfiles. The build obtains these dependencies separately.

| Component | Source and license | Use |
| --- | --- | --- |
| `agent-desktop` 1.4.1 | [Vercel Labs](https://github.com/vercel-labs/agent-desktop) · [Apache 2.0](Notices/agent-desktop-LICENSE) | The npm install script fetches native helpers for the platform. The Mac build copies and locally signs the executables. |
| `playwright-core` 1.66.0 | [Microsoft Playwright](https://github.com/microsoft/playwright) · [Apache 2.0](https://github.com/microsoft/playwright/blob/main/LICENSE) | The build copies the package, including its license and notices, into the main app for connected Vivaldi sessions. |
| Optional [whisper.cpp v1.9.6](https://github.com/ggml-org/whisper.cpp/tree/v1.9.6) | [MIT](https://github.com/ggml-org/whisper.cpp/blob/v1.9.6/LICENSE) | Compiled into the local worker. The build copies the license into the app. |
| [Whisper large-v3-turbo quantization](https://huggingface.co/ggerganov/whisper.cpp/blob/main/ggml-large-v3-turbo-q5_0.bin) | [OpenAI Whisper](https://github.com/openai/whisper/blob/main/LICENSE) | User-installed model, stored separately from the application. |
| [Caramel-2](https://github.com/naklecha/caramel-2) | [Apache 2.0](https://github.com/naklecha/caramel-2/blob/main/LICENSE) | Installed separately or included with the offline preview. |
| [Python Build Standalone](https://github.com/astral-sh/python-build-standalone) | [Distribution and component licenses](https://gregoryszorc.com/docs/python-build-standalone/main/running.html#licensing) | The offline preview carries a relocatable CPython runtime and the Caramel runtime wheels with their notices. |

See the [lockfile](package-lock.json) for pinned versions and integrity hashes.

Apple frameworks, Vivaldi, external AI accounts, CLI tools, and model weights are provided separately. Product names identify the integrations. OpenSkydive is an independent Open Dev Society project.

## Website

The [landing page](site/README.md) uses Inter Variable 5.3.2 and Instrument Serif 5.3.1 from Fontsource under the SIL Open Font License. The [Inter](site/public/inter-license.txt) and [Instrument Serif](site/public/serif-license.txt) licenses are served with the font files. The Apple and GitHub SVG icons come from [Simple Icons 16.41.0](https://github.com/simple-icons/simple-icons/tree/16.41.0). The brands belong to their respective owners.

Signed update builds use [Sparkle](https://sparkle-project.org/) under its upstream license. The build verifies the pinned archive checksum and includes the license in the app bundle.
