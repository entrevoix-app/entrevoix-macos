# Decisions

Append-only planning log. D001 reserved for explicit program-freeze approval. No execution authorized yet.

- 2026-10-13 · D002 · PROJECT · Include all 13 audit fixes plus stale documentation, equivalent duplicate tests/helpers, and redundant Store forwarding cleanup; exclude redesign, new features, upgrades, release publishing, and open-ended rewrites — reason: user selected broader cleanup and named these three additions.
- 2026-10-13 · D003 · PROJECT · Pending local cloud edits win same-item conflicts until confirmed saved; unrelated remote changes merge; initial unknown baseline never deletes remote items — reason: user selected protect-pending-edits policy; preserves work without conflict UI or cloud schema change.
- 2026-10-13 · D004 · PROJECT · Human approval before app assembly, OAuth login, or real test-account CloudKit work; automated gates use fakes — reason: user selected checkpoint approval; app assembly terminates running instances and live validation touches personal services.
- 2026-10-13 · D005 · PROJECT · Preserve all public shared-package APIs; consolidate only equivalent tests and internal forwarding/helpers — reason: user selected API preservation; other clients consume shared package.
- 2026-10-13 · D001 · PROJECT · Program plan frozen: nine pending milestones, five dependency waves, five shared interfaces, H01–H05 checkpoints; execution not started and live-service approvals remain separate — reason: user explicitly approved complete plan and selected Approve and freeze after clean lint and ten-item consistency review.
