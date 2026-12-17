#!/usr/bin/env bash
# Builds and runs the fuzz targets. Linux only; see README.md.
#
#   ./fuzz.sh list                 the target names
#   ./fuzz.sh replay               run every committed input once (the regression check)
#   ./fuzz.sh run <target> [secs]  fuzz one target (default 60 seconds)
#   ./fuzz.sh run all [secs]       fuzz every target, that long each
#
# Environment:
#   FUZZ_JOBS         targets to fuzz at once with `run all` (default 1)
#   FUZZ_WORK         where found inputs, logs and crashes go (default: ./.work)
#   SWIFT_BUILD_ARGS  extra arguments for `swift build`
set -euo pipefail

cd "$(dirname "$0")"
work="${FUZZ_WORK:-$PWD/.work}"

if [[ "$(uname -s)" != Linux ]]; then
    echo "fuzz.sh: this package builds on Linux only. On a Mac, run it in a container: see README.md." >&2
    exit 2
fi

build() {
    # shellcheck disable=SC2086 # SWIFT_BUILD_ARGS is a list of arguments
    swift build -c release --product fuzz ${SWIFT_BUILD_ARGS:-} >&2
    # shellcheck disable=SC2086
    binary="$(swift build -c release ${SWIFT_BUILD_ARGS:-} --show-bin-path)/fuzz"
}

# The dictionary for a target: tokens libFuzzer splices into inputs, so a
# mutation can reach `File1=`, `xn--` or `"stationuuid":` without guessing it
# byte by byte. Targets that read their input as numbers have none.
dictionary_for() {
    case "$1" in
    playlist*) echo Dictionaries/playlist.dict ;;
    custom-station | station-link | station-emit | log-label | url-rules) echo Dictionaries/url.dict ;;
    icy-*) echo Dictionaries/icy.dict ;;
    radio-browser | favorites-backup | discovery-snapshot | widget-snapshot | album-art | diagnostics)
        echo Dictionaries/json.dict
        ;;
    esac
}

# Fuzzes one target for `seconds`, starting from the committed inputs plus
# whatever earlier runs found. Non-zero when it crashes or a property fails.
fuzz_one() {
    local target="$1" seconds="$2"
    local found="$work/corpus/$target" crashes="$work/crashes/$target" log="$work/logs/$target.log"
    mkdir -p "$found" "$crashes" "$work/logs"

    # Earlier runs leave every input that once added coverage. Keep the
    # smallest set that still covers the same, so the directory (and the CI
    # cache that carries it) does not grow without bound.
    if [[ -n "$(ls -A "$found")" ]]; then
        local kept="$found.kept"
        rm -rf "$kept" && mkdir -p "$kept"
        if FUZZ_TARGET="$target" "$binary" -merge=1 "$kept" "$found" >"$log" 2>&1; then
            rm -rf "$found" && mv "$kept" "$found"
        else
            rm -rf "$kept"
        fi
    fi

    local status=0 dictionary=()
    if [[ -n "$(dictionary_for "$target")" ]]; then
        dictionary=(-dict="$(dictionary_for "$target")")
    fi
    FUZZ_TARGET="$target" "$binary" "$found" "Corpus/$target" "${dictionary[@]}" \
        -max_total_time="$seconds" -timeout=10 -rss_limit_mb=2048 -max_len=4096 \
        -artifact_prefix="$crashes/" -print_final_stats=1 >"$log" 2>&1 || status=$?

    if ((status == 0)); then
        echo "ok   $target: $(sed -n 's/^stat::number_of_executed_units: //p' "$log") runs"
    else
        # The progress lines are noise here; what failed comes after them.
        grep -Ev '^#[0-9]+[[:space:]]' "$log" | tail -60 >&2
        echo "FAIL $target (input saved in $crashes)" >&2
    fi
    return "$status"
}

case "${1:-}" in
list)
    build
    "$binary" --list
    ;;
replay)
    build
    failed=0
    for target in $("$binary" --list); do
        if [[ ! -d "Corpus/$target" ]]; then
            echo "FAIL $target: no committed inputs in Corpus/$target" >&2
            failed=1
        # -runs=0 reads every file once and stops.
        elif output="$(FUZZ_TARGET="$target" "$binary" "Corpus/$target" -runs=0 -timeout=10 2>&1)"; then
            echo "ok   $target ($(find "Corpus/$target" -type f | wc -l) inputs)"
        else
            echo "$output" | grep -Ev '^#[0-9]+[[:space:]]' | tail -40 >&2
            echo "FAIL $target" >&2
            failed=1
        fi
    done
    exit "$failed"
    ;;
run)
    target="${2:?usage: fuzz.sh run <target|all> [seconds]}"
    seconds="${3:-60}"
    build
    if [[ "$target" != all ]]; then
        fuzz_one "$target" "$seconds"
        exit
    fi
    failed=0
    running=0
    for each in $("$binary" --list); do
        fuzz_one "$each" "$seconds" &
        if ((++running >= ${FUZZ_JOBS:-1})); then
            wait -n || failed=1
            ((running--))
        fi
    done
    while ((running-- > 0)); do
        wait -n || failed=1
    done
    exit "$failed"
    ;;
*)
    sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//' >&2
    exit 2
    ;;
esac
