---
title: Build it yourself
---

# Build it yourself

This guide assumes that you have never made an iPhone app. It takes you from nothing to the app
running on your Mac, and then on a phone.

## What you need

| For                   | You need                                                                                        |
| --------------------- | ----------------------------------------------------------------------------------------------- |
| Trying it on your Mac | A Mac that runs a current Xcode. No Apple developer account                                     |
| Running it on iPhones | Also an [Apple Developer Program](https://developer.apple.com/programs/) membership, $99 a year |

A free Apple account is not enough for a phone, since it cannot make apps with push notifications.

Some words you will meet:

- **Xcode**: Apple's program for making apps.
- **Simulator**: an iPhone in a window on your Mac.
- **Terminal**: a Mac app where you type commands. Find it with Spotlight (⌘ Space).
- **Bundle ID**: the app's unique name, such as `com.yourname.roughlythere`.
- **Signing**: how Apple knows who made the app. Xcode does nearly all of it.

## Part 1: On your Mac

### 1. Install the tools

1. Install **Xcode** from the Mac App Store. It is large, so allow time.
2. Open Xcode once. Accept the terms, and let it install the **iOS** platform when it asks.
3. Install [Homebrew](https://brew.sh) by pasting the command from its front page into Terminal.
4. In Terminal:

```sh
brew install xcodegen node git
```

### 2. Get the code

On the repository's page on GitHub, choose **Code > Download ZIP**, and unzip it. If you use Git, clone it instead.

In Terminal, type `cd` and a space, drag the unzipped folder onto the window and press Return.
You are now "in" that folder.

### 3. Start the server

```sh
cd server
npm ci
npm start
```

It should say `Ready on http://localhost:8080`. This is the same server as on Cloudflare, running on your Mac, without an account.
Leave this window open. Ctrl C stops it.

### 4. Open the project

Open a second Terminal window, go to the unzipped folder in the same way, and run:

```sh
cd ios
xcodegen generate
open RoughlyThere.xcodeproj
```

`xcodegen` makes the Xcode project from `project.yml`. **Change settings in `project.yml`, not in
Xcode**, and run `xcodegen generate` again. Otherwise your changes disappear the next time.

### 5. Point the app at your server

1. In Xcode's menu, choose **Product > Scheme > Edit Scheme…**
2. Choose **Run** on the left and the **Arguments** tab.
3. Under **Environment Variables**, tick `ROUGHLYTHERE_SERVER`.

This affects only the app when started from Xcode.

### 6. Run it

1. At the top of the window, click the device name and pick an iPhone simulator.
2. Press the ▶ button. The first build takes a few minutes.
3. Tap **Create invite** when the app appears.

### 7. Be both people

With [`just`](https://just.systems) installed (`brew install just`), one command builds the app and starts it on two simulators, the second in
Swedish, each with its own position:

```sh
just phones http://127.0.0.1:8080
```

A new simulator is restarted once by itself, since iOS otherwise gives it no address for notifications.

1. In the first, tap **Create invite**, **Send invite** and copy the link. In the second, paste it and tap **Join**.
2. Compare the codes, and tap **Same code, approve** in the first.
3. Check one from the other. A server without a key for notifications can't send any, so keep the app open on the one being checked. It looks
   for checks every 15 seconds.

`just a-home`, `just a-work` and `just a-travel` move the first one. `just wipe-phones` erases both, to start over.

## Part 2: On an iPhone

### 1. Fill in your details

Join the [Apple Developer Program](https://developer.apple.com/programs/enroll/) first. Approval can take a couple of days.
Then edit these in `ios/project.yml`:

| Setting                 | Value                                                                                                                                                                                  |
| ----------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `DEVELOPMENT_TEAM`      | Your Team ID, ten characters, under **Membership details** in your [developer account](https://developer.apple.com/account)                                                            |
| `APP_BUNDLE_IDENTIFIER` | Your own, such as `com.yourname.roughlythere`. Letters, digits, dots and hyphens                                                                                                       |
| `SiteURL`               | Your own copy of the site, also in `associated-domains`, with your app in `docs/.well-known/apple-app-site-association`. Without one, leave it: invites must then be pasted in the app |
| `ServerURL`             | The address of [your server](server.md), such as `https://roughlythere.yourname.workers.dev`                                                                                           |

The server on your Mac won't do for this: phones need one they can always reach.

Run `xcodegen generate` again.

### 2. Sign in and connect

1. In Xcode, open **Xcode > Settings > Accounts** and add your Apple account.
2. Connect the iPhone by cable and tap **Trust** on it.
3. On the iPhone, turn on **Settings > Privacy & Security > Developer Mode**. It restarts. The option appears
   once the phone has been connected to Xcode.
4. In **Edit Scheme…**, untick `ROUGHLYTHERE_SERVER` again.
5. Pick your iPhone at the top and press ▶.

To put the app on your partner's phone without a cable, use [TestFlight](testflight.md).

## Test on two phones

The parts below cannot be tested in a simulator. Try them before relying on the app.

- [ ] A check gives a notification on the other phone
- [ ] It is answered with the other phone locked and the app in the background (location on **Always**)
- [ ] It is also answered after swiping the app away (location on **Always**)
- [ ] With location on **While Using**, it is _not_ answered, but **Share now** in the notification works
- [ ] With notifications turned off for the app, no check is answered by itself
- [ ] At work, only the name is shown, from several spots in the building
- [ ] Private time shows the message and no place
- [ ] After leaving home on a route, a check in flight mode gives "Probably on route" after about 20 seconds
- [ ] Passing a station changes it to "On route"
- [ ] The battery lasts as usual over a normal day

## When something goes wrong

| Message or problem                                             | Try                                                                                                 |
| -------------------------------------------------------------- | --------------------------------------------------------------------------------------------------- |
| `command not found: brew`                                      | Follow the "Next steps" that Homebrew printed when it was installed                                 |
| `Unsupported engine`, or an error from `wrangler`              | `brew upgrade node`, then `npm ci` again                                                            |
| "Signing requires a development team"                          | Set `DEVELOPMENT_TEAM`, run `xcodegen generate`                                                     |
| "Bundle identifier is not available"                           | Someone has it. Choose another                                                                      |
| "Personal development teams do not support Push Notifications" | The paid membership is not active yet, or the wrong team is set                                     |
| App: "could not connect to the server"                         | Is the server running? Is `ROUGHLYTHERE_SERVER` ticked for the simulator, and unticked for a phone? |
| Strange errors after updating the code                         | **Product > Clean Build Folder**, then ▶                                                            |

## Finding your way in the code

- `ios/LocationPush` is the extension that answers when the app is not running, and `ios/Shared` what it has in common with the app.
- `ios/NotificationService` is the extension that takes the sound from notifications during private time.
- `ios/App/HomeView.swift` and the other `…View.swift` files are the screens. Texts are easy to change there, in English.
- `ios/App/sv.lproj/Localizable.strings` has the Swedish texts, and `core/Sources/RoughlyThereCore/Resources/sv.lproj` those of the answers.
- `core/Sources/RoughlyThereCore/Answer.swift` decides what is shared. Read this one first.
- `cd core && swift test` runs the tests of those rules. Run them after a change.

Apple's [SwiftUI tutorials](https://developer.apple.com/tutorials/swiftui) are a good next step.
