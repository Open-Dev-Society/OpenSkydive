# From speech to action

OpenAI describes [Skydive](https://openai.com/index/meet-skydive/) as a voice and desktop video system that can react while a person is still speaking. The [Mac instructions](https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac) and [feature guide](https://learn.chatgpt.com/docs/features/skydive) are useful references for interruption and control. OpenSkydive is an independent implementation. It uses on-device speech transcription, observations between steps and an optional model. It has no continuous video stream.

## Where time goes

1. **Hearing a request.** Final recognition results proceed immediately. With a partial result, a recognized app launch waits 380 ms after the last transcript change. Short requests wait 520 ms, longer ones 720 ms and dictation 820 ms. A trailing word such as “and” or “into” extends that to 1,150 ms. The recognition engine can add delay. A recognized app launch before “and” can start while the rest of the sentence is still coming in.
2. **Choosing the action.** [QuickCommand](../Sources/QuickCommand.swift) handles short sequences with explicit boundaries. For example, “Type Blue sky then click Play” can reach a focused field and a unique Play button without invoking an AI provider. Double quotes keep a command inside literal text. Strict review can change routing.
3. **Finding the target.** [Native](../Sources/Native.swift) reads multiple Accessibility attributes in one request per node. A unique matching control can skip helper and OCR work. The [Vercel helper](https://github.com/vercel-labs/agent-desktop) remains available for sparse trees. Optional OCR supplies text and bounds, which do not imply that a field can accept keyboard input.
4. **Showing progress.** The [notch animation](../Sources/Motion.swift) takes 320 ms and runs alongside the task. A desktop target with coordinates gets a cursor path of up to 330 ms before input. The cursor is separate from the hardware pointer. The connected browser uses its own page-relative indicator. Reduce Motion skips the travel.
5. **Checking progress.** The planner loop waits 70 ms after desktop input or 120 ms in the connected browser before the next observation. App activation and document creation have their own readiness checks. Slow pages may need more time. The provider can dominate latency for open-ended work because each new decision can require another model request.

## How the interface map reduces waiting

During a pause in an active voice command, OpenSkydive can start reading the foreground Accessibility tree after 210 ms. A first decision can reuse that work if the window still matches and the read started less than 650 ms ago. Further steps read the app again. The preview keeps no images and ends with the command. A browser or embedded web view that initially reports only its title can need additional reads after 100, 230 and 390 ms.

A long sidebar can otherwise push the actual results outside a model’s input budget. OpenSkydive ranks the visible controls, preserves the original numbers, and includes section and row names. Direct row actions skip model inference when the match is unique. Native row clicks pay for a second observation after cursor travel to catch reordered results. A playback check waits 180 ms before sampling the control state. A late UI update can leave the click unconfirmed.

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
