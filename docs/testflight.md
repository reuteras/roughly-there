---
title: TestFlight
---

# Share it through TestFlight

TestFlight is Apple's app for trying apps that are not in the App Store. First get the app running on
[your own phone](build.md), with [notifications](server.md) working.

## Upload

1. In [App Store Connect](https://appstoreconnect.apple.com), choose **Apps > + > New App**. Pick iOS and your bundle ID. The name must be unique in the whole
   App Store. "Roughly There" was not in use in the App Store in the US, UK or Sweden in December 2026, but only this step shows whether it is free. The SKU can be anything.
2. In Xcode, pick **Any iOS Device** at the top, then **Product > Archive**.
3. In the window that opens, choose **Distribute App > App Store Connect** (or **TestFlight Internal Only**) and **Upload**.
4. Wait for the build to appear under **TestFlight** in App Store Connect. It can take a while.
5. Answer the question about encryption. The app uses standard algorithms (X25519, HKDF, ChaCha20-Poly1305) between
   the two phones, in addition to HTTPS, all through Apple's CryptoKit and URLSession: only the encryption in iOS, none of
   its own. For the first build, in December 2026, the answer was **None of the algorithms mentioned above**. You are the
   one declaring this, so read Apple's explanation there. `ITSAppUsesNonExemptEncryption` is false in `ios/project.yml`,
   so later uploads don't ask again. Change it if the app gets encryption that isn't Apple's.

For each new upload, raise `CURRENT_PROJECT_VERSION` in `ios/project.yml` and run `xcodegen generate`.

## Invite

**Internal testers** suit a couple: there is no review.

1. Under **Users and Access**, invite your partner. The Marketing role is enough, limited to this app.
2. Under **TestFlight**, create an internal group and add you both.
3. Both install the **TestFlight** app on the iPhone and accept the invitation.

Builds stop working after 90 days, so upload a new one before then.

**External testers** can be up to 10,000, but Apple reviews the app first.

## In App Store Connect

The texts, the screenshots and some of the settings are files in [`ios/fastlane`](https://github.com/reuteras/roughly-there/tree/main/ios/fastlane), in English and Swedish, and
[fastlane](https://fastlane.tools) sends them to App Store Connect. The rest is filled in by hand, as below. Check it all
against your own version before using it.

### Send the texts and screenshots with fastlane

Once, on your Mac:

1. Install it: `brew install fastlane`.
2. In App Store Connect, under **Users and Access > Integrations > App Store Connect API**, create a team key with the
   role **App Manager**. Download it to `keys/` in the unzipped folder. It can only be downloaded once. This is not the
   key for [notifications](server.md).
3. In the unzipped folder, put the key in the form that fastlane reads. Replace both `KEYID` and `ISSUER` with the key ID
   and the issuer ID from the same page:

```sh
jq -n --arg key_id KEYID --arg issuer_id ISSUER --rawfile key keys/AuthKey_KEYID.p8 '$ARGS.named' \
    > keys/app-store-connect.json
chmod 600 keys/*
```

Never share or commit these files. Git ignores `keys/`.

If you run your own copy, change the bundle ID in `Deliverfile` and `Fastfile`, and the addresses and texts. The English
texts are for **English (U.S.)**. If your app has another English in App Store Connect, rename the `en-US` folders and
change `en-US` in `Fastfile`, or the app gets both.

Then, in `ios/`:

| Command                    | What it does                                                                                              |
| -------------------------- | --------------------------------------------------------------------------------------------------------- |
| `fastlane fetch`           | Overwrites `metadata/` with what App Store Connect has now. `git status` and `git diff` show what differs |
| `fastlane metadata`        | Sends `metadata/` to the App Store page, after you approve a preview. Adds Swedish if it is missing       |
| `fastlane screenshots`     | Replaces the screenshots with those in `screenshots/`, after you approve a preview                        |
| `fastlane testflight_info` | Sends `testflight/` and the notes for the reviewer to TestFlight. Needs an uploaded build                 |

Run `fastlane fetch` first, so that you don't overwrite something you changed on the web. `git restore fastlane/metadata`
brings the files back. An empty or missing file changes nothing in App Store Connect. None of the commands upload a
build, invite anyone or submit anything for review.

With [just](https://just.systems) (`brew install just`), the same commands are `just store-fetch`, `just store-metadata`, `just store-screenshots` and
`just store-testflight`, from any folder. `just` lists all commands.

Phased release and resetting the ratings are chosen in `Deliverfile`, where both are off. `fastlane metadata` removes them
from the version if you turned them on in App Store Connect.

### App information

- **Name, subtitle, categories and the address of the privacy policy:** sent by `fastlane metadata`. The category is Lifestyle,
  and Navigation as the second. Social Networking would make Apple expect a feed with moderation.
- **Content rights:** no third-party content. Apple's maps don't count.
- **Age rating:** none of the content in the questions. A private time message is written text that only the paired partner
  sees, so answer yes if asked about messaging. The privacy policy says the app is not meant for children under 16, so
  choose 16+ if the questionnaire offers a higher rating.

### App privacy

By hand, since Apple doesn't let an API key change it.

Precise location, other user content (the private time message) and user ID. All linked to the user, for app
functionality. Tracking, in Apple's sense of advertising or data brokers: no. Positions and messages are encrypted
end-to-end, but declaring them is the cautious choice. `ios/App/PrivacyInfo.xcprivacy` declares the same.

### Test information

Sent by `fastlane testflight_info`: the [description and what to test](https://github.com/reuteras/roughly-there/tree/main/ios/fastlane/testflight/en-US), the email address for
feedback and the site's address. No sign-in is needed.

### Notes for the reviewer

Only for external testers and the App Store. Apple's reviewers read English, so [the text](https://github.com/reuteras/roughly-there/blob/main/ios/fastlane/metadata/review_information/notes.txt)
is the same for every language. Both `fastlane metadata` and `fastlane testflight_info` send it. Apple also requires
a contact person, whom testers don't see. The same commands send that too, from files that Git ignores. Create them once, in `ios/`:

```sh
cd fastlane/metadata/review_information
echo "First name" > first_name.txt
echo "Last name" > last_name.txt
echo "you@example.com" > email_address.txt
echo "+46701234567" > phone_number.txt
```

`fastlane fetch` overwrites these files too, and empties them if the App Store page has no contact person. Run `fastlane metadata`
before the next fetch, or keep a copy.

With two Macs, one is enough: App Store Connect keeps the contact person, and missing files change nothing. To have the files on both:

1. Copy `keys/app-store-connect.json` to the other Mac, with AirDrop or a password manager. It gives access to your App Store
   Connect account.
2. On the Mac with the files, run `fastlane metadata`. It sends all the App Store texts, after you approve a preview.
3. On the other Mac, commit any changes in `metadata/`, then run `fastlane fetch`. It reads the App Store page, not TestFlight, so
   without step 2 the files are empty.

### For the App Store

Not needed for TestFlight.

- **Version:** App Store Connect starts with a version called 1.0. Submit a build whose `MARKETING_VERSION` is the same,
  and change one of them so that they match. Every later version must be higher.
- **Description, promotional text, keywords, copyright and support address:** in [`metadata`](https://github.com/reuteras/roughly-there/tree/main/ios/fastlane/metadata), sent by
  `fastlane metadata`.
- **Availability:** leave out China mainland. Apps there need a Chinese ICP filing number, and App Store Connect asks for
  more forms, such as a security assessment.
- **Screenshots:** in [`screenshots`](https://github.com/reuteras/roughly-there/tree/main/ios/fastlane/screenshots), sent by `fastlane screenshots`. `just screenshots` takes new
  ones on a Mac, from a Pro Max simulator. [Apple requires](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/) pictures from a large iPhone, such as 1320 × 2868 pixels, and
  scales them down for the others. Those from a regular iPhone or a Pro are not enough. They can't have transparency.
- **Screenshots for iPhone Duo:** required from April 2027 for apps built with the iOS 27.1 SDK or later. `just screenshots` takes them
  too, with Xcode 27.1 or later and an iPhone Duo simulator: 2853 × 2007 pixels from the inner display and 1398 × 2034 from the
  outer. Apple doesn't say whether one of the displays is enough, so there are pictures from both, at most ten together. The App
  Store page then shows that the app is made for iPhone Duo.
- **What's new:** write it in `release_notes.txt` in both languages for every version after the first. The first has none.

## Ask for instant wake-ups

iOS doesn't wake an app that was swiped away. Apple has a special permission for location sharing, the
[Location Push Service Extension](https://developer.apple.com/documentation/corelocation/creating-a-location-push-service-extension).
You must request it from Apple, and the app needs further work to use it. A text to start from:

> Our app lets two consenting people check each other's location. The person checked is always notified and controls precision,
> places and the number of checks a day. We request the entitlement so that a check can be answered when the app is not running.
