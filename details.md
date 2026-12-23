Version: 0.5
Last updated: 2026-12-22T20:13:12+05:45

# Frodigy Product Requirements

**Status** — Approved  
**Approval** — On 2026-12-22, the owner approved v0.1 with the first-release and timer decisions incorporated in v0.2, and authorized the Planner handoff.  
**Owner correction in v0.3** — A completed focus phase counts as completed work even when the following break is interrupted.  
**Owner addition in v0.4** — Include basic task deletion with confirmation.  
**Owner addition in v0.5** — Default to **True full screen** launch with an option for **Maximized window (show taskbar)** in Settings and `F11` / **Exit full screen** toggle.  
**Source** — Owner-supplied *Frodigy: Product Vision and Requirements* and approval decisions  
**Tagline** — Prodigy Level of Productivity

## Purpose and audience

Frodigy is a lightweight personal productivity and learning app for people who structure their own education, certification preparation, professional development, projects, and everyday responsibilities. One person can manage several learning journeys and personal commitments in the same workspace. Personal usefulness is the primary objective. Public distribution and adoption are secondary.

Frodigy provides direction, accountability, and consistency. It helps users find the next actionable commitment, focus on it, and see what they achieved. The core loop is **Plan → Focus → Accomplish → Record → Reflect → Repeat**. Quick entry, automatic records, and limited setup keep the effort of tracking work low.

The confirmed product choices are **Flutter**, **Windows desktop as the primary platform**, and **local SQLite**. The workspace currently contains the Flutter starter scaffold. The requirements below describe the intended product, and the acceptance checks describe the expected outcomes.

## Experience and daily workflow

### REQ-001 — Dashboard and personal context

Open to an Overview that shows a greeting using the preferred name, a life-day counter calculated from the date of birth, and the current local date, day, and time. Show today's recurring commitments, pending actionable tasks, relevant learning goals and priorities, daily completion progress, and compact productivity indicators. Provide quick task creation, access to the focus timer, and global search or the command palette. Prioritize commitments and keep the useful part of the checklist visible on standard desktop displays. Put detailed historical analytics in Progress.

**Acceptance** — With pending tasks and recurring commitments across several paths, the user can open Frodigy, identify what needs attention today, and act on it from the dashboard. The greeting and life-day count reflect their personal details.

### REQ-002 — Navigation, keyboard access, and visual direction

Use compact horizontal primary navigation near the top. Overview, Learning Paths, Tasks, Journal, and Progress are candidate labels. Provide global access to Focus, search or commands, Settings, and quick creation. Make section navigation, task creation, timer initiation, selection, and completion practical from the keyboard with predictable focus. Support mouse interaction throughout. The preferred visual direction is calm, professional, compact, and highly readable, with a polished dark interface and restrained accents as a design preference. Avoid a permanently expanded primary sidebar, oversized controls, and decorative clutter.

**Acceptance** — The user can navigate the main sections, create a task, start a timer, and complete an item using the keyboard, with mouse equivalents available for the same actions.

## Learning and task management

### REQ-003 — Learning paths

Provide a default path. Let users create, rename, switch between, and review progress for paths such as Cybersecurity, Linux Mastery, or University Studies. Each path groups its goals, milestones, and recurring learning commitments. Initial path creation requires minimal setup, and paths can evolve during use.

### REQ-004 — Long- and short-term goals

Support path-specific long-term goals for substantial objectives, generally a month or more, with meaningful progress tracking and optional milestones. Support path-specific short-term goals intended for fewer than 30 days. A short-term goal can stand alone or contribute to a long-term goal. The durations describe intended use and do not yet specify validation rules.

### REQ-005 — Recurring learning goals

Support configurable recurrence intervals, optional target durations and reminder times, manual completion, and persistent per-period completion history. When no time is configured, the user can complete an occurrence at any time in its period. The next occurrence becomes available automatically in the next applicable period.

### REQ-006 — Milestones

Let users add and complete meaningful checkpoints directly within a learning path or within an individual goal. Milestone completions contribute to accomplishment history. Goals can be created and completed with no milestones.

### REQ-007 — Global tasks

Support quick capture, editing, manual completion, optional deadlines and reminders, and smaller actionable subtasks. Tasks can stand alone or be associated with a path, goal, or milestone. Let the user delete a task from the app after confirming the specific task. Remove the task and its subtasks from task views and cancel pending task reminders. Preserve prior accomplishment and focus history and keep related learning records intact.

**Acceptance for REQ-003–007** — Create and rename a second path, switch between it and the default path, and check that each shows its own progress. Create independent and linked short-term goals, a long-term goal, and a milestone. Capture a standalone task and a linked task with a subtask. Cancel a deletion and verify the task stays visible. Confirm deletion of a task with reminders or past activity, then verify it stays out of task views after restart and prior history remains. Complete a flexible daily goal, then verify on the next day that a new occurrence is available and the prior completion remains in history.

## Focus and reflection

### REQ-008 — Focus cycle and access

Make the global focus timer available from each major screen. Start a standard session with one click or an equivalent shortcut. Default to 25 minutes of focus followed by a 5-minute break, with customizable durations. Starting schedules both phases and shows a brief confirmation toast. Notify the user at the end of focus and at the end of the break. Start another cycle only after deliberate user action. A session may stand alone or be associated with a learning path, goal, task, or general activity.

### REQ-009 — Focus continuity and history

Continue both phases normally when Frodigy is minimized or closed to the tray. Pause during Windows sleep or hibernation and resume the same phase with its remaining time when Windows wakes. A complete application exit or crash interrupts the active phase. If focus is interrupted before completion, recover its recorded time in a separate interrupted-focus total and leave the completed-focus count unchanged. Count a successfully completed focus phase as completed work immediately, even if the following break is interrupted. Keep phase outcomes distinct and prevent duplicate records during recovery. Automatically record completed focus with start and completion times, focus duration, status, and any association. Exclude break time from focus totals. Recorded time tracks effort, while skill or subject mastery is outside the timer's scope.

**Acceptance for REQ-008–009** — Start a 25/5 session from Tasks, minimize Frodigy or close it to the tray, and receive both notifications. Two completed focus phases add 50 minutes. Cancel an unfinished focus phase and confirm the completed count stays unchanged. Leave Frodigy unattended after a break and confirm no new session starts. Sleep and hibernate during a phase, then verify the remaining time on wake. Fully exit or force-close during focus and reopen twice to verify one interrupted record with separate recorded time. Repeat after focus completes during the break and verify one completed focus record with the full duration and a separate interrupted break outcome.

### REQ-010 — Personal journal

Provide a global journal for daily experiences, learning progress, accomplishments, challenges, reflections, personal thoughts, and ideas. Prioritize comfortable writing and easy retrieval. Evaluate rich editing during planning.

### REQ-011 — Progress overview

Generate progress from normal use. Include completed tasks, short- and long-term goals, milestones, recurring completions, active learning days, consistency, daily completion, completed focus sessions, and recorded focus time. Provide daily, weekly, and monthly focus totals, activity history, and path or activity breakdowns where associations exist. Provide an overall view that can be filtered.

### REQ-012 — Accomplishment history and activity heatmap

Show accomplishments chronologically and let users review a specific day and filter by learning path. Include a GitHub-style activity heatmap in the first release. Keep it simple, reliable, and extensible. Planning defines which activities count, the intensity scale, and interactions.

**Acceptance for REQ-010–012** — Write and retrieve a journal entry while using different paths. Complete a task, a recurring goal, a milestone, and a focus session, then verify that the relevant metrics, history, and heatmap cells update. Filter by path and confirm the records, totals, and heatmap match the selected scope.

## Windows behavior and performance

### REQ-013 — Startup and taskbar

Provide a setting to launch at Windows sign-in. The desired sign-in experience is a full-screen dashboard with a greeting, life-day counter, local date and time, and today's actionable checklist. Default normal desktop launch to **True full screen** (no title bar or taskbar) with a configurable **Maximized window** option showing the taskbar, plus `F11` and an explicit **Exit full screen** control. Make startup behavior configurable. Support standard Windows taskbar behavior, including pinning.

### REQ-014 — System tray and reminders

Provide a configurable close-to-tray option and an explicit complete exit. While in the tray, continue timers, breaks, reminders, and necessary background processing. Honor configured reminder times for tasks and recurring goals.

### REQ-015 — Resource use

Keep startup fast and desktop interaction responsive. Use little CPU, memory, and disk space, particularly during long sessions in the background. Avoid unnecessary polling, rendering, and animations while minimized. Set measurable performance targets and a reference environment in planning.

**Acceptance for REQ-013–015** — On Windows, enable and verify sign-in launch, pin the app, confirm that an active timer and configured reminder work from the tray, and exit completely. Measure startup, idle, and tray operation against the agreed targets.

## Local data, agent access, and recovery

### REQ-016 — Local persistence and ownership

Store productivity records locally in SQLite. Provide a discoverable Frodigy directory under the user's Windows Documents location for relevant data and documentation. Keep the app's core features available offline without accounts, subscriptions, cloud dependencies, or built-in AI. Store journals and personal data locally by default, and avoid unnecessary telemetry and network dependencies. Support transactional updates, relationship integrity, schema versioning and migrations, efficient history queries, and recovery from interrupted writes. Keep the architecture maintainable and extensible.

### REQ-017 — Authorized external tooling

In the first release, let the user direct an external agent or another local tool to inspect and modify authorized productivity records. Typical uses include reviewing learning plans and progress, preparing weekly plans, and managing goals, milestones, recurring commitments, and tasks. Supply an `AGENTS.md` in the user data directory with supporting documentation for the data model, relationships, permitted operations, business rules, validation, privacy, recovery, and verification. Explain the implications of giving external tools access to personal records. Guide agents to inspect, prepare, validate, apply transactionally, verify, and report changes concisely. The supported interface must enforce validation and data integrity in software. Keep the first implementation simple, reliable, and extensible. Planning will select the interface.

### REQ-018 — External changes and concurrency

Show supported external edits in Frodigy. Handle simultaneous access, stale data, conflicting updates, invalid writes, and recovery. Planning should define the supported interface, refresh behavior, and conflict handling.

### REQ-019 — Backup, restore, and portability

Let users create local backups manually, verify data integrity and version compatibility, restore backups, and recover safely if restoration fails. Select a portable backup or export format in planning. JSON is an option for export.

**Acceptance for REQ-016–019** — Use the dashboard, learning records, tasks, journal, and history with the network disconnected. Apply a supported authorized external edit and observe it in the app. Exercise an invalid and a conflicting edit and verify integrity and recovery. Create a backup, restore it, verify the records, and confirm that an unsuccessful restore leaves the user with recoverable data.

## Release scope and exclusions

The first release prioritizes the core productivity loop and includes authorized external editing and the activity heatmap. Keep paths and goals simple to start, record progress through normal work, and make reflection available through the journal and Progress. Product success includes reliable focus notifications, low background overhead, local ownership, and safe authorized external tooling.

Excluded from the initial scope are a dedicated calendar, detailed scheduling or time blocking, cloud synchronization, mandatory accounts, integrated AI, competency assessment, skill relationship graphs or complex skill trees, a separate refocus or asylum mode, and social or collaborative features. The dashboard provides the refocusing experience.

## Inputs and asset inventory

| Input | Status |
| --- | --- |
| Product name, tagline, vision, and approved horizontal navigation direction | Supplied by the owner |
| Flutter scaffold | Present, with the app entry point, starter widget test, and Windows runner |
| Product logo, custom app icon, brand fonts, and visual references | Availability unconfirmed. Confirm with the owner when design needs them. |
| Release date, budget, reference Windows hardware, and supported Windows versions | Unspecified |

## Decisions delegated to later stages

- Define the Flutter architecture, package choices, database schema, migrations, integrity rules, backup format, and recovery strategy.
- Define the external tool interface, supported modifications, and how the app handles concurrent updates and refreshes.
- Specify recurrence and date boundaries, activity and progress calculations, focus time attribution, and heatmap behavior.
- Define the Windows startup and tray implementation, reminder and notification behavior, timer recovery, packaging, supported versions, and tests. Set startup and resource budgets suitable for the reference Windows environment.
- Refine navigation labels, keyboard commands, dashboard layout, presentation of unset personal profile fields, journal editing, and the visual design system.

Planner uses this approved revision as the baseline.
