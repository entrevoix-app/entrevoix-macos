#!/bin/bash

set -euo pipefail

repository_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repository_root"

if [[ -d Sources/EntrevoixCore || -d Sources/EntrevoixKit ]]; then
    echo "EntrevoixKit belongs to the entrevoix-core package, not this repository." >&2
    exit 1
fi

if [[ -e Vendor ]] || grep -nH 'Vendor/' Package.swift; then
    echo "Vendored packages are retired; depend on entrevoix-core by URL." >&2
    exit 1
fi

retired_modules='^[[:space:]]*(@[A-Za-z]+[[:space:]]+)*import[[:space:]]+Entrevoix(Core|OpenAIAdapters|AppleAdapters)([^[:alnum:]_]|$)'
if grep -rnE "$retired_modules" Sources Tests; then
    echo "Import EntrevoixKit or EntrevoixAppleKit instead of the retired vendored modules." >&2
    exit 1
fi

adapter_owned_ports='protocol (PermissionProviding|HotkeyHandling|LaunchAtLoginControlling|FeedbackPlaying)'
if find Sources/Entrevoix/Adapters -type f -name '*.swift' -print0 \
    | xargs -0 grep -nH -E "$adapter_owned_ports"; then
    echo "System-facing ports must live in the EntrevoixKit package." >&2
    exit 1
fi

adapter_types="$(
    find Sources/Entrevoix/Adapters -type f -name '*.swift' -print0 \
        | xargs -0 grep -hEo \
            '^(@MainActor )?(public |private )?(final )?(class|struct|actor) [A-Z][A-Za-z0-9_]*' \
        | awk '{ print $NF }' \
        | sort -u \
        | paste -sd '|' -
)"
composition_owned_types="${adapter_types}|AppLogStore|ListeningIndicatorController|QueuedProviderAlertPresenter"
adapter_construction="(^|[^[:alnum:]_])(${composition_owned_types})[[:space:]]*\\("
violations="$(
    find Sources/Entrevoix/App Sources/Entrevoix/Presentation \
        -type f -name '*.swift' \
        ! -path 'Sources/Entrevoix/App/CompositionRoot.swift' \
        -print0 \
        | xargs -0 grep -nH -E "$adapter_construction" \
        || true
)"
if [[ -n "$violations" ]]; then
    echo "Concrete adapters may only be constructed in App/CompositionRoot.swift:" >&2
    printf '%s\n' "$violations" >&2
    exit 1
fi

echo "Architecture boundaries verified."
