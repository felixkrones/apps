# Contributing

Thank you for your interest. These rules also apply to my own future work on the apps, with or without AI coding tools.

## Principles

1. **Simple first.** Every button has to earn its place. If a feature needs an explanation, make it simpler.
2. **German user interface.** Short, plain words. No technical terms.
3. **Few dependencies.** Use what the platform offers. Discuss new packages in an issue first.
4. **Private by default.** No accounts, no tracking. Files stay on the device, unless the user asks for an AI edit.

## Structure

```
mac/        apps for the Mac
ipad/       apps for the iPad
web/        apps for the browser
```

One folder per app, below its platform. Apps do not share code, so each one can be built, changed or moved on its own.

A new app needs:

- its own folder in lower case, for example `web/my-app`
- a `README.md` with purpose, setup, build and test steps
- a `screenshot.jpg`
- a row in the table of the main [README](README.md)
- a row in [THIRD_PARTY.md](THIRD_PARTY.md) for everything that is not your own work

## Making a change

1. Open an issue for anything bigger than a small fix.
2. Create a branch from `main`, for example `klavierzeit/page-turning`.
3. Keep one topic per pull request and start the title with the app name: `Klavierzeit: Turn pages automatically`.
4. Run the tests of the app. The commands are in its README.
5. Add a screenshot if something looks different.

Releases are tagged per app, for example `bildwerkstatt-v0.2.0`.

## Never commit

- API keys, passwords or signing certificates
- personal data, private photos or notes
- music, images or test questions without a licence that allows sharing. Bought songs are for private use only.

If a key slips through, revoke it first. Deleting the commit is not enough.

## Licence of contributions

By contributing you agree that your work is published under the [licence of this project](LICENSE.md), and that I may also license it to others, including for commercial use.
