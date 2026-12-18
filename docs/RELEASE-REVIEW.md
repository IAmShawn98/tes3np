# Release validation status

## Historical review statuses (not candidate evidence)

- TES3MP source: VERIFIED_SOURCE_AND_BUILD
- Asset distribution: MAINTAINER_APPROVED
- Windows testing: CLEAN_MACHINE_TESTED

## Candidate release evidence

The following JSON record must describe the exact reviewed candidate before publication.
Null means no candidate is approved. Keep raw evidence and approval details out of this file.
The required fields are schema_version (1), tag, source_revision (full lowercase Git SHA),
zip_sha256 (lowercase SHA-256), build_provenance (REVIEWED_CANDIDATE_BUILD),
tes3mp_source (VERIFIED_SOURCE_AND_BUILD), asset_distribution (ASSET_RIGHTS_REVIEWED
or MAINTAINER_APPROVED), windows_testing (CLEAN_MACHINE_TESTED), windows_environment
(CLEAN_WINDOWS), owner_release_approval (APPROVED), and build_date,
windows_test_date and owner_approval_date (YYYY-MM-DD, in chronological order).
Record these statuses only after the exact candidate has received the corresponding review.
The record is not a substitute for explicit owner authorization to publish.

```json
null
```
