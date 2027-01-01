# AGENTS.md

Instructions for coding agents in this repository. The rules here override the global ones where they differ.

## The parts

| Folder    | What                                                                                                  |
| --------- | ----------------------------------------------------------------------------------------------------- |
| `core/`   | Swift package: privacy rules, routes, encryption, API client                                          |
| `ios/`    | SwiftUI app. `ios/project.yml` is the source: XcodeGen makes the `.xcodeproj`, which is not committed |
| `server/` | Cloudflare Worker in plain JavaScript. `service.js` has the rules and knows nothing about Cloudflare  |
| `docs/`   | The site at roughlythere.app (Pelican), in English and in Swedish under `docs/sv/`                    |
| `ci/`     | `check_strings.py` (every text translated), `screenshots.sh` and the pinned SwiftLint image           |

`ios/LocationPush` is an extension that answers checks when the app is not running, and `ios/Shared` is compiled into both.
`ios/NotificationService` is an extension that takes the sound from notifications during private time.
Both extensions only read what the app has stored.

`AnswerBuilder` in `core` is the only code that turns a position into something to share. `docs/how-it-works.md`
explains the design and what the server can see.

## Checks

Run these before committing, or all at the same time with `just check`. They are what CI runs.

```sh
pre-commit run --all-files
(cd server && npm ci && npm test)
(cd core && swift test -Xswiftc -warnings-as-errors)
(cd docs && uv sync --locked && make publish)
(cd ios && xcodegen generate && xcodebuild -project RoughlyThere.xcodeproj -scheme RoughlyThere \
    -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO SWIFT_TREAT_WARNINGS_AS_ERRORS=YES build)
```

- `swift test` needs Xcode, not only the command-line tools. If `xcode-select -p` shows
  `/Library/Developer/CommandLineTools`, prefix the command with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.
- One core test talks to a real server, and is skipped unless `ROUGHLYTHERE_SERVER` is set, for example to
  `http://127.0.0.1:8080` with `npm start` running in `server/`.
- Apple's accessibility audit runs in a workflow of its own (`accessibility.yml`), and is not a required check. Its
  result has pictures of every screen with the largest text: look at them when a screen's layout changes.
  To run it locally, test the scheme `AccessibilityTests`.
- Only in CI: Super-linter (`linter.yml`), SwiftLint (in Docker, pinned in `ci/swiftlint/Dockerfile`), the
  translation check. Simulator screenshots are a separate workflow (`screenshots.yml`), run on Mondays and
  by hand, not on pull requests. To run SwiftLint locally, with Docker running (`--no-cache`, since the image
  runs as `nobody`, which can't write the cache):
  `docker build -t swiftlint ci/swiftlint && docker run --rm -v "$PWD:$PWD" -w "$PWD" swiftlint lint --strict --no-cache`.
- CI builds the app with Xcode 27.3 on GitHub's `xcode-27` image. Use the same Xcode locally, so that both report
  the same warnings.
- Warnings fail the build, in Swift and in SwiftLint. Fix them, old ones included.
- `Justfile` has the commands for people and agents. CI doesn't use it, so change a check in both places. Never answer
  yes for the user to a recipe that asks: `deploy-server` and most `store-` ones change something live.

## Rules

- Every text exists in English and Swedish: `ios/App/en.lproj` and `sv.lproj` for the app, `docs/` and `docs/sv/`
  for the site, and `ios/fastlane/` for App Store Connect (`en-US` and `sv`). A change to one is a change to both.
- No dependencies in `core/` or the app: Apple frameworks only. The server's only package is Wrangler, a
  development tool; nothing from npm runs on Cloudflare.
- `server/package.json` pins exact versions; `docs/pyproject.toml` gives lower bounds (`>=`), as dev-docs says
  for Python, with the exact versions in `docs/uv.lock`. Builds use the lockfiles (`npm ci`, `uv sync --locked`).
  Dependabot proposes every update a week after its release, and uv resolves only releases older than 7 days
  (`exclude-newer`).
- `.markdownlint.json` is the standard file from dev-docs, plus two rules for the site's pages: `MD041` off,
  since a page starts with front matter, and `MD025` ignoring the front matter title, which is for the browser tab.
- The app logs with `Log` (`ios/Shared/Log.swift`, Apple's `os.Logger`), never `print`. The log stays on the phone:
  nothing is sent to the server or anyone else. Never log a position, a place or route name, a message or a key.
  IDs are `.private`, and anything about where the person is goes at `.debug`, which iOS doesn't store.
- Never commit the APNs key or the App Store Connect key (`*.p8`), or anything from `keys/`, `.env` or `.dev.vars`.
  The APNs key goes to Cloudflare with `npx wrangler secret put`.
- The Python is `ci/check_strings.py`, a standard library script, and `docs/pelicanconf.py`, the site's settings.
  ruff checks and formats both (`ruff.toml`, in pre-commit and Super-linter), pinned in `.pre-commit-config.yaml`.
  To type-check the site's settings: `cd docs && uv run --with mypy --with types-Markdown mypy --strict pelicanconf.py`.
- News for the site is a post in `docs/news/` and one with the same filename in `docs/sv/news/`, named `YYYY-MM-DD-name.md`,
  without a heading: the title comes from the front matter. Never rename a published post, since feed readers would show it
  again as new.
- The site's pages link to each other's `.md` files, so that links work on GitHub too. `make publish` fails on
  any warning, a link to a missing page included.
- Texts and settings in App Store Connect are changed in `ios/fastlane/`, not on the web, and sent with fastlane from a Mac
  (`docs/testflight.md`). `fastlane metadata`, `fastlane screenshots` and `fastlane testflight_info` change what Apple has,
  so run them only when asked to. fastlane doesn't build, upload or submit the app. Never commit the contact person for
  Apple's review.

## Bumped by hand

- `CURRENT_PROJECT_VERSION` in `ios/project.yml`, before each upload to TestFlight. `MARKETING_VERSION` for a new
  release.
- `Expires` in `docs/.well-known/security.txt`, before 1 December 2027. The file is signed with Peter's key, so any
  change to it breaks the signature. Only Peter can sign it again: see **The site** in `README.md`.
- `whats_new.txt` in `ios/fastlane/testflight/en-US` and `sv`, What to Test in TestFlight, in the same pull request as a change that
  testers will notice, not after the upload. Start the list over after each uploaded build.
- `release_notes.txt` in `ios/fastlane/metadata/en-US` and `sv`, What's New in the App Store, for every version after the
  first. Empty until then.
- `ios/fastlane/screenshots/`, with `just screenshots`, when the app's screens change. On the iPhone Duo, never turn a display on
  or off with `simctl io screenConfig power`: SpringBoard crashes. `ios/HingeTests` opens and closes it.
- `overrides` in `server/package.json` holds `ws` at a version without known vulnerabilities, since Wrangler (through
  miniflare) pins an older one. Remove it when `npm view miniflare dependencies.ws` shows 8.23.4 or later.
- The Xcode version in `.github/workflows/ci.yml` (`DEVELOPER_DIR`), when the Mac moves to a newer Xcode.
- `xcodegen` is installed from Homebrew in CI, not pinned. How to pin it is still open in dev-docs. The same
  goes for `fastlane`, which is only used on the Mac.
