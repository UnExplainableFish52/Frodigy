# Frodigy

**Prodigy Level of Productivity** — a calm, offline-first personal productivity and learning workspace for **Windows 11 x64**, built with Flutter, local SQLite (WAL), and a companion Dart CLI for opt-in external agent workflows.

## Key features

- **Overview dashboard** — greeting with preferred name, life-day counter, daily completion ratio, recurring commitments, pending tasks with quick add, suggested next priority, and compact today's progress.
- **Learning Paths** — default path plus custom paths with long-term goals, short-term goals, recurring commitments (with 7-dot cadence indicators), and milestones.
- **Global Tasks** — quick capture, deadlines, reminders, subtasks, path/goal/milestone links, filter counts, right-aligned details panel, and confirmed deletion preserving accomplishment history.
- **Focus timer** — persistent 25/5 focus/break cycle using Windows `QueryUnbiasedInterruptTimePrecise` so sleep/hibernation pause timing cleanly; close-to-tray, phase notifications, and idempotent crash recovery that keeps completed focus separate from interrupted focus.
- **Personal Journal** — dated plain-text entries with search, unsaved-change protection, and draft retention on save failure. Private and excluded from external CLI access.
- **Progress & Consistency Heatmap** — 52-week month-framed activity heatmap (keyboard and pointer accessible), weekly focus trend with dashed gridlines, separate interrupted focus tracking, and chronological accomplishment history.
- **Settings & Launch modes** — default **True full screen** (no title bar or taskbar) or **Maximized window** (taskbar visible), `F11` toggle, Windows sign-in launch, close-to-tray, reminders, and full Data Management.
- **Authorized External CLI (`frodigy_cli`)** — disabled by default. Supports filtered reads and validated, replay-protected JSON batch writes (`batch_version: 1`) with live GUI refresh via directory watcher + `PRAGMA data_version`.
- **Backup, Restore & Recovery** — verified `VACUUM INTO` snapshots, atomic export, exclusive `.lock` safe restore with pre-restore snapshot, pending-restore marker recovery, `workspace_generation` rotation, and automatic reset of external access to disabled.

## Storage locations

| Purpose | Path |
| --- | --- |
| Live SQLite DB & automatic backups | `%LOCALAPPDATA%\Frodigy\frodigy.sqlite` and `\backups\` |
| Discoverable agent workspace docs | `%USERPROFILE%\Documents\Frodigy\` (`AGENTS.md`, `SCHEMA.md`) |

No accounts, cloud services, telemetry, or internet connection are required.

## Prerequisites

- **Windows 11 x64**
- **Flutter SDK** (`C:\dev\flutter\bin\flutter.bat` on this dev machine)
- **Visual Studio 2022** with the *Desktop development with C++* workload

## Common commands

### Analyze & test

```powershell
flutter analyze --no-pub
flutter test --no-pub
```

### Run in debug mode (disposable dev database)

```powershell
flutter run -d windows --dart-define=FRODIGY_DEV_WORKSPACE="$PWD\.dart_tool\dev03-smoke\frodigy.sqlite"
```

### Build release artifacts (GUI + CLI + ZIP)

```powershell
powershell -ExecutionPolicy Bypass -File tool/build_release.ps1
```

Outputs:
- `build\windows\x64\runner\Release\` — desktop application (`frodigy.exe`)
- `build\frodigy_cli\bundle\` — companion CLI (`bin\frodigy_cli.exe`)
- `build\release\frodigy-windows-x64.zip` — packaged release archive (excludes `designAssetsStich/` and dev data)

## Using the companion CLI (`frodigy_cli`)

1. Open Frodigy → **Settings → Data Management**.
2. Enable **Allow external agent access (CLI)**.
3. Click **Open agent instructions** to generate/open `Documents\Frodigy\AGENTS.md` and `SCHEMA.md`.

```powershell
# Version & loaded SQLite runtime check
frodigy_cli version

# Filtered reads (no journal text, profile, or settings exposed)
frodigy_cli read status
frodigy_cli read tasks --overdue true
frodigy_cli read progress --from 2026-12-01 --to 2026-12-31

# Dry-run validate (executes inside a rolled-back transaction)
frodigy_cli validate --file batch.json

# Atomic apply with operation_id replay protection & generation check
frodigy_cli apply --file batch.json
```

See `Documents\Frodigy\AGENTS.md` and `SCHEMA.md` for full payload formats, excluded operations, and error codes.

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| `Ctrl+K` | Command palette / search |
| `Ctrl+N` | New task |
| `Ctrl+Shift+F` | Start focus or open active timer |
| `Ctrl+1..5` | Switch primary tabs |
| `Ctrl+S` | Save journal entry or edit dialog |
| `F11` | Toggle true full screen |

## Project documentation (DDP)

- [goals.md](goals.md) — DEV-04 & final polish goals
- [status.md](status.md) — current implementation & verification status
- [log.md](log.md) — append-only activity log (`+05:45`)
- [blueprint.md](blueprint.md) — iteration roadmap
- [details.md](details.md) — approved product requirements
- [plan.md](plan.md) — approved technical architecture & budgets
- [design.md](design.md) · [design-system.md](design-system.md) — UI & visual tokens
