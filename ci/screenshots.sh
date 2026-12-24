#!/bin/bash
# Takes the app's screenshots in one language, from a simulator. Used by screenshots.yml.
#
#   ci/screenshots.sh start <app>                    boots the simulator and installs the app
#   ci/screenshots.sh take <language> [<screen>...]  takes screenshots (default: all) to screenshots/<language>/
#   ci/screenshots.sh check <language>               fails if a screenshot is missing or blank
#   ci/screenshots.sh stop                           shuts the simulator down
#   ci/screenshots.sh store                          copies the App Store's to ios/fastlane/screenshots/
#
# Everything is also written to screenshots/log/, along with the load on the machine: when GitHub's
# runner freezes, the job's own log is lost, and the uploaded files are all that is left.
# Runs in the bash 3.2 that macOS has.
set -euo pipefail

bundle=net.reuteras.roughlythere
screens="pairing approve home private sharing place route history settings"
# Those for the App Store, in the order they are shown there.
store_screens="home sharing private place route history"

# Runs a command, and stops it after the given number of seconds (macOS has no timeout).
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }

say() { echo "$(date +%T) $*"; }

# The state of the simulator: Booted, Shutting Down, Shutdown.
state() { xcrun simctl list devices | grep "$device" | sed 's/.*(\([A-Za-z ]*\)) *$/\1/'; }

# bootstatus ends with "Status=4294967295, isTerminal=YES", which means finished, not failed.
boot() {
    say "Booting"
    limit 240 xcrun simctl bootstatus "$device" -b || true
    [ "$(state)" = Booted ]
}

restart() {
    say "Restarting the simulator, which is $(state)"
    limit 60 xcrun simctl shutdown "$device" || true
    for _ in $(seq 60); do
        if [ "$(state)" = Shutdown ]; then break; fi
        sleep 1
    done
    boot
}

# After a boot the simulator indexes and migrates for minutes, and starves everything else. Wait until the
# load is down, but not for ever: the screenshots may work anyway.
settle() {
    local load
    for _ in $(seq 40); do
        load=$(sysctl -n vm.loadavg | awk '{ print int($2) }')
        if [ "$load" -lt 30 ]; then
            say "Settled, the load is $load"
            return
        fi
        say "Waiting for the simulator to settle, the load is $load"
        sleep 15
    done
    echo "::warning::The simulator did not settle, the load is $load"
}

# A screen that hangs is almost empty, and so compresses to very little.
good() { [ -f "$1" ] && [ "$(wc -c <"$1")" -ge 100000 ]; }

# Starts the app on a screen and takes the screenshot.
capture() {
    local language=$1 screen=$2 file="screenshots/$1/$2.png" pause=5
    # The first start is slow, and maps are fetched.
    case $screen in pairing | home | place) pause=12 ;; esac
    rm -f "$file"
    limit 120 env SIMCTL_CHILD_DEMO="$screen" xcrun simctl launch --terminate-running-process \
        "$device" "$bundle" -AppleLanguages "($language)" -AppleLocale "${language}_SE" &&
        sleep "$pause" &&
        limit 60 xcrun simctl io "$device" screenshot "$file" &&
        good "$file"
}

start() {
    # The second sample is the one with the processes' real CPU use.
    nohup bash -c 'while sleep 20; do date +%T; top -l 2 -s 2 -n 12 -o cpu; done' \
        >screenshots/log/load.log 2>&1 </dev/null &
    echo $! >screenshots/log/load.pid
    boot || restart
    sleep 30 # The load rises for a while after the boot.
    settle
    say "Installing the app"
    limit 120 xcrun simctl install "$device" "$1" ||
        { restart && limit 120 xcrun simctl install "$device" "$1"; }
}

# Any simctl command can hang, on any screen. So try again, the last time with the simulator restarted,
# and go on with the other screens if that fails too: check reports what is missing.
take() {
    local language=$1 screen attempt
    shift
    # shellcheck disable=SC2086 # A list of words.
    if [ $# = 0 ]; then set -- $screens; fi
    mkdir -p "screenshots/$language"
    for screen in "$@"; do
        for attempt in 1 2 3; do
            say "$language/$screen, attempt $attempt"
            if [ "$attempt" = 3 ]; then restart || true; fi
            if capture "$language" "$screen"; then continue 2; fi
            echo "::warning::$language/$screen failed, attempt $attempt"
        done
    done
}

stop() {
    if [ -f screenshots/log/load.pid ]; then
        kill "$(cat screenshots/log/load.pid)" || true
        rm screenshots/log/load.pid
    fi
    limit 60 xcrun simctl shutdown "$device"
}

check() {
    local screen missing=""
    for screen in $screens; do
        good "screenshots/$1/$screen.png" || missing="$missing $1/$screen"
    done
    if [ -n "$missing" ]; then
        echo "::error::Missing or blank screens:$missing"
        return 1
    fi
}

# Apple takes no transparency, so these are JPEG, of a quality that keeps them under pre-commit's limit of 500 KB.
# The App Store shows them in the order of their names.
store() {
    local language folder screen number size
    for language in en sv; do
        folder=ios/fastlane/screenshots/$language
        if [ "$language" = en ]; then folder=ios/fastlane/screenshots/en-US; fi
        mkdir -p "$folder"
        number=0
        for screen in $store_screens; do
            number=$((number + 1))
            size=$(sips -g pixelWidth -g pixelHeight "screenshots/$language/$screen.png" | awk '/pixel/ { printf "%s ", $2 }')
            case $size in
            "1320 2868 " | "1290 2796 " | "1260 2736 ") ;;
            *)
                echo "::error::$language/$screen is $size, which is not a size Apple takes for a large iPhone"
                return 1
                ;;
            esac
            sips -s format jpeg -s formatOptions 80 "screenshots/$language/$screen.png" \
                --out "$folder/$number-$screen.jpg" >/dev/null
        done
        say "Copied $number screenshots to $folder"
    done
}

main() {
    local command=$1
    shift
    if [ "$command" != check ] && [ "$command" != store ]; then
        # The newest Pro Max with the newest iOS: Apple requires pictures from a large iPhone (docs/testflight.md).
        device=$(xcrun simctl list devices available -j |
            jq -r '[.devices | to_entries | sort_by(.key)[].value | sort_by(.name)[] |
                select(.name | test("^iPhone [0-9]+ Pro Max$"))] | last.udid // empty')
        if [ -z "$device" ]; then
            echo "::error::There is no iPhone Pro Max simulator. Add one in Xcode, under Window > Devices and Simulators" >&2
            return 1
        fi
    fi
    case $command in
    start) start "$@" ;;
    take) take "$@" ;;
    check) check "$@" ;;
    stop) stop ;;
    store) store ;;
    *)
        echo "Unknown command: $command" >&2
        return 2
        ;;
    esac
}

mkdir -p screenshots/log
main "$@" 2>&1 | tee -a screenshots/log/screenshots.log
