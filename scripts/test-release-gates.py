"""Offline candidate evidence tests. No GitHub, release or installed-profile access."""
from datetime import date
import importlib.util
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
spec = importlib.util.spec_from_file_location("release_gates", ROOT / "scripts/check-release-gates.py")
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)
TAG = "v9.9.9-alpha.1"
REV = "a" * 40
HASH = "b" * 64
TODAY = date(2001, 1, 4)
RECORD = {
    "schema_version": 1,
    "tag": TAG,
    "source_revision": REV,
    "zip_sha256": HASH,
    "build_provenance": "REVIEWED_CANDIDATE_BUILD",
    "tes3mp_source": "VERIFIED_SOURCE_AND_BUILD",
    "asset_distribution": "MAINTAINER_APPROVED",
    "windows_testing": "CLEAN_MACHINE_TESTED",
    "windows_environment": "CLEAN_WINDOWS",
    "owner_release_approval": "APPROVED",
    "build_date": "2001-01-01",
    "windows_test_date": "2001-01-02",
    "owner_approval_date": "2001-01-03",
}


def block(record):
    return "```json\n" + json.dumps(record) + "\n```\n"


class EvidenceTests(unittest.TestCase):
    def validate(self, text, tag=TAG, digest=HASH, revision=REV):
        gate.validate_review(text, tag, digest, revision, today=TODAY)

    def test_matching_identity(self):
        self.validate(block(RECORD))
        self.validate(block(RECORD), digest=HASH.upper(), revision=None)
        self.validate(block(dict(RECORD, asset_distribution="ASSET_RIGHTS_REVIEWED")))

    def test_pending_and_legacy_fail(self):
        for text in (
            block(None), "", "- TES3MP source: VERIFIED_SOURCE_AND_BUILD\n"
            "- Asset distribution: MAINTAINER_APPROVED\n- Windows testing: CLEAN_MACHINE_TESTED\n"
        ):
            with self.subTest(text=text), self.assertRaises(ValueError):
                self.validate(text)

    def test_wrong_expected_identity(self):
        for args in ({"tag": "v9.9.8-alpha"}, {"digest": "c" * 64},
                     {"revision": "c" * 40}, {"tag": "invalid"},
                     {"digest": "invalid"}, {"revision": "a" * 39}):
            with self.subTest(args=args), self.assertRaises(ValueError):
                self.validate(block(RECORD), **args)

    def test_missing_every_field(self):
        for field in RECORD:
            record = dict(RECORD)
            del record[field]
            with self.subTest(field=field), self.assertRaises(ValueError):
                self.validate(block(record))

    def test_wrong_status_and_field_values(self):
        variants = {
            "schema_version": (True, "1", 2),
            "tag": ("v9.9.8-alpha", ""),
            "source_revision": ("c" * 40, "a" * 39, "A" * 40),
            "zip_sha256": ("c" * 64, "B" * 64, ""),
            "build_provenance": ("PENDING",),
            "tes3mp_source": ("PENDING",),
            "asset_distribution": ("PENDING",),
            "windows_testing": ("PENDING",),
            "windows_environment": ("DEVELOPMENT_PC",),
            "owner_release_approval": ("PENDING", "MAINTAINER_APPROVED", True),
            "build_date": ("2001-02-30", "2001-1-01", "2001-01-03"),
            "windows_test_date": ("2000-12-31", "2001-01-04"),
            "owner_approval_date": ("2001-01-01", "2001-01-05"),
        }
        for field, values in variants.items():
            for value in values:
                with self.subTest(field=field, value=value), self.assertRaises(ValueError):
                    self.validate(block(dict(RECORD, **{field: value})))

    def test_duplicate_malformed_extra(self):
        duplicate = block(RECORD).replace('{"schema_version": 1,', '{"schema_version": 1, "schema_version": 1,')
        for text in (duplicate, block(RECORD) + block(RECORD),
                     block(dict(RECORD, extra="unexpected")), "```json\n{\n```\n",
                     block(RECORD).replace("\n```\n", "\n"), block([])):
            with self.subTest(text=text), self.assertRaises(ValueError):
                self.validate(text)

    def test_actual_happy_hour_and_regressions(self):
        source = gate.read_game_chat_sources(ROOT)
        gate.validate_happy_hour(source)
        with self.assertRaises(ValueError):
            gate.validate_happy_hour(source + "PreviewExpiredHappyHourForTesting")
        for fragment in (
            "DiscordTimestamp(activationId).AddHours(1)",
            "(!restartNotice.BannerActive && happyHourEndsAt <= DateTimeOffset.UtcNow) || !IsWindow(owner)",
            "if (restartNotice.BannerActive) SyncAnnouncementFace(false);",
            "SyncAnnouncementFace(!restartNotice.BannerActive && happyHourEndsAt > DateTimeOffset.UtcNow);",
        ):
            with self.subTest(fragment=fragment), self.assertRaises(ValueError):
                gate.validate_happy_hour(source.replace(fragment, ""))

    def test_cli_pending_matching_and_mismatches(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for subdir in ("scripts", "docs", "game-chat"):
                (root / subdir).mkdir()
            for name in ("check-release-gates.py", "game_chat_source.py"):
                shutil.copyfile(ROOT / "scripts" / name, root / "scripts" / name)
            (root / "game-chat" / "fixture.cs").write_text(gate.read_game_chat_sources(ROOT), encoding="utf-8")
            review = root / "docs" / "RELEASE-REVIEW.md"
            command = [sys.executable, str(root / "scripts/check-release-gates.py"),
                       "--tag", TAG, "--candidate-sha256", HASH]
            def run(args):
                return subprocess.run(args, capture_output=True, text=True, timeout=30)
            review.write_text(block(None), encoding="utf-8")
            self.assertNotEqual(run(command).returncode, 0)
            review.write_text(block(RECORD), encoding="utf-8")
            self.assertEqual(run(command).returncode, 0)
            self.assertEqual(run(command + ["--source-revision", REV]).returncode, 0)
            self.assertNotEqual(run(command + ["--source-revision", "c" * 40]).returncode, 0)
            self.assertNotEqual(run(command[:-1] + ["c" * 64]).returncode, 0)
            self.assertNotEqual(run(command[:2]).returncode, 0)
            review.unlink()
            self.assertNotEqual(run(command).returncode, 0)

    def test_publisher_checks_actual_bytes_before_mutation(self):
        # Static wiring guard, not a native PowerShell or live publication test.
        publisher = (ROOT / "scripts/publish-alpha.ps1").read_text(encoding="utf-8-sig")
        invocation = "python scripts/check-release-gates.py --tag $Tag --candidate-sha256 $hash --source-revision $revision"
        self.assertEqual(publisher.count(invocation), 1)
        gate_pos = publisher.index(invocation)
        self.assertLess(publisher.index("$revision = $release.targetCommitish"), gate_pos)
        self.assertLess(publisher.index("$hash = (Get-FileHash"), gate_pos)
        failure_pos = publisher.index("if ($LASTEXITCODE -ne 0)", gate_pos)
        for later in ("python scripts/check-windows-package.py", "git worktree add",
                      "if ($release.isDraft)", "gh release edit", 'git -C $feedDirectory push'):
            self.assertLess(failure_pos, publisher.index(later, gate_pos))
        workflow = (ROOT / ".github/workflows/publish-alpha.yml").read_text(encoding="utf-8")
        self.assertIn("python scripts/check-release-gates.py --tag $env:TES3NP_RELEASE_TAG --candidate-sha256 $env:TES3NP_CANDIDATE_SHA256", workflow)
        self.assertLess(workflow.index("run: python scripts/test-release-gates.py"),
                        workflow.index("run: python scripts/check-release-gates.py"))


if __name__ == "__main__":
    unittest.main(verbosity=2)
