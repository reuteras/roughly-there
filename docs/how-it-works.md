---
title: How it works
---

# How it works

## The parts

| Folder    | What                                                                                       |
| --------- | ------------------------------------------------------------------------------------------ |
| `core/`   | Swift package: privacy rules, routes, encryption, API client                               |
| `ios/`    | SwiftUI app                                                                                |
| `server/` | JavaScript server for Cloudflare Workers, storing to a SQLite database in a Durable Object |

## A check, step by step

Before the first check, both phones show a code made from their shared key, and the one who sent the invite approves the other.

1. The server counts the check and notifies the partner's phone.
2. If the app may answer automatically, and notifications are on, it wakes up, applies the owner's rules and sends an encrypted answer.
3. An app that was swiped away doesn't wake up. If location is set to **Always**, Apple starts a small extension of the app instead, which
   answers by the same rules. The server asks for that only when Apple has accepted the notification about the check. The first answer counts.
4. After 20 seconds without an answer, the server hands over the _stored status_, if there is one. The phone leaves it,
   encrypted, when a route or private time starts. It is released only by a check, to the one who asked, and only if Apple accepted the notification.
5. Otherwise the check stays open for 15 minutes.

If Apple didn't accept the notification, an open app shows one itself before it answers. If that fails too, the check waits for a tap.

The first of these that fits decides the answer:

1. Private time: the message, and an area no finer than usual
2. A place: its name, and the area the owner drew unless the detail is **No position**. Never the position in it
3. A route: from, to, when the owner left and the last station
4. The owner's level of detail

## A request for the exact position

This is a check of its own kind, which only a person can answer. It never starts the extension, and is never answered with a stored status.
The app shows the position on a map, and sends that one, encrypted, when the owner says yes. It is at most two minutes old.

A no stays on the phone. The server isn't told, so the person who asked can't tell it from a phone that nobody looked at, and the
request ends after 15 minutes. When the owner has turned requests off, the server sends no notification, but answers the person who asked in the same way.
A request can be open at the same time as a usual check, and both count towards the daily limit.

## What the server can see

| It sees                                               | It does not see                    |
| ----------------------------------------------------- | ---------------------------------- |
| Who is paired with whom                               | Positions                          |
| When checks were made and answered, and of which kind | Names of places, routes and people |
| Daily limits, time zone, push tokens                  | Messages                           |
| Whether requests are allowed                          | Whether you said no to one         |

When a phone leaves a check open, it tells the server why: it had no position, or its owner answers by hand. The person
who asked sees that instead of only "Waiting for an answer". It belongs to the check, and is removed with it after 30 days.

The phones agree on a key with X25519, mixed with a secret in the invite link. The server never gets
that secret, so it cannot pretend to be your partner. Nor does the site, since browsers don't send the part of an address after `#`. All normal answers have the same length, so that size reveals nothing.

The server does decide _when_ things happen. Whoever runs it could drop checks or ignore the daily limit.

## Why there is a server

Phones cannot reliably reach each other directly. The server passes on checks and answers, tells Apple to notify, keeps
the daily limit and the history honest, and holds the stored status until someone checks.

It has no machine of its own. Cloudflare starts it when a request comes, and one small database holds everything.
`service.js` has the rules and knows nothing about Cloudflare, so it could be moved elsewhere.

## Areas

A rough position is a square in a fixed grid. Every check inside the same square gives the same answer, so
many checks don't add up to an exact position. A check just before and one just after crossing a line do reveal that line.

The square is never smaller than what the phone knows. When the position is uncertain, the next level that is wide enough is used instead.

## Leaving, and changing your mind

Whoever stops sharing, deletes the account or turns off automatic answers is obeyed by the phone first, also without a connection. The
settings are read again after the position is found, just before an answer is sent. If a choice can't be saved, such as on a full phone, the app
removes the older settings and says so, since the extension answers nothing without them. The server is told as soon as it can be reached. When a phone
says that its owner answers by hand, the server deletes the stored status and doesn't use it for that check. The phone numbers
what it says about its status, so an older status that arrives late is refused.

## Known limits

- A phone without a connection can't take back a status it has already left with the server. It can be released until the phone is online again, for at most 24 hours.
- An app that was swiped away can only answer if location is set to **Always**. iOS may delay the others, and limits how often it starts the extension.
- iOS follows at most 20 areas per app. Only the ends and stations of routes use them.
- If private time starts without a connection, an earlier "On route" can be shown until the phone is online.
- The server sends a notification for every check, except requests for the exact position that the owner has turned off. It hands over nothing by itself until Apple has accepted it. That does not prove that the
  phone showed it, or that anyone saw it. A phone without a connection gets it later: Apple keeps it for up to 30 days, but only one
  for each app, so after several checks perhaps only the latest. The history has them all, for 30 days or until one of you stops sharing.
- If someone turns notifications off while a status is stored,
  it can be released until it expires or the app next runs.
- If the phone can save a choice neither in its settings nor with its keys, and can't remove the older settings, the app can still answer by them when it
  is closed, until the server knows that you have stopped sharing. The app warns you if that happens. Turning off location for the app stops it from sharing a new position.
- The phone decides what it answers. Someone who changes the app can send anything. Values that make no sense are not shown.
- Anyone with your unlocked phone can change what you share.
- Leaving erases the history for both, including who checked whom.
