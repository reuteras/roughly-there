# Commands to look after the system. `just` lists them. Install it with `brew install just`.
# CI doesn't use this file: when a check changes here, change AGENTS.md and .github/workflows/ too.

set shell := ["bash", "-euo", "pipefail", "-c"]

security_txt := "docs/.well-known/security.txt"
# The fingerprint of the public key in docs/pgp-key.txt.
signer := "AD76F38C807C6FACAA6199F64CBEAB69E35E1833"
simulator := "-project RoughlyThere.xcodeproj -scheme RoughlyThere -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO"

# The simulators for `just phones`.
phone_a := "iPhone 18 Pro"
phone_b := "iPhone 17"
# Where phone A can be: Mariatorget, Riksdagen, and the subway station Gamla stan between them.
home := "59.3171,18.0637"
work := "59.3275,18.0675"
station := "59.3233,18.0676"

[private]
default:
    @just --list --unsorted

# Everything to run before a commit, at the same time
[group('checks')]
[parallel]
check: lint check-server check-core check-docs check-app

# Formatting, secrets, Markdown and Python, with pre-commit
[group('checks')]
lint:
    pre-commit run --all-files

# The server's tests
[group('checks')]
check-server:
    cd server && npm ci && npm test

# The tests of the shared Swift code
[group('checks')]
check-core:
    cd core && swift test -Xswiftc -warnings-as-errors

# Build the site, and fail on any warning
[group('checks')]
check-docs:
    cd docs && uv sync --locked && make publish

# Build the app for the simulator, and fail on any warning
[group('checks')]
check-app: project
    cd ios && xcodebuild {{ simulator }} SWIFT_TREAT_WARNINGS_AS_ERRORS=YES -quiet build

# SwiftLint as in CI. Needs Docker, so it is not part of `check`
[group('checks')]
swiftlint:
    docker build -t swiftlint ci/swiftlint
    docker run --rm -v "$PWD:$PWD" -w "$PWD" swiftlint lint --strict --no-cache

# Make the Xcode project from ios/project.yml
[group('development')]
project:
    cd ios && xcodegen generate

# Start the app on two simulators, to be both people, the second in Swedish. Uses the live server, or another: just phones http://127.0.0.1:8080
[group('development')]
phones server="": project
    #!/usr/bin/env bash
    set -euo pipefail
    # Signed, unlike the other builds: the folder shared with the extension needs it.
    (cd ios && xcodebuild -project RoughlyThere.xcodeproj -scheme RoughlyThere \
        -destination 'generic/platform=iOS Simulator' -derivedDataPath ../.build/phones -quiet build)
    start() {
        echo "Starting $1"
        xcrun simctl bootstatus "$1" -b >/dev/null
        xcrun simctl location "$1" set "$2"
        xcrun simctl install "$1" .build/phones/Build/Products/Debug-iphonesimulator/RoughlyThere.app
        xcrun simctl launch "$1" net.reuteras.roughlythere >/dev/null
    }
    # On a new or wiped phone, iOS never answers the first request for a push address, and doesn't repeat it until the
    # phone is restarted.
    prepare() {
        xcrun simctl bootstatus "$1" -b >/dev/null
        if xcrun simctl get_app_container "$1" net.reuteras.roughlythere >/dev/null 2>&1; then return; fi
        start "$1" "$2"
        echo "$1 is new, so it is restarted once"
        sleep 20
        xcrun simctl shutdown "$1"
    }
    # The whole phone, so that notifications and the questions from iOS are in Swedish too.
    swedish() {
        xcrun simctl bootstatus "$1" -b >/dev/null
        if xcrun simctl spawn "$1" defaults read -g AppleLanguages 2>/dev/null | sed -n 2p | grep -q sv; then return; fi
        echo "Changing $1 to Swedish"
        xcrun simctl spawn "$1" defaults write -g AppleLanguages -array sv-SE en-SE
        xcrun simctl spawn "$1" defaults write -g AppleLocale sv_SE
        xcrun simctl shutdown "$1"
    }
    if [ -n "{{ server }}" ]; then export SIMCTL_CHILD_ROUGHLYTHERE_SERVER="{{ server }}"; fi
    # The windows. Xcode 27 has Device Hub instead of the Simulator app.
    open "$(xcode-select -p)/../Applications/DeviceHub.app"
    prepare "{{ phone_a }}" {{ home }} &
    prepare "{{ phone_b }}" 59.3326,18.0649
    wait
    start "{{ phone_a }}" {{ home }}
    swedish "{{ phone_b }}"
    start "{{ phone_b }}" 59.3326,18.0649

# Wipe both simulators, to start over with `just phones`. Everything on them is deleted, the app's keys and history included
[confirm("Wipe the simulators for phone A and phone B? (y/N)")]
[group('development')]
wipe-phones:
    #!/usr/bin/env bash
    set -euo pipefail
    # A running phone can't be erased.
    stop() {
        echo "Stopping $1"
        # Gives an error for one that is already off.
        xcrun simctl shutdown "$1" 2>/dev/null || true
        for _ in $(seq 30); do
            if xcrun simctl list devices | grep -F "$1 (" | grep -q "(Shutdown)"; then return; fi
            sleep 1
        done
        echo "$1 is still on after 30 seconds. Restart the Mac if it doesn't stop." >&2
        exit 1
    }
    stop "{{ phone_a }}"
    stop "{{ phone_b }}"
    xcrun simctl erase "{{ phone_a }}" "{{ phone_b }}"
    echo "Both are wiped. Start over with: just phones"

# Move phone A home, to Mariatorget
[group('development')]
a-home:
    xcrun simctl location "{{ phone_a }}" set {{ home }}

# Move phone A to work, in Riksdagen
[group('development')]
a-work:
    xcrun simctl location "{{ phone_a }}" set {{ work }}

# Let phone A leave home and stop at Gamla stan, in 40 seconds. "On route" needs a route from home to work in the app
[group('development')]
a-travel: a-home
    # iOS must notice that it leaves, so it moves there instead of jumping.
    sleep 5
    xcrun simctl location "{{ phone_a }}" start --speed=25 {{ home }} {{ station }}
    sleep 35
    xcrun simctl location "{{ phone_a }}" set {{ station }}

# The site on http://localhost:8000, built again on every change
[group('development')]
serve-docs:
    cd docs && make serve

# The server on http://127.0.0.1:8080
[group('development')]
serve-server:
    cd server && npm ci && npm start

# Take all screenshots, and copy the App Store's to ios/fastlane/screenshots/
[group('app store connect')]
screenshots: project
    #!/usr/bin/env bash
    set -euo pipefail
    (cd ios && xcodebuild {{ simulator }} -configuration Debug -derivedDataPath ../.build/app -quiet build)
    trap 'ci/screenshots.sh stop' EXIT
    ci/screenshots.sh start .build/app/Build/Products/Debug-iphonesimulator/RoughlyThere.app
    for language in en sv; do
        ci/screenshots.sh take "$language"
        ci/screenshots.sh check "$language"
    done
    ci/screenshots.sh stop
    # The iPhone Duo's two displays. A UI test opens and closes it.
    (cd ios && xcodebuild build-for-testing -project RoughlyThere.xcodeproj -scheme HingeTests \
        -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO -derivedDataPath ../.build/hinge -quiet)
    export SHOTS=outer
    ci/screenshots.sh start .build/app/Build/Products/Debug-iphonesimulator/RoughlyThere.app
    for SHOTS in outer inner; do
        ci/screenshots.sh pose
        for language in en sv; do
            ci/screenshots.sh take "$language"
            ci/screenshots.sh check "$language"
        done
    done
    ci/screenshots.sh store

# Overwrite ios/fastlane/metadata/ with what App Store Connect has, and show what differs
[group('app store connect')]
store-fetch:
    cd ios && fastlane fetch
    git status --short ios/fastlane/metadata
    git --no-pager diff ios/fastlane/metadata

# Send the App Store texts, after a preview
[confirm("Change the texts in App Store Connect? (y/N)")]
[group('app store connect')]
store-metadata:
    cd ios && fastlane metadata

# Replace the App Store screenshots, after a preview
[confirm("Replace the screenshots in App Store Connect? (y/N)")]
[group('app store connect')]
store-screenshots:
    cd ios && fastlane screenshots

# Send TestFlight's test information, for the latest build
[confirm("Change the test information in TestFlight? (y/N)")]
[group('app store connect')]
store-testflight:
    cd ios && fastlane testflight_info

# Put the server on Cloudflare
[confirm("Deploy this folder's server to Cloudflare? (y/N)")]
[group('server')]
deploy-server: check-server
    cd server && npm run deploy

# Follow the live server's log
[group('server')]
server-logs:
    cd server && npm ci && npm run logs

# Edit security.txt and sign it again. Needs the private key
[group('yearly')]
sign-security-txt:
    #!/usr/bin/env bash
    set -euo pipefail
    work=$(mktemp -d)
    trap 'rm -r "$work"' EXIT
    gpg --output "$work/security.txt" --decrypt {{ security_txt }}
    ${EDITOR:-nano} "$work/security.txt"
    gpg --local-user {{ signer }} --digest-algo SHA512 --output "$work/signed.txt" --clearsign "$work/security.txt"
    gpg --verify "$work/signed.txt"
    cp "$work/signed.txt" {{ security_txt }}

# Check the signature of security.txt, and that the site has the same file
[group('yearly')]
verify-security-txt:
    gpg --verify {{ security_txt }}
    curl --fail --silent --show-error https://roughlythere.app/.well-known/security.txt | cmp - {{ security_txt }}
    @echo "The site has the same file."
