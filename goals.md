Version: 0.4
Last updated: 2026-12-22T20:45:03+05:45

# Frodigy Completion Goals (DEV-04 & Final Polish)

**Purpose** — Break the remaining work between the current DEV-03 build and a finished, release-ready Frodigy v1.0 into **three concrete, bounded goals**. Designed so either:
- **Sequential execution (current `AGENTS.md` Solo rule):** complete Goal 1 → Goal 2 → Goal 3 in order, verifying tests/build after each.
- **Parallel agent execution (if owner explicitly runs `/teamwork` or authorizes multi-agent mode):** assign Goal 1 as the schema anchor, then run Goal 2 and Goal 3 in parallel against the agreed interface contract.

**Baseline** — [details.md v0.5](details.md), [plan.md v0.5](plan.md), [design.md v0.3](design.md), [design-system.md v0.2](design-system.md), [blueprint.md v0.9](blueprint.md), [status.md v0.23](status.md).

**Visual reference** — All six Stitch PNG/HTML pairs in [designAssetsStich/](designAssetsStich/) and real brand icons in [assets/icons/](assets/icons/).

---

## Goal 1 · Authorized External CLI, Agent Docs & Live Refresh (DEV-04A)

**Owner** — *I pursue this goal first (anchor goal).*  
**Requirements** — `REQ-017`, `REQ-018`  
**Status** — Implemented & verified (CLI compiled, 27/27 suite passing)

### Deliverables
- **Schema v4 migration** in [lib/data/workspace.dart](lib/data/workspace.dart):
  - Add `external_access_enabled` (INTEGER 0/1, default 0) and `workspace_generation` (TEXT UUID/nonce, rotated on restore) to `settings`.
  - Add `cli_receipts` table (`operation_id PRIMARY KEY`, `request_hash`, `result_json`, `applied_at`).
  - Expose `PRAGMA data_version` read helper so the worker can detect external writes.
- **Shared JSON batch validator & handler** (reused by GUI and CLI):
  - Filtered reads for paths, goals, milestones, tasks, recurring records, and progress.
  - Allowlisted batch commands: `preview` / `validate` / `apply` with `workspace_generation`, `operation_id` replay protection, payload bounds, revision checks, and atomic rollback.
  - Explicitly exclude raw SQL, journal text, profile/settings changes, timer transitions, and task deletion.
- **Companion Dart CLI** (`bin/frodigy_cli.dart`):
  - Runs on demand using the shared core and SQLite bundle (`dart build cli`).
  - Enforces the `external_access_enabled` gate and returns structured JSON errors/results.
- **Discoverable agent workspace docs** (`Documents\Frodigy\AGENTS.md` + schema/API reference) created on setup or **Open agent instructions**, keeping live DB and backups inside `LocalAppData\Frodigy`.
- **Live GUI refresh**: watch DB directory + compare `PRAGMA data_version` on the worker connection (plus refresh on window resume/focus and before evaluating reminders).
- **Tests**: CLI disabled rejection, valid read/preview/apply, replay idempotency, conflicting `operation_id` error, stale revision rejection, journal/deletion exclusion, and live `data_version` detection.

### Completion signal
CLI builds cleanly with `dart build cli`, passes all automated tests, and an external batch edit refreshes the running app without losing data.

---

## Goal 2 · Backup, Restore & Safe Recovery (DEV-04B)

**Owner** — *Parallel Agent A (or sequential after Goal 1).*  
**Requirements** — `REQ-016`, `REQ-019`  
**Status** — Implemented & verified (CLI compiled, 27/27 suite passing)

### Deliverables
- **Backup module** (`lib/data/backup.dart`):
  - Manual snapshot via SQLite `VACUUM INTO` to a staging file under `LocalAppData\Frodigy\backups`.
  - Validate `application_id`, `user_version`, `PRAGMA integrity_check`, and `PRAGMA foreign_key_check` before publishing.
  - Optional export copy to a user-selected location.
- **Safe restore workflow**:
  - Block or ask explicit cancel if a focus cycle is active.
  - Acquire **exclusive** `.lock` guard, validate & migrate a staged copy, create a verified pre-restore snapshot, checkpoint and close live DB, record a pending-restore marker, replace atomically, and clear marker on success.
  - On next startup, resolve any pending-restore marker before opening normal writes.
  - Rotate `workspace_generation` and reset `external_access_enabled` to `0` after restore.
- **Settings → Data Management UI** (in [lib/ui/settings.dart](lib/ui/settings.dart)):
  - Display Private Storage (`LocalAppData\Frodigy`) and Agent Workspace (`Documents\Frodigy`) with **Open folder** buttons and copyable paths.
  - **Allow external agent access** toggle with privacy/scope warning + **Open agent instructions**.
  - **Create backup**, **Export backup**, and **Restore backup** confirmation dialog (**Cancel** default) with persistent progress/error/recovery status.
- **Tests**: backup integrity check, incompatible newer-schema backup rejection, corrupt file rejection leaving live DB intact, open-connection lock handling, pending-marker recovery, and post-restore generation rotation / external access reset.

### Completion signal
Backup and restore drills pass automated tests and leave recoverable data on every simulated failure path.

---

## Goal 3 · Stitch Visual Polish, Docs, Release Packaging & Final Verification

**Owner** — *Parallel Agent B (or sequential after Goal 2).*  
**Requirements** — `REQ-001`–`REQ-015`, release readiness  
**Status** — Implemented; release ZIP awaiting closing PID `23260` & owner visual/native checks

### Deliverables
- **UI polish to closely match the 6 Stitch screenshots** in [designAssetsStich/](designAssetsStich/):
  - **Overview** (`overview.png`): path pill badges on rows, styled due-date chips (`Due today`, `Overdue`, `Tomorrow`), crisp card proportions and spacing.
  - **Learning Paths** (`learningpath.png`): 7-dot recent occurrence cadence indicators on recurring goal rows (with accessible tooltips like `Completed on Tuesday`), cleaner goal progress bars & metadata alignment.
  - **Tasks** (`tasks.png`): `All (N)` / `Overdue (N)` counts on filter chips, right-aligned key-value rows in **Selected Task**, pill badges + colored due text, full-width primary **Start focus on task** button.
  - **Journal** (`journal.png`): cleaner header/editor chrome, crisp selected entry border with `Day <N> · date` header, and pinned status footer.
  - **Progress** (`progress.png`): subtle month framing containers around the heatmap, horizontal dashed reference lines on the Weekly Focus Trend chart, and `Today` / `Day <N>` badges in Accomplishment History.
  - **Settings** (`settings.png`): side-by-side **Focus Sessions** + **Windows Integration** cards on wide layouts, no duplicated sections when viewing **Personalization**.
- **Documentation sync**:
  - Replace starter [README.md](README.md) with real Frodigy run, build, CLI, backup, and testing instructions.
  - Record owner-requested default **True full screen** vs **Maximized window** launch modes in approved specs (`details.md`, `plan.md`, `design.md`) once confirmed.
- **Release packaging & verification**:
  - `tool/build_release.ps1` producing both `flutter build windows --release` and `dart build cli` bundles into a clean private release ZIP (excluding `designAssetsStich/` and disposable data), verifying bundled `sqlite3.dll` (3.53.4) in both.
  - Final owner Windows checklist: tray **Exit**, sleep/hibernation wake timing, sign-in launch, both launch modes, and release startup / idle tray CPU & RAM spot-check against [plan.md](plan.md) budgets.

### Completion signal
Release ZIP builds cleanly, automated tests and analyzer pass, `README.md` is complete, owner confirms visual polish & native checks, and the project is ready for independent **Reviewer** handoff in a fresh context.

---

## Dependency map

```text
Goal 1 (schema v4, CLI, agent docs, live refresh)
   ├──► Goal 2 (uses schema v4 workspace_generation + exclusive lock + Data Management UI)
   └──► Goal 3 (UI polish can start in parallel; final release build packages Goal 1 CLI + Goal 2 backup/restore)
```
