# Commands to look after the system. `just` lists them. Install it with `brew install just`.
# CI doesn't use this file: when a check changes here, change AGENTS.md and .github/workflows/ too.

set shell := ["bash", "-euo", "pipefail", "-c"]

security_txt := "docs/.well-known/security.txt"
# The fingerprint of the public key in docs/pgp-key.txt.
signer := "AD76F38C807C6FACAA6199F64CBEAB69E35E1833"
simulator := "-project RoughlyThere.xcodeproj -scheme RoughlyThere -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO"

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
