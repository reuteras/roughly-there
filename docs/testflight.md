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

Check these against your own version before using them. Add Swedish as a language for the Swedish texts, which are on
[the Swedish page](sv/testflight.md).

### App information

- **Subtitle:** Where you are, on equal terms
- **Category:** Lifestyle, and Navigation as the second. Social Networking would make Apple expect a feed with moderation.
- **Content rights:** no third-party content. Apple's maps don't count.
- **Age rating:** none of the content in the questions. A private time message is written text that only the paired partner
  sees, so answer yes if asked about messaging. The privacy policy says the app is not meant for children under 16, so
  choose 16+ if the questionnaire offers a higher rating.
- **Privacy policy address:** [roughlythere.app/privacy](https://roughlythere.app/privacy).

### App privacy

Precise location, other user content (the private time message) and user ID. All linked to the user, for app
functionality. Tracking, in Apple's sense of advertising or data brokers: no. Positions and messages are encrypted
end-to-end, but declaring them is the cautious choice. `ios/App/PrivacyInfo.xcprivacy` declares the same.

### Test information

**Feedback email:** [support@roughlythere.app](mailto:support@roughlythere.app). **Marketing address:** [roughlythere.app](https://roughlythere.app).
No sign-in is needed.

#### Beta description

> Roughly There lets two people who agreed to it check where the other is. Everyone is told about each check and
> decides how much to share: an exact position, a rough area, a place name or nothing.

#### What to test

> Pair two phones, add a place and check each other. Try private time, and a route if you commute.

### Notes for the reviewer

Only for external testers and the App Store. Apple's reviewers read English, so this text is the same for every language.

> The app needs two people. Please install it on two devices. On the first, tap Create invite and share the link.
> On the second, paste it and tap Join. On the first, tap Check if they have joined, compare the codes and tap Same code, approve.
> No sign-in is needed.
>
> Sharing requires consent from both. The person checked always gets a notification and an entry in Settings > History with
> exactly what was shown. Either can stop at once under Settings, where the account can also be deleted.
>
> Background location is used to answer a check while the app is closed, and to notice departure and arrival on routes the
> user added. It is optional: with "While Using", the user answers by tapping Share now.

### For the App Store

Not needed for TestFlight.

- **Version:** App Store Connect starts with a version called 1.0. Submit a build whose `MARKETING_VERSION` is the same,
  and change one of them so that they match. Every later version must be higher.
- **Support address:** [roughlythere.app/support](https://roughlythere.app/support).
- **Copyright:** 2026 Peter Reuterås
- **Availability:** leave out China mainland. Apps there need a Chinese ICP filing number, and App Store Connect asks for
  more forms, such as a security assessment.
- **Keywords:** `location,share,partner,couple,where,find,privacy,consent,check in,family,friends,commute`
- **Screenshots:** 6.9-inch iPhone, from the Screenshots workflow.

#### Promotional text

> Check where your partner is – and they always know you asked. You each decide how much to show: an exact spot, a rough
> area, a place name or nothing.

#### Description

> Roughly There is for two people who want to know roughly where the other is – on equal terms.
>
> NO SILENT CHECKS
> Whenever your partner checks where you are, you are told, and you can see exactly what was shown.
>
> THE SAME RULES BOTH WAYS
> You each choose a maximum number of checks a day. The lower number applies to both of you.
>
> YOUR OWN LEVEL OF DETAIL
> Share an exact position, an area from 100 m to 50 km wide, or nothing at all. Inside a place you added, such as work
> or the gym, only its name is shown – never where in it you are.
>
> PRIVATE TIME
> Show a message of your choice and a rougher position for a while.
>
> ON ROUTE
> Add your commute, and checks answer "On route" even in the subway, where a phone has no position.
>
> PRIVATE BY DESIGN
> Positions are encrypted between your two phones, so not even the server can read them. No ads, no tracking, no
> account with your name.
>
> Roughly There is not an emergency service: an answer can be late, missing or wrong.

## Ask for instant wake-ups

iOS doesn't wake an app that was swiped away. Apple has a special permission for location sharing, the
[Location Push Service Extension](https://developer.apple.com/documentation/corelocation/creating-a-location-push-service-extension).
You must request it from Apple, and the app needs further work to use it. A text to start from:

> Our app lets two consenting people check each other's location. The person checked is always notified and controls precision,
> places and the number of checks a day. We request the entitlement so that a check can be answered when the app is not running.
