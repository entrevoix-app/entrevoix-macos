#!/usr/bin/env python3
"""Coverage CLI and shell regression fixtures; no Swift or LLVM installation needed."""

import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True
REPOSITORY = Path(__file__).resolve().parents[1]
CORE = ".build/checkouts/entrevoix-core/apple/Sources/EntrevoixKit/Domain/Fixture.swift"
APPLE = ".build/checkouts/entrevoix-core/apple/Sources/EntrevoixAppleKit/KeychainStore.swift"
APP = "Sources/Entrevoix/Presentation/Stores/FixtureStore.swift"
CORE_LABEL = "EntrevoixKit"
APP_LABEL = "Testable application logic"
PREREQUISITES = (
    "xcodebuild -version", "xcrun --sdk macosx --show-sdk-version",
    "swift --version", "xcrun --find xcstringstool",
    "xcrun llvm-profdata --version", "xcrun llvm-cov --version",
    "python3 --version", "jq --version",
)


def source_file(filename, executable, covered, summary=None):
    # LLVM segment tuples: line, column, count, hasCount, isRegionEntry, isGapRegion.
    segments = []
    for line in sorted(executable):
        segments.extend([[line, 1, int(line in covered), True, True, False],
                         [line, 2, 0, False, False, False]])
    return {"filename": str(filename), "segments": segments,
            "summary": {"lines": summary or {
                "count": len(executable), "covered": len(covered),
                "percent": 100 * len(covered) / max(1, len(executable))}}}


def report(*files):
    return {"type": "llvm.coverage.json.export", "version": "2.0.1",
            "data": [{"files": list(files), "functions": [], "totals": {}}]}


def run(command, cwd, env=None):
    environment = dict(os.environ, PYTHONDONTWRITEBYTECODE="1")
    if env:
        environment.update(env)
    return subprocess.run(command, cwd=cwd, env=environment, text=True,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)


class CollectorTests(unittest.TestCase):
    def setUp(self):
        (REPOSITORY / ".build").mkdir(exist_ok=True)
        self.temporary = tempfile.TemporaryDirectory(prefix="coverage-fixture-", dir=REPOSITORY / ".build")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)

    def collect(self, *reports):
        collector = REPOSITORY / "Scripts/coverage-report.py"
        self.assertTrue(collector.is_file(),
                        "Missing coverage collector CLI: cannot union executable source lines")
        command = [sys.executable, str(collector), "--repository-root", str(self.root)]
        for index, content in enumerate(reports):
            path = self.root / f"report-{index}.json"
            path.write_text(json.dumps(content))
            command.extend(["--report", str(path)])
        return run(command, self.root)

    def totals(self, result, label, covered, total):
        self.assertRegex(result.stdout, re.escape(label) +
                         rf": {covered}/{total} lines \(", result.stderr)

    def test_application_only_export_rejects_empty_core(self):
        result = self.collect(report(source_file(self.root / APP, range(1, 11), range(1, 11))))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(CORE_LABEL + ": no source files found in coverage report",
                      result.stdout + result.stderr)

    def test_core_only_export_rejects_empty_application(self):
        result = self.collect(report(source_file(self.root / CORE, range(1, 11), range(1, 11))))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(APP_LABEL + ": no source files found in coverage report",
                      result.stdout + result.stderr)

    def test_reports_and_path_aliases_union(self):
        lines = range(1, 11)
        for absolute in (False, True):
            with self.subTest(absolute=absolute):
                result = self.collect(
                    report(source_file(self.root / APP if absolute else APP, lines, lines)),
                    report(source_file(self.root / APPLE if absolute else APPLE, lines, lines)),
                    report(source_file(self.root / APP, lines, lines),
                           source_file(self.root / APPLE, lines, lines),
                           source_file(self.root / CORE, lines, lines)))
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.totals(result, CORE_LABEL, 10, 10)
                self.totals(result, APP_LABEL, 20, 20)

    def test_entrevoix_kit_checkout_is_excluded_from_application_bucket(self):
        result = self.collect(report(source_file(self.root / CORE, range(1, 101), range(1, 86)),
                                     source_file(self.root / APP, range(1, 11), range(1, 11))))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.totals(result, CORE_LABEL, 85, 100)
        self.totals(result, APP_LABEL, 10, 10)

    def test_duplicate_lines_union_ignores_summary_and_reads_all_data_entries(self):
        conflicting = {"count": 999, "covered": 999, "percent": 100}
        first = report(source_file(self.root / CORE, range(1, 11), range(1, 11)),
                       source_file(APP, {1, 2, 3}, {1}, conflicting))
        second = report()
        second["data"].append(report(source_file(self.root / APP, {2, 3, 4}, {3}, conflicting))["data"][0])
        result = self.collect(first, second)
        self.assertNotEqual(result.returncode, 0, "2/4 must fail the unchanged application threshold")
        self.totals(result, APP_LABEL, 2, 4)
        self.assertRegex(result.stdout, re.escape(str(self.root / APP)) + r": 2/4 lines")
        self.assertNotIn("999/999", result.stdout)

    def test_gap_only_line_excluded_from_executable_denominator(self):
        application = source_file(APP, {2}, {2})
        application["segments"] = [[1, 1, 7, True, True, True],
                                   [1, 2, 0, False, False, False],
                                   [2, 1, 1, True, True, False],
                                   [2, 2, 0, False, False, False]]
        result = self.collect(report(source_file(CORE, {1}, {1}), application))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.totals(result, APP_LABEL, 1, 1)

    def test_exact_integer_threshold_boundaries(self):
        for core, app, expected in ((85, 80, 0), (84, 80, 1), (85, 79, 1)):
            with self.subTest(core=core, application=app):
                result = self.collect(report(
                    source_file(self.root / CORE, range(1, 101), range(1, core + 1)),
                    source_file(self.root / APP, range(1, 101), range(1, app + 1))))
                self.assertEqual(result.returncode == 0, expected == 0, result.stdout + result.stderr)
                self.totals(result, CORE_LABEL, core, 100)
                self.totals(result, APP_LABEL, app, 100)
                self.assertIn("required: 85%", result.stdout)
                self.assertIn("required: 80%", result.stdout)


# Fake tools execute from the fixture PATH. Their log exposes data actually consumed,
# not implementation-specific call counts or a prescribed export/merge batching strategy.
FAKE_TOOLS = r'''
import json, os, pathlib, sys
p = pathlib.Path
root = p(os.environ["COVERAGE_FIXTURE_ROOT"])
args = sys.argv[1:]
tool = p(sys.argv[0]).name
core = "--package-path" in args and "entrevoix-core" in args[args.index("--package-path") + 1]
package = root / ".build/checkouts/entrevoix-core" if core else root
active = root / (".build/core-coverage" if core else ".build") / "out/Products/Debug"
outside = root / "outside-coverage"
mode = os.environ.get("COVERAGE_FIXTURE_MODE", "valid")
if mode == "outside" and not core:
    active = outside
entry = {"tool": tool, "args": args}
if tool == "swift" and "test" in args and "--show-codecov-path" not in args:
    entry["package"] = str(package)
    entry["old_coverage_survived"] = (active / "codecov/old.profraw").exists()
with (root / "calls.jsonl").open("a") as log:
    log.write(json.dumps(entry) + "\n")
command = " ".join([tool] + args)
probes = {
    "xcodebuild -version", "xcrun --sdk macosx --show-sdk-version",
    "swift --version", "xcrun --find xcstringstool",
    "xcrun llvm-profdata --version", "xcrun llvm-cov --version",
    "python3 --version", "jq --version",
}
if command in probes:
    if command == os.environ.get("COVERAGE_FAILED_PROBE"):
        sys.exit(42)
    print("fixture prerequisite available")
    sys.exit(0)
if tool == "python3":
    os.execv(sys.executable, [sys.executable] + args)
if tool == "swift":
    if "--show-bin-path" in args:
        print(active)
    elif "--show-codecov-path" in args:
        print(root / ".build/arm64-stale/debug/codecov/Entrevoix.json")
    elif "test" in args:
        active.mkdir(parents=True, exist_ok=True)
        coverage = active / "codecov"
        coverage.mkdir(exist_ok=True)
        prefix = "Core" if core else "Root"
        if mode != "executable" or core:
            for name in (prefix + "PackageTests.xctest/Contents/MacOS/" + prefix + "PackageTests",
                         prefix + "PackageTests"):
                executable = active / name
                executable.parent.mkdir(parents=True, exist_ok=True)
                executable.write_text("current test executable")
                executable.chmod(0o755)
        if mode != "profile" or core:
            for name in (prefix + "-xctest.profraw", prefix + "-testing.profraw"):
                (coverage / name).write_text("current profile")
    else:
        sys.exit("Unexpected fake swift command: " + repr(args))
elif tool == "xcrun":
    if args[0] == "llvm-profdata" and "merge" in args:
        output_flag = "-o" if "-o" in args else "-output"
        output = p(args[args.index(output_flag) + 1])
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_text("merged current profiles")
    elif args[0] == "llvm-cov" and "export" in args:
        if mode == "report":
            sys.exit(0)
        files = []
        core_objects = any("CorePackageTests" in a for a in args)
        root_objects = any("RootPackageTests" in a for a in args)
        for selected, filename in ((core_objects and mode != "core", os.environ["COVERAGE_CORE"]),
                                   (root_objects and mode != "application", os.environ["COVERAGE_APP"])):
            if selected:
                segments = []
                for line in range(1, 11):
                    segments.extend([[line, 1, 1, True, True, False], [line, 2, 0, False, False, False]])
                files.append({"filename": str(root / filename), "segments": segments,
                              "summary": {"lines": {"count": 10, "covered": 10, "percent": 100}}})
        print(json.dumps({"type": "llvm.coverage.json.export", "version": "2.0.1",
                          "data": [{"files": files, "functions": [], "totals": {}}]}))
    else:
        sys.exit("Unexpected fake xcrun command: " + repr(args))
else:
    sys.exit("Unexpected fake tool: " + tool)
'''


class ShellTests(unittest.TestCase):
    def setUp(self):
        (REPOSITORY / ".build").mkdir(exist_ok=True)
        self.temporary = tempfile.TemporaryDirectory(prefix="coverage-shell-fixture-", dir=REPOSITORY / ".build")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        scripts = self.root / "Scripts"
        scripts.mkdir()
        shutil.copy2(REPOSITORY / "Scripts/check-coverage.sh", scripts)
        collector = REPOSITORY / "Scripts/coverage-report.py"
        if collector.is_file():
            shutil.copy2(collector, scripts)
        tools = self.root / "fake-bin"
        tools.mkdir()
        for name in ("swift", "xcrun", "xcodebuild", "python3", "jq"):
            path = tools / name
            path.write_text("#!" + sys.executable + "\n" + FAKE_TOOLS)
            path.chmod(0o755)
        self.env = {"PATH": str(tools) + os.pathsep + os.environ["PATH"],
                    "COVERAGE_FIXTURE_ROOT": str(self.root),
                    "COVERAGE_CORE": CORE, "COVERAGE_APP": APP}
        self.active = [self.root / ".build/out/Products/Debug",
                       self.root / ".build/core-coverage/out/Products/Debug"]
        for active in self.active:
            coverage = active / "codecov"
            coverage.mkdir(parents=True)
            (coverage / "old.profraw").write_text("stale active profile")
        self.stale = self.root / ".build/arm64-stale/debug/codecov"
        self.stale.mkdir(parents=True)
        stale = report(source_file(self.root / CORE, range(1, 1000), range(1, 1000)),
                       source_file(self.root / APP, range(1, 1000), range(1, 1000)))
        (self.stale / "Entrevoix.json").write_text(json.dumps(stale))
        (self.stale / "stale.profraw").write_text("alternative stale profile")

    def shell(self, mode="valid"):
        return run(["bash", "Scripts/check-coverage.sh"], self.root,
                   dict(self.env, COVERAGE_FIXTURE_MODE=mode))

    def calls(self):
        return [json.loads(line) for line in (self.root / "calls.jsonl").read_text().splitlines()]

    def assert_current_success(self, result):
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        for label in (CORE_LABEL, APP_LABEL):
            self.assertRegex(result.stdout, re.escape(label) + r": 10/10 lines \(100(?:\.00)?%")

    def test_shell_exports_current_root_inventory_not_alternative_reports(self):
        self.assert_current_success(self.shell())
        calls = self.calls()
        suites = [call for call in calls if call["tool"] == "swift" and "package" in call]
        self.assertEqual({call["package"] for call in suites},
                         {str(self.root), str(self.root / ".build/checkouts/entrevoix-core")})
        for suite in suites:
            self.assertIn("--enable-code-coverage", suite["args"])
            self.assertIn("-Xswiftc", suite["args"])
            self.assertIn("-warnings-as-errors", suite["args"])
            self.assertFalse(suite["old_coverage_survived"], "Active coverage must be cleaned before tests")
        merges = [call["args"] for call in calls if call["tool"] == "xcrun" and "merge" in call["args"]]
        exports = [call["args"] for call in calls if call["tool"] == "xcrun" and "export" in call["args"]]
        merged_inputs = {str(Path(arg).resolve()) for args in merges for arg in args if arg.endswith(".profraw")}
        expected_profiles = {str(path) for active in self.active for path in (active / "codecov").glob("*.profraw")}
        self.assertEqual(merged_inputs, expected_profiles)
        self.assertTrue(expected_profiles, "Current profile inventory must be nonempty")
        exported_objects = {arg.split("=", 1)[-1] for args in exports for arg in args if "PackageTests" in arg}
        expected_objects = {str(path) for active in self.active for path in active.rglob("*PackageTests") if path.is_file()}
        self.assertEqual(exported_objects, expected_objects)
        self.assertTrue(expected_objects, "Current executable inventory must be nonempty")
        self.assertNotIn("arm64-stale", json.dumps(calls))
        self.assertNotIn("old.profraw", json.dumps(merges))
        audit = self.root / ".build/audit-coverage"
        self.assertTrue(any(audit.rglob("*.json")), "Exports must live under root .build/audit-coverage")
        self.assertTrue(any(audit.rglob("*.profdata")), "Merged profiles must live under root .build/audit-coverage")
        self.assertEqual((self.stale / "stale.profraw").read_text(), "alternative stale profile")

    def test_shell_rejects_missing_report(self):
        result = self.shell("report")
        self.assertNotEqual(result.returncode, 0, "Empty current LLVM export must not fall back to stale JSON")

    def test_shell_rejects_missing_executable(self):
        result = self.shell("executable")
        self.assertNotEqual(result.returncode, 0, "Missing root test executables must fail despite valid stale JSON")

    def test_shell_rejects_missing_profile(self):
        result = self.shell("profile")
        self.assertNotEqual(result.returncode, 0, "Missing current root profiles must fail despite stale profiles")

    def test_shell_rejects_empty_core(self):
        result = self.shell("core")
        self.assertNotEqual(result.returncode, 0, "Application-only current export must not borrow stale EntrevoixKit coverage")
        self.assertIn(CORE_LABEL + ": no source files found in coverage report", result.stdout + result.stderr)

    def test_shell_rejects_empty_application(self):
        result = self.shell("application")
        self.assertNotEqual(result.returncode, 0, "Dependency-only current export must not borrow stale application coverage")
        self.assertIn(APP_LABEL + ": no source files found in coverage report", result.stdout + result.stderr)

    def test_shell_rejects_outside_build_path_without_deletion(self):
        outside = self.root / "outside-coverage/codecov"
        outside.mkdir(parents=True)
        sentinel = outside / "old.profraw"
        sentinel.write_text("do not delete")
        result = self.shell("outside")
        self.assertNotEqual(result.returncode, 0, "Active coverage outside package .build must be rejected")
        self.assertEqual(sentinel.read_text(), "do not delete")
        self.assertFalse(any("package" in call for call in self.calls()),
                         "Unsafe active path must be rejected before running suites")

    def test_two_fixture_runs_and_collector_import_leave_no_residue(self):
        initialized = run(["git", "init", "-q"], self.root)
        self.assertEqual(initialized.returncode, 0, initialized.stderr)
        (self.root / ".gitignore").write_text(".build/\n")
        baseline = run(["git", "ls-files", "--others", "--exclude-standard"], self.root)
        self.assertEqual(baseline.returncode, 0, baseline.stderr)
        for _ in range(2):
            self.assert_current_success(self.shell())
            collector = self.root / "Scripts/coverage-report.py"
            self.assertTrue(collector.is_file(), "Collector must exist before bytecode-disabled fixture import")
            imported = run([sys.executable, "-B", "-c",
                            "import runpy,sys; sys.dont_write_bytecode=True; "
                            "runpy.run_path(sys.argv[1], run_name='coverage_fixture_import')",
                            str(collector)], self.root)
            self.assertEqual(imported.returncode, 0, imported.stdout + imported.stderr)
            # Tool log belongs to this fixture, not generated coverage output.
            (self.root / "calls.jsonl").unlink()
            inventory = run(["git", "ls-files", "--others", "--exclude-standard"], self.root)
            self.assertEqual(inventory.returncode, 0, inventory.stderr)
            self.assertEqual(inventory.stdout, baseline.stdout)
            self.assertEqual(list(self.root.rglob("__pycache__")), [])
            self.assertEqual(list(self.root.rglob("*.pyc")), [])
        location = self.root
        self.temporary.cleanup()
        self.assertFalse(location.exists(), "Fixture temporary directory must be removed")


class EnvironmentTests(unittest.TestCase):
    def fixture(self):
        fixture = ShellTests("test_shell_exports_current_root_inventory_not_alternative_reports")
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        return fixture

    def test_each_missing_prerequisite_stops_before_discovery_and_preserves_profiles(self):
        for failed in PREREQUISITES:
            with self.subTest(probe=failed):
                fixture = self.fixture()
                profiles = {path: path.read_bytes() for path in fixture.root.rglob("*.profraw")}
                fixture.env["COVERAGE_FAILED_PROBE"] = failed
                result = fixture.shell()
                calls = [" ".join([call["tool"]] + call["args"]) for call in fixture.calls()]
                observed = (
                    result.returncode,
                    "Missing prerequisite: " + failed in result.stdout + result.stderr,
                    failed in calls,
                    [command for command in calls if command not in PREREQUISITES],
                    {path: path.read_bytes() for path in fixture.root.rglob("*.profraw")},
                )
                self.assertEqual(observed, (1, True, True, [], profiles),
                                 result.stdout + result.stderr)

    def test_repository_ignore_rules_hide_products_but_keep_program_and_source_fixtures(self):
        fixture = self.fixture()
        shutil.copy2(REPOSITORY / ".gitignore", fixture.root)
        initialized = run(["git", "init", "-q"], fixture.root)
        self.assertEqual(initialized.returncode, 0, initialized.stderr)
        excludes = fixture.root / ".git/info/fixture-excludes"
        excludes.write_text("")
        products = (
            ".build/fixture", ".swiftpm/fixture", "__pycache__/fixture",
            "fixture.pyc", "fixture.profraw", "fixture.profdata", "fixture.app/Contents/fixture",
            "fixture.dmg", "fixture.wav", "fixture.p12", "fixture.mobileprovision",
        )
        cases = [(product, 0) for product in products]
        cases.extend((path, 0) for path in (
            ".opencode/work/fixture/contract.md", ".opencode/session/fixture.json"))
        cases.extend((path, 1) for path in (
            ".opencode/program/PROJECT.md", "Scripts/fixtures/source.swift", "Tests/fixtures/source.json"))
        for path, expected in cases:
            with self.subTest(path=path):
                source = fixture.root / path
                source.parent.mkdir(parents=True, exist_ok=True)
                source.write_text("fixture")
                result = run(["git", "-c", "core.excludesFile=" + str(excludes),
                              "check-ignore", "--no-index", path], fixture.root)
                self.assertEqual(result.returncode, expected, result.stdout + result.stderr)

    def test_ci_orders_prerequisites_and_fixtures_and_preserves_stages_and_manifests(self):
        workflow = (REPOSITORY / ".github/workflows/ci.yml").read_text()
        fixture_command = "python3 Scripts/test-coverage.py"
        coverage_command = "./Scripts/check-coverage.sh"
        fixture_position = workflow.find(fixture_command)
        coverage_position = workflow.find(coverage_command)
        with self.subTest(invariant="fixtures before coverage"):
            self.assertGreaterEqual(fixture_position, 0, "CI must run Python fixtures")
            self.assertGreater(coverage_position, fixture_position)
        build_position = workflow.find("swift build -Xswiftc -warnings-as-errors")
        for probe in PREREQUISITES:
            with self.subTest(prerequisite=probe):
                position = workflow.find(probe)
                self.assertGreaterEqual(position, 0, "CI must diagnose " + probe)
                self.assertLess(position, fixture_position, "Probe must precede fixture tests")
                self.assertLess(position, build_position, "Probe must precede build")
        retained = (
            "runs-on: macos-26", "uses: actions/checkout@v7", "uses: actions/cache@v6",
            "path: ~/Library/Caches/org.swift.swiftpm",
            "${{ steps.toolchain.outputs.fingerprint }}", "hashFiles('Package.swift', 'Package.resolved')",
            "enableCrossOsArchive: false", "swift build -Xswiftc -warnings-as-errors",
            "./Scripts/check-architecture.sh", coverage_command,
            "ENTREVOIX_ALLOW_ADHOC_SIGNING=1 ENTREVOIX_SKIP_OPEN=1 ./Scripts/run-app.sh",
            './Scripts/verify-app-bundle.sh "$(swift build --show-bin-path)/Entrevoix.app"',
            r"! git ls-files | grep -E '\.(wav|aiff|aif|caf|m4a|mp3|p12|mobileprovision)$'",
            "! git grep -nE 'sk-[A-Za-z0-9]{20,}'",
        )
        for command in retained:
            with self.subTest(retained=command):
                self.assertIn(command, workflow)
        inventory = run(["git", "ls-files", "*Package.swift", "*Package.resolved"], REPOSITORY)
        self.assertEqual(inventory.returncode, 0, inventory.stderr)
        self.assertTrue(inventory.stdout.strip(), "Manifest inventory must not be empty")
        for path in inventory.stdout.splitlines():
            with self.subTest(unchanged=path):
                baseline = run(["git", "show", "HEAD:" + path], REPOSITORY)
                self.assertEqual(baseline.returncode, 0, baseline.stderr)
                self.assertEqual((REPOSITORY / path).read_text(), baseline.stdout,
                                 "Manifest and lockfile edits outside task scope")


def gate_snapshot():
    def git(*args):
        return subprocess.check_output(["git", *args], cwd=REPOSITORY)

    status = git("status", "--short", "--untracked-files=all", "-z")
    paths = git("ls-files", "-z", "*Package.swift", "*Package.resolved").split(b"\0")
    manifests = {path: (REPOSITORY / os.fsdecode(path)).read_bytes() for path in paths if path}
    if not manifests:
        raise AssertionError("Manifest inventory must not be empty")
    for path, content in manifests.items():
        if content != git("show", "HEAD:" + os.fsdecode(path)):
            raise AssertionError("Manifest or lockfile changed: " + os.fsdecode(path))
    products = re.compile(
        r"(^|/)(\.build|\.swiftpm|DerivedData|__pycache__)(/|$)|"
        r"\.(py[cod]|profraw|profdata|app|dmg|xcarchive|wav|aiff|aif|caf|m4a|mp3|p12|mobileprovision)(/|$)")
    for path in git("ls-files", "--others", "--exclude-standard", "-z").split(b"\0"):
        if path and products.search(os.fsdecode(path)):
            raise AssertionError("Unignored generated product: " + os.fsdecode(path))
    return status, manifests


def gate_sequence():
    commands = (
        "swift package resolve",
        "swift build -Xswiftc -warnings-as-errors",
        "swift test -Xswiftc -warnings-as-errors --filter FoundationContractsTests",
        "python3 Scripts/test-coverage.py",
        "./Scripts/check-coverage.sh",
        "./Scripts/check-architecture.sh",
        "./Scripts/test-release-channel.sh",
    )
    for pass_number in (1, 2):
        before = gate_snapshot()
        try:
            for number, command in enumerate(commands, 1):
                print(f"Pass {pass_number} G{number}: {command}", flush=True)
                subprocess.run(["/bin/bash", "-c", command], cwd=REPOSITORY,
                               check=True, timeout=1800)
        finally:
            if gate_snapshot() != before:
                raise AssertionError(f"Git status or manifests changed during pass {pass_number}")
    print("GATE_OK", flush=True)


if __name__ == "__main__":
    if sys.argv[1:] == ["--gate-sequence"]:
        try:
            gate_sequence()
        except (AssertionError, OSError, subprocess.SubprocessError) as error:
            sys.exit(str(error))
    else:
        unittest.main(verbosity=2)
