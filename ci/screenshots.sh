#!/bin/bash
# Takes the app's screenshots in one language, from a simulator. Used by screenshots.yml.
#
#   ci/screenshots.sh start <app>                    boots the simulator and installs the app
#   ci/screenshots.sh take <language> [<screen>...]  takes screenshots (default: all) to screenshots/<language>/
#   ci/screenshots.sh check <language>               fails if a screenshot is missing or blank
#   ci/screenshots.sh pose                           opens or closes the iPhone Duo
#   ci/screenshots.sh device                         prints the simulator's ID
#   ci/screenshots.sh stop                           shuts the simulator down
#   ci/screenshots.sh store                          copies the App Store's to ios/fastlane/screenshots/
#
# SHOTS says which pictures: phone (default, the newest Pro Max), or the iPhone Duo's outer or inner display. Those
# are saved in screenshots/duo-outer/ and screenshots/duo-inner/, and only have the screens for the App Store.
#
# Everything is also written to screenshots/log/, along with the load on the machine: when GitHub's
# runner freezes, the job's own log is lost, and the uploaded files are all that is left.
# Runs in the bash 3.2 that macOS has.
set -euo pipefail

bundle=net.reuteras.roughlythere
screens="pairing approve setup home exact private sharing place route history settings"
# Those for the App Store, in the order they are shown there.
store_screens="home sharing private place route history"
# On the inner display. Apple takes ten pictures for the iPhone Duo, with both displays together.
inner_screens="home sharing private place"

# The hinge's UI test, built by `just screenshots`.
hinge=.build/hinge/Build/Products

shots=${SHOTS:-phone}
folder=screenshots
display=()
# A screen that hangs is almost empty, and so compresses to very little. The iPhone Duo's inner display is
# larger: all black, it is 106 KB.
smallest=100000
case $shots in
phone) ;;
outer)
    folder=screenshots/duo-outer screens=$store_screens smallest=200000
    display=(--display LCD)
    ;;
inner)
    folder=screenshots/duo-inner screens=$inner_screens smallest=200000
    display=(--display LCD-1)
    ;;
*)
    echo "SHOTS is phone, outer or inner, not $shots" >&2
    exit 2
    ;;
esac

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
    if [ "$shots" != phone ]; then pose; fi
}

# The display that isn't in use is black. Only a UI test can open the phone, and it stays open afterwards.
pose() {
    local test=testClose
    if [ "$shots" = inner ]; then test=testOpen; fi
    say "Setting the hinge with $test"
    limit 240 xcodebuild test-without-building -xctestrun "$(ls "$hinge"/*.xctestrun)" \
        -destination "id=$device" -only-testing:"HingeTests/HingeTests/$test" -quiet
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

good() { [ -f "$1" ] && [ "$(wc -c <"$1")" -ge "$smallest" ]; }

# Starts the app on a screen and takes the screenshot.
capture() {
    local language=$1 screen=$2 file="$folder/$1/$2.png" pause=5
    # The first start is slow, and maps are fetched.
    case $screen in pairing | home | exact | place) pause=12 ;; esac
    rm -f "$file"
    limit 120 env SIMCTL_CHILD_DEMO="$screen" xcrun simctl launch --terminate-running-process \
        "$device" "$bundle" -AppleLanguages "($language)" -AppleLocale "${language}_SE" &&
        sleep "$pause" &&
        limit 60 xcrun simctl io "$device" screenshot ${display[@]+"${display[@]}"} "$file" &&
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
    mkdir -p "$folder/$language"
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
        good "$folder/$1/$screen.png" || missing="$missing $folder/$1/$screen"
    done
    if [ -n "$missing" ]; then
        echo "::error::Missing or blank screens:$missing"
        return 1
    fi
}

# Copies a screenshot for the App Store, if it has one of the sizes given.
# Apple takes no transparency, so these are JPEG, of a quality that keeps them under pre-commit's limit of 500 KB.
copy() {
    local from=$1 to=$2 size quality
    shift 2
    size=$(sips -g pixelWidth -g pixelHeight "$from" | awk '/pixelWidth/ { w = $2 } /pixelHeight/ { print w "x" $2 }')
    case " $* " in
    *" $size "*) ;;
    *)
        echo "::error::$from is $size, which is not one of the sizes Apple takes: $*"
        return 1
        ;;
    esac
    for quality in 80 70 60 50; do
        sips -s format jpeg -s formatOptions "$quality" "$from" --out "$to" >/dev/null
        if [ "$(wc -c <"$to")" -le 500000 ]; then return; fi
    done
    echo "::error::$to is over 500 KB"
    return 1
}

# The App Store shows them in the order of their names, for each kind of phone. fastlane tells the kind by the size.
store() {
    local language to screen number
    for language in en sv; do
        to=ios/fastlane/screenshots/$language
        if [ "$language" = en ]; then to=ios/fastlane/screenshots/en-US; fi
        mkdir -p "$to"
        number=0
        for screen in $store_screens; do
            number=$((number + 1))
            copy "screenshots/$language/$screen.png" "$to/$number-$screen.jpg" 1320x2868 1290x2796 1260x2736
        done
        number=0
        for screen in $inner_screens; do
            number=$((number + 1))
            copy "screenshots/duo-inner/$language/$screen.png" "$to/duo-$(printf %02d $number)-inner-$screen.jpg" 2853x2007 2007x2853
        done
        for screen in $store_screens; do
            number=$((number + 1))
            copy "screenshots/duo-outer/$language/$screen.png" "$to/duo-$(printf %02d $number)-outer-$screen.jpg" 1398x2034 2034x1398
        done
        say "Copied the screenshots to $to"
    done
}

main() {
    local command=$1 name="^iPhone [0-9]+ Pro Max$"
    shift
    if [ "$shots" != phone ]; then name="^iPhone Duo$"; fi
    if [ "$command" != check ] && [ "$command" != store ]; then
        # The newest Pro Max with the newest iOS: Apple requires pictures from a large iPhone (docs/testflight.md).
        device=$(xcrun simctl list devices available -j |
            jq -r --arg name "$name" '[.devices | to_entries | sort_by(.key)[].value | sort_by(.name)[] |
                select(.name | test($name))] | last.udid // empty')
        if [ -z "$device" ]; then
            echo "::error::There is no simulator with a name like $name. Add one in Xcode, under Window > Devices and Simulators" >&2
            return 1
        fi
    fi
    case $command in
    start) start "$@" ;;
    take) take "$@" ;;
    check) check "$@" ;;
    pose) pose ;;
    stop) stop ;;
    device) echo "$device" ;;
    store) store ;;
    *)
        echo "Unknown command: $command" >&2
        return 2
        ;;
    esac
}

mkdir -p screenshots/log
main "$@" 2>&1 | tee -a screenshots/log/screenshots.log
