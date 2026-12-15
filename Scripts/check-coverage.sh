#!/bin/bash

set -euo pipefail

repository_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repository_root"

for probe in \
    'xcodebuild -version' \
    'xcrun --sdk macosx --show-sdk-version' \
    'swift --version' \
    'xcrun --find xcstringstool' \
    'xcrun llvm-profdata --version' \
    'xcrun llvm-cov --version' \
    'python3 --version' \
    'jq --version'; do
    if ! $probe >/dev/null 2>&1; then
        echo "Missing prerequisite: $probe" >&2
        exit 1
    fi
done

# shortcut: core's EntrevoixKit tests run here until entrevoix-core CI gates them at 85%; drop after the pin bump.
# The core checkout builds in a root .build scratch path so the SwiftPM-managed checkout stays clean.
packages=("$repository_root" "$repository_root/.build/checkouts/entrevoix-core")
scratches=("$repository_root/.build" "$repository_root/.build/core-coverage")
bins=()
coverage_directories=()
for index in "${!packages[@]}"; do
    bin="$(swift build --package-path "${packages[$index]}" --scratch-path "${scratches[$index]}" --show-bin-path)"
    coverage="$(python3 - "${scratches[$index]}" "$bin" <<'PY'
import pathlib, sys
build = pathlib.Path(sys.argv[1]).resolve()
coverage = (pathlib.Path(sys.argv[2]) / 'codecov').resolve()
if build not in coverage.parents:
    sys.exit(f'Coverage directory outside package .build: {coverage}')
print(coverage)
PY
    )"
    bins+=("$bin")
    coverage_directories+=("$coverage")
done

for coverage in "${coverage_directories[@]}"; do
    rm -rf -- "$coverage"
done
swift test --enable-code-coverage -Xswiftc -warnings-as-errors
swift test --package-path "${packages[1]}" --scratch-path "${scratches[1]}" --enable-code-coverage -Xswiftc -warnings-as-errors

audit="$repository_root/.build/audit-coverage"
mkdir -p "$audit"
reports=()
for index in "${!packages[@]}"; do
    executables=()
    profiles=()
    while IFS= read -r -d '' executable; do
        executables+=("$executable")
    done < <(find "${bins[$index]}" -type f \( -path '*.xctest/Contents/MacOS/*' -o -name '*PackageTests' \) -perm -111 -print0)
    while IFS= read -r -d '' profile; do
        profiles+=("$profile")
    done < <(find "${coverage_directories[$index]}" -type f -name '*.profraw' -print0)
    if (( ${#executables[@]} == 0 || ${#profiles[@]} == 0 )); then
        echo "Missing current test executables or profiles: ${packages[$index]}" >&2
        exit 1
    fi
    merged="$audit/$index.profdata"
    report="$audit/$index.json"
    xcrun llvm-profdata merge -sparse "${profiles[@]}" -o "$merged"
    export_arguments=("${executables[0]}" -instr-profile "$merged")
    for executable in "${executables[@]:1}"; do
        export_arguments+=(-object "$executable")
    done
    xcrun llvm-cov export "${export_arguments[@]}" > "$report"
    if [[ ! -s "$report" ]]; then
        echo "Coverage report not found: $report" >&2
        exit 1
    fi
    reports+=(--report "$report")
done
python3 Scripts/coverage-report.py "${reports[@]}" --repository-root "$repository_root"
