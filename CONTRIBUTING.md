# Contributing to OpenSkydive

A useful first contribution is a short example of a command the assistant misunderstood. Include the app, what was in focus, and the result you expected. Use invented text and a blank document. Never upload a real desktop snapshot just to show a label.

For unexpected data sharing, access to secrets, or actions outside the requested scope, follow [SECURITY.md](SECURITY.md).

## Local setup

Fork the repository and clone your fork. Use a Mac with macOS 26 or later, a matching Xcode SDK, Node.js, npm, and Python 3.

```sh
git switch -c fix/describe-the-change
npm ci
npm test
```

`npm run build` produces the app under `build/`. `npm start` opens the existing copy. Run the build after editing Swift. Replacing an ad hoc signed binary can invalidate macOS grants. Keep day-to-day development and tests separate from a copy you rely on.

## Where to make a change

| Change | Start here | Useful regression test |
| --- | --- | --- |
| App names, misheard phrases, URLs | [Intent.swift](Sources/Intent.swift) | A positive example and a similar phrase that should stay untouched |
| Focus, typing, keys, pointer | [Direct.swift](Sources/Direct.swift), [Control.swift](Sources/Control.swift) | Change focus before input and verify the action stops |
| Models and response parsing | [Providers.swift](Sources/Providers.swift), [Planner.swift](Sources/Planner.swift) | Sanitized success and malformed responses with no live credentials |
| Panel and speech | [Motion.swift](Sources/Motion.swift), [Panel.swift](Sources/Panel.swift), [Voice.swift](Sources/Voice.swift) | Test typing, listening, an interruption, and reduced motion |
| Connected browser | [Browser.cjs](Browser.cjs), [Browser.swift](Sources/Browser.swift) | A changed page invalidates earlier element references |

The main tests live in [Sources/Tests.swift](Sources/Tests.swift) and [Tests](Tests/). They build under `build/test-run`. `npm run test:interaction` is optional and requires a graphical Mac session with access for the test runner. It uses a disposable form with local commands and a loopback planner. With Vivaldi installed, `npm run test:browser` checks the isolated page adapter against a local page. Live websites and paid models are outside the default checks.

## Before opening a pull request

- Keep changes focused. Include a test for the reported behavior and explain what you verified manually.
- Use `swift format format -i` on the Swift files you changed. Run `git diff --check` before committing.
- Keep model output inside the structured action vocabulary. Never turn a model response into a shell command. Recheck the foreground target before input and preserve cancellation.
- Call out new permissions, retained data, outbound requests, or changes to review behavior. Avoid credentials, account names, private transcripts, screen captures, and compiled apps in commits.
- For user-facing behavior, update the [guide](docs/guide.md). For visual changes, generate examples with fictitious data.

Open a pull request against `main`. Describe the user-visible result, the checks you ran, and any limitations. Contributions use the [project license](LICENSE). See the [Open Dev Society community guidelines](https://github.com/Open-Dev-Society/.github/blob/main/CONTRIBUTING.md) for other ways to help.
