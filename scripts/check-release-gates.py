"""Release gate for TES3NP.

This is intentionally distinct from the normal developer build. A successful
ZIP integrity check does not demonstrate redistribution rights or test coverage.
Run: python scripts/check-release-gates.py --tag TAG --candidate-sha256 HASH
"""
import argparse
from datetime import date
import json
from pathlib import Path
import re
import sys

from game_chat_source import read_game_chat_sources

ROOT = Path(__file__).resolve().parents[1]


TAG_PATTERN = r"v(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})-alpha(\.[1-9][0-9]{0,8})?"
REQUIRED_STATUSES = {
    "build_provenance": ("REVIEWED_CANDIDATE_BUILD",),
    "tes3mp_source": ("VERIFIED_SOURCE_AND_BUILD",),
    "asset_distribution": ("ASSET_RIGHTS_REVIEWED", "MAINTAINER_APPROVED"),
    "windows_testing": ("CLEAN_MACHINE_TESTED",),
    "windows_environment": ("CLEAN_WINDOWS",),
    "owner_release_approval": ("APPROVED",),
}
DATE_FIELDS = ("build_date", "windows_test_date", "owner_approval_date")
REQUIRED_FIELDS = {
    "schema_version", "tag", "source_revision", "zip_sha256",
    *REQUIRED_STATUSES, *DATE_FIELDS,
}


def unique_json_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("duplicate release review field")
        result[key] = value
    return result


def validate_review(text: str, tag: str, candidate_hash: str,
                    source_revision: str | None = None, *, today: date | None = None) -> None:
    """Validate the single candidate record, not historical Markdown statuses.

    The status fields are attestations, not authentication of an approver.
    The owner must separately authorize publication.
    """
    if not re.fullmatch(TAG_PATTERN, tag):
        raise ValueError("invalid expected release tag")
    if not re.fullmatch(r"[0-9a-fA-F]{64}", candidate_hash):
        raise ValueError("invalid expected candidate ZIP SHA-256")
    if source_revision is not None and not re.fullmatch(r"[0-9a-f]{40}", source_revision):
        raise ValueError("invalid expected candidate source revision")

    lines = text.splitlines()
    starts = [i for i, line in enumerate(lines) if line.strip() == "```json"]
    if len(starts) != 1:
        raise ValueError("expected exactly one JSON release review block")
    start = starts[0]
    ends = [i for i in range(start + 1, len(lines)) if lines[i].strip() == "```"]
    if len(ends) != 1:
        raise ValueError("expected exactly one closing release review fence")
    try:
        record = json.loads("\n".join(lines[start + 1:ends[0]]),
                            object_pairs_hook=unique_json_object)
    except (ValueError, RecursionError):
        raise ValueError("invalid or duplicate release review fields") from None
    if not isinstance(record, dict) or set(record) != REQUIRED_FIELDS:
        raise ValueError("release review is pending or has missing/unknown fields")
    if type(record["schema_version"]) is not int or record["schema_version"] != 1:
        raise ValueError("unsupported release review schema")
    if any(type(record[field]) is not str for field in REQUIRED_FIELDS - {"schema_version"}):
        raise ValueError("release review fields must be strings")
    if record["tag"] != tag:
        raise ValueError("release review tag differs from candidate")
    if not re.fullmatch(r"[0-9a-f]{40}", record["source_revision"]):
        raise ValueError("invalid reviewed source revision")
    if source_revision is not None and record["source_revision"] != source_revision:
        raise ValueError("release review source revision differs from draft")
    if not re.fullmatch(r"[0-9a-f]{64}", record["zip_sha256"]):
        raise ValueError("invalid reviewed ZIP SHA-256")
    if record["zip_sha256"] != candidate_hash.lower():
        raise ValueError("release review ZIP SHA-256 differs from candidate")
    for field, allowed in REQUIRED_STATUSES.items():
        if record[field] not in allowed:
            raise ValueError(f"release review status not satisfied: {field}")
    dates = {}
    for field in DATE_FIELDS:
        value = record[field]
        if not re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", value):
            raise ValueError(f"invalid release review date: {field}")
        try:
            dates[field] = date.fromisoformat(value)
        except ValueError:
            raise ValueError(f"invalid release review date: {field}") from None
        if dates[field] > (today or date.today()):
            raise ValueError(f"future release review date: {field}")
    if not dates["build_date"] <= dates["windows_test_date"] <= dates["owner_approval_date"]:
        raise ValueError("candidate build, clean Windows test and owner approval dates are out of order")


def validate_happy_hour(chat_source: str) -> None:
    # The retired testing mode must never return in a public build.
    # Current events are authenticated by their original Discord timestamp,
    # and expiration must be enforced at detection, display, and timer ticks.
    if any(name in chat_source for name in (
        "PreviewExpiredHappyHourForTesting", "ShowExpiredHappyHourForAlphaTest",
    )):
        raise ValueError("obsolete Happy Hour preview mode was reintroduced")
    if not all(fragment in chat_source for fragment in (
        "DiscordTimestamp(activationId).AddHours(1)",
        "DiscordTimestamp(latest).AddHours(1) > DateTimeOffset.UtcNow",
        "DiscordTimestamp(candidate).AddHours(1) > DateTimeOffset.UtcNow",
        "ends <= DateTimeOffset.UtcNow) return;",
        "(!restartNotice.BannerActive && happyHourEndsAt <= DateTimeOffset.UtcNow) || !IsWindow(owner)",
        "if (restartNotice.BannerActive) SyncAnnouncementFace(false);",
        "SyncAnnouncementFace(!restartNotice.BannerActive && happyHourEndsAt > DateTimeOffset.UtcNow);",
        "happyHourEndsAt <= DateTimeOffset.UtcNow) {",
    )):
        raise ValueError("Happy Hour active-only display guard is missing")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--candidate-sha256", required=True)
    parser.add_argument("--source-revision", help="Full actual draft target SHA; required by publisher")
    args = parser.parse_args()
    try:
        validate_happy_hour(read_game_chat_sources(ROOT))
        validate_review((ROOT / "docs" / "RELEASE-REVIEW.md").read_text(encoding="utf-8-sig"),
                        args.tag, args.candidate_sha256, args.source_revision)
    except (OSError, UnicodeError):
        print("BLOCKED: release review or required source could not be read.")
        return 1
    except ValueError as error:
        print(f"BLOCKED: {error}.")
        return 1
    print("Candidate release evidence matches supplied identity; separate owner authorization is required.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
