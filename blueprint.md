Version: 0.9
Last updated: 2026-12-22T20:23:32+05:45

# Frodigy Development Blueprint

**State** — DEV-04 implementation across Goals 1, 2, and 3 is complete (schema v4, `frodigy_cli`, live `data_version` refresh, `VACUUM INTO` backup/restore/recovery, Data Management UI, Stitch visual polish, `README.md`, spec sync, and `tool/build_release.ps1`). Analysis clean (0 issues), 22/22 tests passing, CLI release bundle built (SQLite 3.53.4), Windows debug build green. Release ZIP packaging awaits closing the currently running `Release\frodigy.exe` (PID `23260`) plus final owner visual/native checks before **Reviewer** handoff. See [status.md](status.md) and [goals.md](goals.md).

**Approved baseline** — [Requirements v0.4](details.md), [technical plan v0.4](plan.md), [interface design v0.2](design.md), and [design system v0.2](design-system.md)

**Visual references** — [Original Stitch PNG and HTML pairs](designAssetsStich/)

Use the approved plan for technical decisions and the design documents for interaction and styling. Inspect the matching Stitch PNG and HTML before building each surface. Make each iteration usable and verify it before continuing. Record actual checks, results, and blockers in [status.md](status.md) and [log.md](log.md).

## DEV-01 · Windows and SQLite feasibility

Start with the existing Windows runner and Flutter scaffold. The owner confirmed that Flutter and Windows development are working on their machine. Move directly to Frodigy-specific analysis, tests, dependency resolution, and packaging. Investigate general tooling only if a project check exposes a problem. Resolve the planned `sqlite3` dependency and verify packaging for both Windows Flutter and the Dart CLI, including the SQLite version with the WAL-reset fix. Use disposable data and a narrow verification path for a shared read/write round trip, locks, and the proposed Windows awake clock, tray, and notification adapters. Build on the existing runner. Keep temporary feasibility code out of final feature paths.

**Completion** — Record build and runtime evidence for the available toolchain and record any Windows checks that require the owner's machine. Surface any material incompatibility before adopting a replacement. Next, build the shell, local store, and daily workflow.

## DEV-02 · Resizable shell, local store, and daily workflow

After platform feasibility, establish the shared Dart validation and persistence layer, initial migrations, database worker, dark theme, app typography, icon subset, horizontal navigation, and shortcut handling. Implement Overview, Learning Paths, goal and milestone management, recurring completions, and Tasks. Use actual persisted records and empty first-run states.

**Completion** — Validate in-app creation, edit, completion, and confirmed task deletion. Check failed and canceled deletion, stale edits, reminder suppression, and retained history. Test data reload, path links, recurrence rollover, and basic keyboard flows. Request the owner's Windows screenshots or feedback for split and compact layouts. Next, connect the focus and reflection workflows.

## DEV-03 · Focus, Windows integration, journal, and progress

Add the persisted focus state machine and Windows phase, reminder, tray, and sign-in integration. Build the journal, accomplishment history, focus statistics, and heatmap from real activity. Use the design system and original screens for countdown states, writing density, chart colors, and accessible readouts.

**Completion** — Verify completed focus counts immediately and retains its history and heatmap event through a break interruption. Verify partial interrupted time is separate, recovery is idempotent, and sleep or hibernation preserves remaining time. Check journal failure recovery, path/date filters, and keyboard heatmap selection. Obtain real Windows feedback on native integration and resizing. Next, exercise authorized external access and recovery.

## DEV-04 · External access, backups, and release validation

Implement opt-in CLI reads and validated writes, workspace documentation, refresh, and manual backup and restore. Complete font licensing and branded icon packaging using the approved sources. Build the two release artifacts and document the normal run and build paths.

**Completion** — Exercise concurrent updates, conflict and replay handling, offline operation, staged restore failure, and a verified backup restore. Run the required release and performance checks from the approved plan and report the evidence to the owner before the independent Reviewer handoff.

## Working agreement

Work directly in the Frodigy workspace without subagents. Keep feature changes in scope and dependencies limited to what the approved plan needs. Run feasible focused checks in the current environment. Ask the owner to run the app and share screenshots or feedback when native behavior or rendering requires their Windows session. Keep the source assets as references and use disposable data for destructive checks.
