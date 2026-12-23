<p align="center">
  <img src="docs/assets/icon.png" width="128" alt="App icon: two overlapping circles">
</p>
<h1 align="center">Roughly There</h1>
<p align="center">Know where the other is, on equal terms.</p>

An iPhone app for two people. Either can check where the other is, and the one who is
checked is always told.

<p align="center">
  <img src="docs/assets/home.png" width="230" alt="The Now screen, with a square area on a map">
  <img src="docs/assets/sharing.png" width="230" alt="The I share screen, with places and a route">
  <img src="docs/assets/place.png" width="230" alt="Adding a place by moving a map under a circle">
</p>

- **Every check is announced.** The person checked is notified, and sees exactly what was shown.
- **Same rules both ways.** Each picks a maximum number of checks a day, and the lower one applies to both.
- **Own level of detail.** Exact, 500 m, 2 km, 10 km, 50 km or nothing.
- **Places** (work, gym, shops) share only a name, never where inside. Each has its own size, 50 m to 3 km.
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
| [TestFlight](docs/testflight.md)                                 | Uploading, inviting, and texts for Apple's review                  |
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
simulator's first boot takes the whole machine for minutes. The images are under the run's artifacts.

## Issues and contributions

Report bugs and ideas as [issues](https://github.com/reuteras/roughly-there/issues), in English or Swedish.
Security problems go privately, as described in [SECURITY.md](SECURITY.md).

Pull requests are welcome, but open an issue first for anything larger than a fix. A pull request needs the
[checks](#checks) to pass, and every text in both English and Swedish. `AGENTS.md` has the rules for the code.

## License

[MIT](LICENSE).

## The site

`docs/` is also the site [roughlythere.app](https://roughlythere.app).
[Jekyll](https://jekyllrb.com) builds it, and Cloudflare Workers serves it (static files only, no code). It is a separate Worker from the
server. `docs/wrangler.jsonc` has its settings, `_headers` the response headers and `_redirects` the redirects.

Cloudflare builds and publishes each change to `main`. Connect it once, in the dashboard under
**Workers & Pages > Create > Import a repository**:

| Setting                   | Value                                                 |
| ------------------------- | ----------------------------------------------------- |
| Worker name               | `roughlythere-site`                                   |
| Production branch         | `main`                                                |
| Builds for other branches | Off                                                   |
| Root directory            | `docs`                                                |
| Build command             | `bundle install && bundle exec jekyll build`          |
| Deploy command            | `npx wrangler deploy` (the default)                   |
| Build variables           | `BUNDLE_FROZEN` = `true`, `JEKYLL_ENV` = `production` |
| Build watch paths         | Include `docs/*`                                      |

- The first deploy connects `roughlythere.app` by itself. It fails if the domain already has a DNS record of type A, AAAA or CNAME with
  the name `@`, so remove that first.
- `www.roughlythere.app`: add a proxied DNS record (AAAA, `www`, `100::`) and a redirect rule from the template
  **Redirect from WWW to root**. A `_redirects` file cannot match a host.
- Turn on **Email Routing** for `support@roughlythere.app`. If you run your own copy, put your own details in the
  privacy policy, the support page and `docs/.well-known/security.txt`.
- `security.txt` expires on 1 December 2027. Move the date forward before then.

To see the site on your own computer, run `cd docs && bundle install && bundle exec jekyll serve`. On a Mac, first run `brew install ruby`
and follow what it says about `PATH`, since the Ruby that comes with macOS is too old.
