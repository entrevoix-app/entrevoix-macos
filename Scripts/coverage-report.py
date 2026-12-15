#!/usr/bin/env python3
"""Union LLVM executable and covered source lines across current test exports."""

import argparse
import json
from itertools import groupby
from pathlib import Path
import re
import sys

# shortcut: EntrevoixKit is gated here until entrevoix-core CI enforces its 85% Swift floor; drop after the pin bump.
KIT = '/.build/checkouts/entrevoix-core/apple/Sources/EntrevoixKit/'
APPLICATION_PATTERN = r'(/Sources/Entrevoix/(Presentation/Stores/[^/]+|Adapters/(Accessibility/FocusedTextElementResolver|Codex/CodexCleanupService|Delivery/TextDelivery|Providers/ProviderRouters|LegacyNetwork/(OpenAITextCleanupService|OpenAITranscriptionService|RemoteModelCatalogClient|SafeNetworkSession)))|/apple/Sources/EntrevoixAppleKit/(KeychainStore|UserDefaultsPreferencesStore))\.swift$'


def source_lines(segments):
    executable, covered = set(), set()
    if not segments:
        return executable, covered
    by_line = {line: list(group) for line, group in groupby(segments, key=lambda segment: segment[0])}
    wrapped = None
    # Match LLVM LineCoverageStats: wrapped count plus non-gap region entries.
    for number in range(segments[0][0], segments[-1][0] + 1):
        current = by_line.get(number, [])
        entries = [segment for segment in current if segment[3] and segment[4] and not segment[5]]
        skipped = current and not current[0][3] and current[0][4]
        mapped = (not skipped and wrapped is not None and wrapped[3]) or bool(entries)
        if mapped:
            executable.add(number)
            count = max([wrapped[2] if wrapped else 0] +
                        [segment[2] for segment in entries if not segment[5]])
            if count > 0:
                covered.add(number)
        if current:
            wrapped = current[-1]
    return executable, covered


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--report', action='append', required=True, type=Path)
    parser.add_argument('--repository-root', required=True, type=Path)
    args = parser.parse_args()
    files = {}
    try:
        for report in args.report:
            with report.open() as stream:
                data = json.load(stream)
            for entry in data['data']:
                for source in entry['files']:
                    filename = str((args.repository_root / source['filename']).resolve())
                    if KIT not in filename and not re.search(APPLICATION_PATTERN, filename):
                        continue
                    executable, covered = source_lines(source['segments'])
                    union = files.setdefault(filename, (set(), set()))
                    union[0].update(executable)
                    union[1].update(covered)
    except (OSError, ValueError, KeyError, TypeError) as error:
        print(f'Invalid coverage report: {error}', file=sys.stderr)
        return 1

    failure = 0
    for label, kit, threshold in (('EntrevoixKit', True, 85),
                                  ('Testable application logic', False, 80)):
        selected = {name: lines for name, lines in files.items() if (KIT in name) == kit}
        total = sum(len(lines[0]) for lines in selected.values())
        covered = sum(len(lines[1]) for lines in selected.values())
        if total == 0:
            print(f'{label}: no source files found in coverage report', file=sys.stderr)
            failure = 1
            continue
        print(f'{label}: {covered}/{total} lines ({covered * 100 / total:.2f}%, required: {threshold}%)')
        for name, (executable, executed) in sorted(selected.items()):
            percent = len(executed) * 100 / len(executable) if executable else 0
            print(f'  {name}: {len(executed)}/{len(executable)} lines ({percent:.2f}%)')
        if covered * 100 < total * threshold:
            print(f'{label} coverage is below {threshold}%', file=sys.stderr)
            failure = 1
    return failure


if __name__ == '__main__':
    sys.exit(main())
