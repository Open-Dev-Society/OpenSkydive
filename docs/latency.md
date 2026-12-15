# From speech to action

OpenAI describes [Skydive](https://openai.com/index/meet-skydive/) as a voice and desktop video system that can react while a person is still speaking. The [Mac instructions](https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac) and [feature guide](https://learn.chatgpt.com/docs/features/skydive) are useful references for interruption and control. OpenSkydive is an independent implementation. It uses on-device speech transcription, observations between steps and an optional model. It has no continuous video stream.

## Where time goes

1. **Hearing a request.** [LiveSpeech](../Sources/LiveSpeech.swift) can dispatch a complete clause at an explicit action boundary or a final speech result. After the transcript stabilizes, the wait is 240 ms for app launches and commands like “Scroll down,” 950 ms for typing, writing and searches, and 520 ms otherwise. Unfinished phrases wait for more words. Recent sound can extend the wait by up to 480 ms. Each settled request starts a fresh recognition turn on the same microphone stream. Late results from the previous turn are ignored.
2. **Choosing the action.** [QuickCommand](../Sources/QuickCommand.swift) handles short sequences with explicit boundaries. For example, “Type Blue sky then click Play” can reach a focused field and a unique Play button without invoking an AI provider. Double quotes keep a command inside literal text. Strict review can change routing.
3. **Finding the target.** [Native](../Sources/Native.swift) reads multiple Accessibility attributes in one request per node. A unique matching control can skip helper and OCR work. The [Vercel helper](https://github.com/vercel-labs/agent-desktop) remains available for sparse trees. Optional OCR supplies text and bounds, which do not imply that a field can accept keyboard input.
4. **Showing progress.** The notch stays in place. A desktop target with coordinates gets a cursor path of up to 140 ms before input at normal speed. The cursor is separate from the hardware pointer. The connected browser uses its own page-relative indicator. Reduce Motion skips the travel.
5. **Checking progress.** The planner loop waits 70 ms after desktop input or 120 ms in the connected browser before the next observation. App activation and document creation have their own readiness checks. Slow pages may need more time. The provider can dominate latency for open-ended work because each new decision can require another model request.

## How the interface map reduces waiting

During the last 280 ms of the stability interval, an idle session can start a local Accessibility read. The first decision can reuse this observation if the window still matches and the read is less than 650 ms old. Later steps read the app again. Previewing keeps no images.

A long sidebar can otherwise push the actual results outside a model’s input budget. OpenSkydive ranks the visible controls, preserves the original numbers, and includes section and row names. Direct row actions skip model inference when the match is unique. Native row clicks pay for a second observation after cursor travel to catch reordered results. A playback check waits 180 ms before sampling the control state. A late UI update can leave the click unconfirmed.

## A small model for direct interactions

The English sentence embedding model in Apple’s Natural Language framework warms up locally. It scores at most 12 visible, enabled candidates for a short request, such as “Next track” when a player exposes “Next song”. The app checks direction, numbers, competing labels and review requirements. A close tie or an unavailable model leaves the request to the normal planner. The ranker has no authority to create actions or type arbitrary text.

On an Apple M5 test machine the warm model matched six small synthetic requests in 19 ms total in one run. The timing excludes screen reading, voice recognition, cursor movement, and input. Run `npm test` to see this machine’s timings. The interactive test separately measures the path through a disposable native app, including verification.

## Measurements before the smoother cursor update

On one Mac, the [interaction check](../Tests/Interaction/LoopCheck.swift) opened a disposable AppKit form, entered “Input check 25”, pressed Play and checked the resulting status. The test used an isolated local HTTP server for the model path. Each of the three scripted decisions required a fresh observation.

| Path | Observed time |
| --- | ---: |
| Previous build at `a794400`, scripted planner, two runs | 2,036 ms and 1,425 ms |
| Updated build, scripted planner, one run | 1,106 ms |
| Updated build, local command sequence, one run | 484 ms |

These are individual observations. They exclude speaking, recognition and real model inference. The previous timer included the final independent assertion read. The new timer ends when the command returns, before the additional assertion read. The scripted planner also checks the status before returning. The local path runs second and may benefit from warmed caches. A focus change invalidates a run. No general speed ratio follows from this sample.

To reproduce on an unlocked Mac, run `npm run test:interaction` and keep the temporary window in front. It needs Accessibility access for the test runner. The script checks the live indicator frame and a Unicode keyboard fallback as well. Use `npm run test:browser` separately to exercise an isolated Vivaldi profile on a local page.

## Related implementations

The design review included [Freefall](https://github.com/walidboulanouar/freefall) for visible cursor feedback, [OpenSky](https://github.com/saadkamal/opensky) and [Nexting's Open Skydive](https://github.com/Nexting-ai/open-skydive) for local command routing, and [LocalDive](https://github.com/EschatiaLabs/localdive) and [Valen's Open Skydive](https://github.com/Valen-Team/open-skydive) for interruption and handing control back. [Clickround](https://github.com/alexchen1337/clickround) was another reference for macOS Accessibility targeting. These projects are design references. See [third-party dependencies](../THIRD_PARTY.md) for what the app actually ships.

The continuous listener draws on [the Freefall listener](https://github.com/kendrekaran/freefall/blob/aaa45b7acca9bf39474c058eced381e33ce3de07/Sources/Freefall/System/SpeechListener.swift) and [overlay renderer](https://github.com/kendrekaran/freefall/blob/aaa45b7acca9bf39474c058eced381e33ce3de07/Sources/Freefall/UI/OverlayDrawing.swift). OpenSkydive separates the microphone session from its serial queue of desktop actions.
