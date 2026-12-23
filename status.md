Version: 0.24
Last updated: 2026-12-22T21:06:32+05:45

# Frodigy development status

**Current state** — Added `Ctrl+W` (minimize / hide to tray) and `Ctrl+Q` (graceful full exit) shortcuts on top of the completed DEV-04 implementation across **Goal 1** (schema v4, `frodigy_cli`, shared JSON batch API, agent docs using Windows Documents known folder `FOLDERID_Documents` with `%USERPROFILE%\Documents\Frodigy` fallback, live `data_version` refresh), **Goal 2** (`VACUUM INTO` backup/export, exclusive `.lock` safe restore, pending-restore recovery, Settings → Data Management UI), and **Goal 3** (Stitch visual polish across all 6 screens, `README.md`, spec sync for launch modes, `tool/build_release.ps1`). Analysis clean (0 issues), **27/27 tests passing**, and Windows **debug** build green (10.7 s). Close any running `Release\frodigy.exe` and rerun `tool/build_release.ps1` to generate the updated release binary and ZIP.

**Approved revisions** — [Requirements v0.5](details.md), [technical plan v0.5](plan.md), [interface design v0.3](design.md), and [design system v0.2](design-system.md). *(Synced owner-requested launch window modes across `details.md`, `plan.md`, and `design.md`.)*

**Active iteration** — DEV-04 ([blueprint.md v0.9](blueprint.md), [goals.md v0.4](goals.md)). Next action: close the running `Release\frodigy.exe`, run `powershell -ExecutionPolicy Bypass -File tool/build_release.ps1`, complete the remaining native Windows checks (launch modes, sleep/wake timing, tray Exit, CLI live refresh in-app, backup/restore click-through, and release CPU/RAM spot-check), then hand off to **Reviewer**.

| Area | Status | Notes |
| --- | --- | --- |
| DEV-01 SQLite feasibility | Verified | Flutter Windows and CLI executables loaded SQLite **3.53.4** (`sqlite3` 3.5.2 in `pubspec.lock`). Both bundles contain `sqlite3.dll` (1,709,056 B). |
| Local store (schema v4) | Implemented and tested | Migrations v1→v2→v3→v4 with automatic verified pre-migration backup (`backups/pre-migration-v*-*.sqlite`), `external_access_enabled`, `workspace_generation`, and `cli_receipts`. |
| Daily workflow & layout | Owner-verified + polished | Overview (path pills, styled due chips, even progress tiles), Learning Paths (7-dot cadence indicators with tooltips, split Path completion hero, right-aligned goal %/due), Tasks (filter chip counts, pill badges, right-aligned key-value details, full-width focus button), Journal (borderless writing chrome, pinned footer), Progress (month-framed heatmap containers, dashed Weekly Focus Trend gridlines, `Today` / `Day <N>` history badges), Settings (side-by-side Focus + Windows cards on wide layouts, no duplicated sections). |
| Focus state machine & UI | Owner-verified | Confirmed `Ctrl+Shift+F`, 1-min defaults, cancel/keep-focusing/end-unfinished-focus dialog. Completed focus survives break interruption (automated tests). |
| Journal | Owner-verified + polished | Confirmed create/edit/save/unsaved-changes indicator. Save-failure draft retention and retry covered by automated test. |
| Progress & 52-week heatmap | Owner-verified + polished | Month-framed heatmap, dashed reference gridlines, path/date filters, separate interrupted focus totals. |
| Windows integration & launch mode | Partially owner-verified | Close-to-tray, minimize-to-tray, tray open/expand, `F11`, and notifications owner-verified. Launch window modes (**True full screen** default vs **Maximized window**) await quick re-check. Sleep/hibernation wake timing and tray **Exit** remain unverified. |
| External CLI, agent docs & live refresh (Goal 1) | Implemented and tested | `lib/data/hash.dart` (pure-Dart SHA-256 + UUID v4), `lib/data/external_api.dart` (filtered reads, `batch_version: 1`, `preview`/`validate`/`apply`, replay & conflict handling, `AgentDocs`, `defaultAgentWorkspaceDir({String? documentsPath})`), `getDocumentsPath` on `frodigy/windows` (`SHGetKnownFolderPath(FOLDERID_Documents)` in `windows/runner/windows_integration.cpp` + `lib/platform/windows_bridge.dart`, wired in `lib/main.dart`), `bin/frodigy_cli.dart` compiled to `build\frodigy_cli\bundle\bin\frodigy_cli.exe`, directory watcher + `PRAGMA data_version` refresh in `WorkspaceWorker` & `lib/main.dart`. Automated tests passing; live GUI observation pending owner run. |
| Backup, restore & recovery (Goal 2) | Implemented and tested | `lib/data/backup.dart` (`VACUUM INTO`, `application_id`/`user_version`/`integrity_check`/`foreign_key_check`, atomic export, exclusive `.lock` restore with pre-restore snapshot, pending-restore marker recovery, `workspace_generation` rotation, external access reset) + full Settings → Data Management UI. Automated tests passing; interactive UI drill pending owner run. |
| Release packaging & docs (Goal 3) | Implemented, release EXE locked | Updated [README.md](README.md), synced specs, added [tool/build_release.ps1](tool/build_release.ps1). Debug EXE and CLI release bundle built cleanly; release EXE rebuild requires closing PID `23260` first. |

## Verification performed

- `C:\dev\flutter\bin\flutter.bat analyze --no-pub` — passed, **No issues found** (1.6 s).
- `C:\dev\flutter\bin\flutter.bat test --no-pub` — **27/27 tests passed** (3 s), including the 3 review regression tests plus expanded tests for `defaultAgentWorkspaceDir` (absolute redirected Documents folder, trailing slash, spaces, Unicode/`#`/`%`, UNC path, relative/malformed path fallback, empty/whitespace/null fallback) and `DesktopBridge.getDocumentsPath` (padded path trimming, whitespace-only/empty/null/`MissingPluginException` fallback).
- Compiled CLI E2E check (prior pass; `build\frodigy_cli\bundle\bin\frodigy_cli.exe` against a disposable v4 database): verified `version` (`schema_version: 4`, `batch_version: 1`, `sqlite_version: "3.53.4"`), `docs`, disabled gate (`external_access_disabled`, exit `2`), missing/unknown CLI flags (`invalid_arguments`, exit `1`), invalid UTF-8 batch file (`invalid_json`, exit `2`), invalid `--from` date (`invalid_filter`, exit `2`), `validate` dry run, `apply`, idempotent replay, `operation_id_conflict` (exit `2`), `read tasks` (without `deleted_at`), and UTF-8 BOM handling.
- `C:\dev\flutter\bin\flutter.bat build windows --debug --no-pub` — **succeeded in 9.8 s** (`build\windows\x64\runner\Debug\frodigy.exe`).
- `powershell -ExecutionPolicy Bypass -File tool/build_release.ps1` (prior pass) — analyzer, 25/25 tests, and `dart build cli` all succeeded; `flutter build windows --release --no-pub` failed with `LNK1104` solely because `build\windows\x64\runner\Release\frodigy.exe` is currently running (PID `23260`). Not terminated automatically.

## Remaining owner checks before Reviewer handoff

1. Close the running `build\windows\x64\runner\Release\frodigy.exe` (PID `23260`), then run:
   ```powershell
   powershell -ExecutionPolicy Bypass -File tool/build_release.ps1
   ```
   Confirm `build\release\frodigy-windows-x64.zip` is generated cleanly.
2. Visually inspect the 6 polished screens against [designAssetsStich/](designAssetsStich/) (Overview, Learning Paths, Tasks, Journal, Progress, Settings) at 1366×768, 1920×1080, and a narrow snapped window.
3. Complete remaining Windows native checks:
   - Default **True full screen** vs **Maximized window** launch modes (`F11` & **Exit full screen**)
   - Tray **Exit** confirmation
   - Sleep/hibernation wake timing during active focus
   - Enable **Settings → Data Management → Allow external agent access**, click **Open agent instructions**, run `frodigy_cli apply`, and verify live GUI refresh
   - Create/export/restore a backup from Settings → Data Management
   - Spot-check release startup time and idle tray CPU/RAM against [plan.md](plan.md) budgets

## Known limitations

- `Release\frodigy.exe` was locked by the running desktop instance (PID `23260`), so the final release ZIP has not yet been created.
- Visual polish across the 6 Stitch screens was verified by analyzer + widget layout tests, not yet visually confirmed with desktop screenshots.
- Live `Directory.watch` refresh and `explorer.exe` folder launching were not interactively exercised in the running desktop session.
- Detailed event history is in [log.md](log.md).
