# What OpenSkydive can do

OpenSkydive is an independent macOS app. This comparison uses [OpenAI’s Mac guide](https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac), [the feature guide](https://learn.chatgpt.com/docs/features/skydive), [the launch overview](https://openai.com/index/meet-skydive/) and public demonstrations. These sources describe behavior. They do not establish which model, code or latency a separate implementation can reproduce.

| Capability | What to try in OpenSkydive | Current boundary |
| --- | --- | --- |
| Notch | Hover at the top center or press Control–Space. | The voice row opens without starting the microphone or taking keyboard focus. |
| Voice input | Click once to start continuous listening. Click the waveform to turn off the mic. | Stable instructions run automatically. Follow-ups queue in order. Stopping the mic leaves accepted work running. |
| See a window | Ask about open windows, then bring one forward and ask about its controls. | Active-window accessibility data, optional local text recognition, and optional screenshots for supported providers. No continuous desktop video. |
| Identify controls | Ask **Annotate this screen**, then pick a number. | Up to four labels. Native controls can be rechecked and clicked. Text-only labels give directions. |
| Explain and draw | Ask **Explain this page**, then **What does number two do?** Or request an arrow, highlight, clock or note. | Up to five model-guided explanations or twelve drawing instructions. Overlays are temporary and cannot edit the underlying document. |
| Operate apps | Focus a field and ask to type, click a named control or scroll. Specify an app when searching. | Actions run automatically unless you opt into review. Success depends on app labels, focus, grants and the selected provider. |
| Stop and steer | Say **Cancel task** to cancel pending work. Press Escape twice to stop the mic too. | A click or keystroke in another app can also interrupt a task. |
| Personalize | Set cursor speed, notch shortcut, provider and custom instructions. | Local preferences and recent conversation history. No synchronization with ChatGPT memory or its model speed settings. |

## Reproduce the checks

Run the [installation steps](../README.md#install) first.

- `npm test` checks routing, voice timing, parsing, permissions logic, action review, drawing validation, and local browser fixtures. Feed and media fixtures simulate page controls.
- `npm run test:browser` checks an isolated connected Vivaldi session, including text entry, stale controls and click read-back. It does not check the user's existing tabs.
- `npm run test:interaction` uses an unlocked Mac and a temporary native form. Leave the keyboard and pointer idle. It exercises the notch with synthetic events, simulates the voice request **Annotate this screen**, checks the arrows and verifies a numbered click by reading the changed form. It also checks overlay shapes, Unicode text entry, search, scrolling and Play. The scripted planner makes the action sequence repeatable. This check does not capture live speech.
- `bash Tests/interaction.sh --web-typing` opens a local page in a disposable Vivaldi profile. It checks the native typing path, including repeated letters, appending text, Unicode and a site that changes the input after delivery. It fails if the app accepts the changed value or retries.
- For a separate provider check, choose a model and ask for a three o’clock clock. Look for a round face, readable numerals, and hands pointing up and right. Clear the drawing and check that the underlying window is unchanged.

## Design references

The [numbered guide demonstration](https://www.youtube.com/watch?v=eDxivJuAP6k&t=48s) and the [clock demonstration](https://www.youtube.com/watch?v=suIHOhNhgao&t=512s) illustrate two different tasks. A guide needs stable links back to controls. A clock needs a drawing surface. OpenSkydive keeps [guide targets](../Sources/ScreenGuide.swift) separate from [drawing instructions](../Sources/ScreenInk.swift).

Related public implementations include [Freefall’s drawings](https://github.com/walidboulanouar/freefall/blob/38935eb473e61f1976d1522080972f3a8f081107/app/Sources/FreefallCore/Draw.swift), [OpenDive’s executor](https://github.com/zicojiao/opendive/blob/18806c62e3e2bf9dbae8869189cd298ebe2b3678/Sources/DiveKit/Agent/Executor.swift), [LocalDive’s coordinate conversion](https://github.com/EschatiaLabs/localdive/blob/c99e3374c82224c954291906270eb54a711091ae/src/localdive/grounding/_mapping.py), [Nexting’s session executor](https://github.com/Nexting-ai/open-skydive/blob/b681aa6f6fa6403d4668646a8b72bec754c46894/Sources/AssistantCore/SessionExecutor.swift), [Steelman’s pointer](https://github.com/Steelman-Labs/open-skydive/blob/6407d7debcecf8f08be5396cd0d52cd9fe77b04c/src/open_skydive/pointer.py) and [OpenSky’s overlay](https://github.com/Abhishek764/opensky/blob/44c1215e9e2f3e8a363c5fb58f2fd80ccee6293f/desktop/src/ui/overlay.ts). They are references for comparison. No additional runtime dependency is required.
