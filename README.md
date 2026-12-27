<p align="center">
  <img src="docs/assets/icon.png" width="128" alt="App icon: two overlapping circles">
</p>
<h1 align="center">Roughly There</h1>
<p align="center">Know where the other is, on equal terms.</p>

An iPhone app for two people. Either can check where the other is, and the one who is
checked is notified each time.

<p align="center">
  <img src="docs/assets/home.png" width="230" alt="The partner's tab, with a square area on a map">
  <img src="docs/assets/sharing.png" width="230" alt="The I share screen, with places and a route">
  <img src="docs/assets/place.png" width="230" alt="Adding a place by moving a map under a circle">
</p>

- **No silent checks.** A notification is sent for each one, and the history shows both of you exactly what was shown.
- **Same rules both ways.** Each picks a maximum number of checks a day, and the lower one applies to both.
- **Own level of detail.** Exact, 100 m, 200 m, 500 m, 1 km, 2 km, 10 km, 50 km or nothing.
- **Places** (work, gym, shops) share a name and an area, never where inside. Each is a circle or a rectangle, with its own size.
- **The exact position, once.** Either can ask for it. The other says yes or no each time, or turns such requests off.
- **Private time** shows a message and a rougher position for a while.
- **Routes** show "On route" where there is no signal, such as in the subway.
- **End-to-end encrypted.** The server cannot read positions, place names or messages.

> **Status:** early version. Push, background answers and route tracking are not yet tested on real iPhones.

## Documentation

|                                                                  |                                                                    |
| ---------------------------------------------------------------- | ------------------------------------------------------------------ |
| [Using the app](docs/guide.md)                                   | Pairing, places, routes and private time                           |
| [Build it yourself](docs/build.md)                               | From zero, for someone new to Xcode                                |
| [Run the server](docs/server.md)                                 | Free on Cloudflare, with nothing to manage, and push notifications |
| [TestFlight](docs/testflight.md)                                 | Uploading, inviting, and App Store Connect with fastlane           |
| [How it works](docs/how-it-works.md)                             | Design, what the server can see, known limits                      |
| [Privacy policy](docs/privacy.md) and [support](docs/support.md) | Templates to fill in                                               |

## Quick start

With Node 22.13 or later, and a Mac with Xcode for the app:

```sh
(cd server && npm ci && npm test && npm start)
(cd core && swift test)
(cd ios && xcodegen generate && open RoughlyThere.xcodeproj)
```

`AnswerBuilder` in `core` is the only code that turns a position into something to share. Start there.

## Commands

The `Justfile` has the commands to look after the system. Install [just](https://just.systems) with `brew install just`,
and run `just` to list them. The most common:

| Command              | What it does                                             |
| -------------------- | -------------------------------------------------------- |
| `just check`         | Runs all checks before a commit, at the same time        |
| `just screenshots`   | Takes the screenshots, in both languages                 |
| `just store-fetch`   | Shows how App Store Connect differs from `ios/fastlane/` |
| `just deploy-server` | Tests the server and puts it on Cloudflare               |

Those that change something live ask first.

## Languages

The app and the site are in English and Swedish. English texts are in the code, and are the names of the Swedish ones:

- `ios/App/sv.lproj` has the texts of the app and the notifications. The server only sends the names of notification texts.
- `core/Sources/RoughlyThereCore/Resources/sv.lproj` has those of the answers, the levels of detail and the errors.
- `docs/sv` has the Swedish pages of the site, with the same filenames as the English ones.

`ci/check_strings.py` stops a pull request where a text in the app has no Swedish.

## Checks

Every pull request runs the tests, builds the app, and runs Super-linter and SwiftLint. OSV-Scanner looks for
known vulnerabilities every night, and Dependabot proposes updates a week after they are released.
Updates to GitHub Actions and smaller npm updates merge by themselves when the checks pass.

The app is built only for pull requests that change `core/`, `ios/`, `server/`, `ci/` or the CI workflow, since
it needs a Mac runner. A push to `main` skips it: the pull request already built that code. To build it anyway,
run the CI workflow by hand under **Actions**.

Screenshots of every screen, in English and Swedish, come from the **Screenshots** workflow, which runs on
Mondays and can be run by hand under **Actions**. They are not taken for pull requests: on GitHub's runners the
simulator's first boot takes the whole machine for minutes. They show iOS 26, since the
simulator overloads GitHub's runner with Xcode 27. The images are under the run's artifacts, one per
language, with a log. GitHub deletes them after 30 days. To take them on a Mac instead, run `just screenshots`.
They end up in `screenshots/`, and those for the App Store are also copied to `ios/fastlane/screenshots/`. Look at
them before you commit them. It also takes those from an iPhone Duo, which the workflow doesn't, since that needs iOS 27.1. A small
UI test, `ios/HingeTests`, opens and closes the simulated phone. [TestFlight](docs/testflight.md) describes how to send them.

## Issues and contributions

Report bugs and ideas as [issues](https://github.com/reuteras/roughly-there/issues), in English or Swedish.
Security problems go privately, as described in [SECURITY.md](SECURITY.md).

Pull requests are welcome, but open an issue first for anything larger than a fix. A pull request needs the
[checks](#checks) to pass, and every text in both English and Swedish. `AGENTS.md` has the rules for the code.

## License

[MIT](LICENSE).

## The site

`docs/` is also the site [roughlythere.app](https://roughlythere.app).
[Pelican](https://getpelican.com) builds it from the Markdown pages, as for reuteras.com, and Cloudflare Workers serves it (static files
only, no code). It is a separate Worker from the server. In `docs/`, `pelicanconf.py` has the build settings, `theme/templates/page.html`
the page layout, `wrangler.jsonc` the Worker's settings, `_headers` the response headers and `_redirects` the redirects.

Cloudflare builds and publishes each change to `main`. Connect it once, in the dashboard under
**Workers & Pages > Create > Import a repository**:

| Setting                   | Value                               |
| ------------------------- | ----------------------------------- |
| Worker name               | `roughlythere-site`                 |
| Production branch         | `main`                              |
| Builds for other branches | Off                                 |
| Root directory            | `docs`                              |
| Build command             | `uv sync --locked && make publish`  |
| Deploy command            | `npx wrangler deploy` (the default) |
| Build watch paths         | Include `docs/*`                    |

uv is in Cloudflare's build image. It installs the Python in `docs/.python-version` and exactly the packages in `docs/uv.lock`.

- The first deploy connects `roughlythere.app` by itself. It fails if the domain already has a DNS record of type A, AAAA or CNAME with
  the name `@`, so remove that first.
- `www.roughlythere.app`: add a proxied DNS record (AAAA, `www`, `100::`) and a redirect rule from the template
  **Redirect from WWW to root**. A `_redirects` file cannot match a host.
- Mail for `support@roughlythere.app` is at Fastmail: add the MX, SPF and DKIM records that Fastmail shows for the domain.
  If you run your own copy, put your own details in the privacy policy, the support page, `docs/.well-known/security.txt`,
  `docs/pgp-key.txt` and `SECURITY_TXT` in `server/wrangler.jsonc`.
- `docs/.well-known/apple-app-site-association` lets iOS open invite links, such as `https://roughlythere.app/join#…`, in the app. It
  names the app by team ID and bundle ID, and the app names the site in `ios/project.yml`. Apple's servers fetch the file, and phones get
  Apple's copy when the app is installed or updated, so publish a change before testing it.
- `security.txt` covers `roughlythere.app`, `www` and `api`, and expires on 1 December 2027. Move the date forward before then.
  `docs/pgp-key.txt` is a copy of the public key at <https://reuteras.com/pgp-key.txt>. If the key changes, replace both.

**Sign `security.txt` again after every change**, on the computer with the private key: `just sign-security-txt` opens the text
without the old signature in `$EDITOR`, and signs it when you close the editor. Once it is published, `just verify-security-txt`
checks the signature and that the site has the same file.

**News** is one Markdown file for each post, with the same name in `docs/news/` and `docs/sv/news/`, such as
`2026-12-26-news-feed.md`. The date in the name is the post's date, and the front matter has the `title`. The build adds the post to
`/news` and to the Atom feed, one for each language: `/feeds/news.atom.xml` and `/feeds/nyheter.atom.xml`. Don't rename a published
post, since feed readers would show it again as new.

Feed readers can't answer Cloudflare's "are you human" checks, so the feeds must never get one. In the dashboard for the domain:

- **Security > Settings > Bot traffic**: keep **Bot fight mode** off. It covers the whole domain, the app's server included, and
  [no rule can skip it](https://developers.cloudflare.com/bots/get-started/bot-fight-mode/#limitations).
- **Security > Security rules > Create rule > Custom rules**: add the rule below, and place it first. Choose the action **Skip**, and
  every option it offers: remaining custom rules, rate limiting rules, managed rules, Super Bot Fight Mode rules, and under more
  components also Browser Integrity Check, Security Level and User Agent Blocking.

```text
(http.host eq "roughlythere.app" and starts_with(http.request.uri.path, "/feeds/"))
```

- If you ever turn on **Under Attack mode**, turn it off for the same addresses with a configuration rule.

To see the site on your own computer, install [uv](https://docs.astral.sh/uv/) (`brew install uv`) and run `cd docs && make serve`. It
builds the site again on every change, at <http://localhost:8000>.

The pages link to each other's `.md` files, such as `[the guide](guide.md)`, so that the links also work on GitHub. The build turns
them into the pages' addresses and stops if a link points to a page that does not exist. It also turns `- [ ]` lists into checkboxes,
as GitHub does.
