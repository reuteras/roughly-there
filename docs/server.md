---
title: Run the server
---

# Run the server

The phones find each other through a small server. It runs on [Cloudflare Workers](https://workers.cloudflare.com): you upload
the code, and Cloudflare does the rest. There is no machine to update, no domain to buy and no certificate to renew.

The free plan allows [100,000 requests a day](https://developers.cloudflare.com/durable-objects/platform/pricing/). Two people use a tiny part of that.

## Put it online

You need [Node](https://nodejs.org), which is only used to upload. On a Mac: `brew install node`.

1. Create a free account at [Cloudflare](https://dash.cloudflare.com/sign-up).
2. In Terminal, go to the `server` folder and run:

```sh
npm ci
npx wrangler login      # opens your browser
npm run deploy
```

The server is then at `https://api.roughlythere.app`, which
Cloudflare sets up by itself. It can take a few minutes the first time. Open
[api.roughlythere.app/health](https://api.roughlythere.app/health). It should show `{"ok":true,"push":false}`.

**Running your own copy?** Change `routes` in `server/wrangler.jsonc` to a domain in your Cloudflare account, or remove
`routes` and set `workers_dev` to `true` to use only the free address, such as `https://roughlythere.yourname.workers.dev`.
Also remove `SECURITY_TXT`, or change it to your own `security.txt`, so that reports about your server reach you.

`ratelimits` stops a flood of requests from one network. Its `namespace_id` can be any number that nothing else in your Cloudflare account uses.

This address is the `ServerURL` when you [build the app](build.md).

## Turn on notifications

1. In your [Apple developer account](https://developer.apple.com/account/resources/authkeys/list), under **Keys**, add a key with
   **Apple Push Notifications service (APNs)**. If asked, let it work for both sandbox and production.
2. Download the `.p8` file. **It can be downloaded only once.** Keep it somewhere safe, and never put it in Git.
3. In the `server` folder, save four secrets on Cloudflare. The first reads the file, and the others ask you to paste a value:

```sh
npx wrangler secret put APNS_KEY < ~/Downloads/AuthKey_XXXXXXXXXX.p8
npx wrangler secret put APNS_KEY_ID
npx wrangler secret put APNS_TEAM_ID
npx wrangler secret put APNS_TOPIC
```

| Secret         | Value                                                     |
| -------------- | --------------------------------------------------------- |
| `APNS_KEY_ID`  | Ten characters, shown next to the key and in the filename |
| `APNS_TEAM_ID` | Your Team ID, under **Membership details**                |
| `APNS_TOPIC`   | The app's bundle ID, exactly as in `ios/project.yml`      |

### Check that it works

Open your address with `/push-check` at the end. It asks Apple to notify a phone that does not exist, which shows whether
Apple accepts your key. You don't need the app for this. It closes by itself when the first phone with notifications has connected,
and then shows `setup_done`.

| Answer                              | Meaning                                                                                                    |
| ----------------------------------- | ---------------------------------------------------------------------------------------------------------- |
| `ok` for both                       | Notifications are ready                                                                                    |
| `403 InvalidProviderToken`          | The key, key ID or team ID is wrong                                                                        |
| `400 TopicDisallowed` or `BadTopic` | The bundle ID is wrong, or the key is not allowed to use it                                                |
| `403 BadEnvironmentKeyInToken`      | The key works for only one of the two. TestFlight uses production, and apps started from Xcode use sandbox |
| `could not reach Apple`             | Cloudflare could not connect. Please report it                                                             |

## Look after it

- **Update:** get the new code, then `npm ci && npm run deploy`. The data stays.
- **See what happens:** `npm run logs` shows requests as they come.
- **Remove everything:** `npx wrangler delete` removes the server and its data.

Cloudflare can restore the database to any moment in the last 30 days, so deleted history is not gone from there until then.
Only you, as the owner of the account, can do that, and positions in it are still encrypted.
