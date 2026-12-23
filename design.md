Version: 0.3
Last updated: 2026-12-22T20:13:12+05:45

# Frodigy Interface Design

**Status** — Approved  
**Approval** — On 2026-12-22, the owner approved v0.1, directed the task deletion addition in v0.2, and authorized Developer.  
**Owner addition in v0.3** — Reflect default **True full screen** vs **Maximized window** launch modes in Windows Integration and header toggle behavior.  
**Approved inputs** — [Requirements v0.4](details.md) and [Technical plan v0.4](plan.md)  
**Visual specification** — [Design system v0.2](design-system.md)

## Design direction and evidence

Frodigy is a compact, keyboard-first Windows workspace for directing, doing, and reviewing independent learning. The graphite surfaces, sky-blue actions, emerald completion cues, geometric headings, and monospaced numbers come from the supplied Stitch designs. Keep the horizontal application shell. Give the most space and the clearest actions to the work the user can do now. Show progress in context on Overview and use Progress for analysis.

Inspected the Flutter entry point and widget test, dependencies and analyzer settings, platform scaffolds, and Windows runner, resources, and manifest. The project has the Flutter counter starter, a Windows runner that starts at a nominal 1280 × 720, per-monitor DPI awareness, and a scaffold icon. The runner uses a resizable overlapped window and handles resize and DPI-change messages. The starter size is a window default. Flutter lays out the content from incoming constraints. [Starter UI](lib/main.dart) · [Widget test](test/widget_test.dart) · [Windows runner](windows/runner/main.cpp) · [Window handling](windows/runner/win32_window.cpp) · [Windows manifest](windows/runner/runner.exe.manifest)

Inspected all six 1280 × 1024 PNGs, HTML headings and layout classes, both prototype and main styles, icon usage, and external dependencies. All six exports share the same Tailwind configuration and header mark. Color samples from each PNG match the authored canvas and panel tokens. Sampled controls also confirmed the input, selected row, and accent colors, and the Progress PNG confirmed the heatmap palette. The native design retains the dimensions of reusable elements where appropriate and adapts each layout to the window.

## Resizing and desktop shell

Measure **usable content width** after page gutters in logical pixels. Center the shell contents and page body in an outer width of up to 1400. Allow vertical scroll below the persistent header. Use 24 px horizontal gutters at medium and wide widths and 16 px at compact widths. Use 16 px between peer panels. The baseline shell is 56 px high and can grow to keep text and controls readable. Use widget constraints for panel decisions and honor the Windows display scale and text scale. [Flutter adaptive layout guidance](https://docs.flutter.dev/ui/adaptive-responsive/general)

| Usable width | Shell and layout behavior |
| --- | --- |
| Wide, 1100 and above | Show full product mark, text destinations, Search or jump, New Task, Focus timer, and Settings. Use split panels and three-column goal groups where specified. |
| Medium, 760–1099 | Keep the text destinations in a horizontal group when they fit. Collapse Search and New Task to labeled icon actions as needed. Wrap filter bars. Use two-column layouts only where both content areas meet their minimum widths. |
| Compact, below 760 | Keep navigation horizontal with an active destination control that opens a menu of all five destinations. Keep Focus and Search within reach and place New Task and Settings into a labeled overflow if needed. The shell may use two horizontal rows in a narrow or large-text window. Stack content and switch list-detail screens to one pane at a time. |

At any width, if the measured labels, text scale, or platform insets make a layout too tight, use the next more compact arrangement. Resize without reinitializing the selected record, scroll position, draft, or filter state. When a split pane collapses, continue showing the detail if the user was editing it. A Back action returns to the prior selection in the list. Wrap labels, move secondary metadata below primary text, and keep the title, status, and main action visible. Reserve horizontal scrolling for the heatmap and other data that has a meaningful horizontal axis. Keep standard Windows title bar, resizing, and snap behavior. In sign-in full-screen mode, show an explicit **Exit full screen** action and support `F11`. Leaving full-screen restores the normal window.

## Navigation and keyboard behavior

The shell destinations are **Overview**, **Learning Paths**, **Tasks**, **Journal**, and **Progress** in that order. Settings opens from the gear and remembers the previous destination for Back. Focus is a utility on every screen. Route transitions retain filters and selected item by ID when useful. The app startup view is Overview.

| Key | Interaction |
| --- | --- |
| `Ctrl+K` | Open the command palette and focus its search field |
| `Ctrl+N` | Open global New Task and focus the title |
| `Ctrl+Shift+F` | Start default focus when idle, or open the existing timer while active |
| `Ctrl+1` to `Ctrl+5` | Go to the corresponding primary destination |
| `Tab` / `Shift+Tab` | Move between controls and groups in the visual reading order |
| Arrow keys | Move in tabs, list navigation, menus, and heatmap without adding every cell to the Tab order |
| `Enter` / `Space` | Open the selected row or command with Enter. Activate the focused checkbox with Space. Standard buttons accept either. |
| `Ctrl+S` | Save the current journal entry or open edit form |
| `Esc` | Close the top menu or dialog, then return focus to its trigger. From a compact detail view, return to its list when there is no unsaved change. |
| `F11` | Toggle the app's full-screen presentation |

Shortcuts operate within Frodigy. The command palette groups navigation, actions, and local task and goal results with names and optional path labels. Arrow and Enter select the result. Show **No matching commands or records** with a clear-search action if useful. Journal content stays within Journal. Use explicit focus scopes and visible focus indicators. On route entry, move focus to the heading or the explicitly requested input. After closing a modal, restore focus to its trigger. When an item is removed from the current filter by completion, focus the next visible row or the section heading. Announce validation errors and status changes without stealing keyboard focus. Use the standard accessible role and name for custom widgets. [Flutter focus](https://docs.flutter.dev/ui/interactivity/focus) · [Windows keyboard interactions](https://learn.microsoft.com/en-us/windows/apps/develop/input/keyboard-interactions)

## Screens and layout

### Overview · REQ-001, REQ-005, REQ-007–009

At the top, show a greeting, local day/date/time, and the life-day chip when the profile has a birth date. Use **Welcome to Frodigy** with a small **Set up profile** link when neither personal field has been set. The daily completion card shares the greeting band on wide layouts and becomes a separate compact strip below the greeting when needed. Display the actual count and percentage. When there is no eligible work, use **Nothing due today** in place of a percentage.

Below the band, use the approximate 7:5 split visible in Stitch. The left column shows Today's commitments, then Pending tasks with a quick-add field. The right column shows Next priority with a one-action focus button, followed by Today's progress and a link to Progress. At medium widths, put the checklist and task list first. At compact widths, put the greeting and daily progress above commitments and tasks in one column. Next priority and metrics follow. The global focus action remains accessible.

Commitment rows show title, optional path, and meaningful recurrence status. Task rows show title, optional path and due state, a checkbox, and an available focus action. Quick Add requires a title only. Enter saves and clears the field after commit. On error, preserve the input and show a retry. Use a simple priority ordering for the suggestion card: overdue actionable tasks, then tasks due today, then incomplete recurring commitments, then the next pending task. Order ties by due time or stable list order. Show the reason, such as **Due today**, and offer **Start focus**. When no work is eligible, omit the suggestion card or show a concise all-caught-up state where it helps. Keep current-day focus statistics small. Use **Today's progress** instead of the mockup's **Today's telemetry**.

### Learning Paths · REQ-003–006

Show a horizontal path selector, **Rename path**, and **New path**, followed by the selected path's heading, optional description, and progress summary. A path is selected even if it has no records. On compact windows, use an accessible path selector and keep New Path in the same control group. Long names wrap in headings and remain readable in the selector.

Use three peer panels in wide windows for **Long-term goals**, **Short-term goals**, and **Recurring goals**, matching the export. At medium widths, place the first two side by side when each is at least 320 px and show Recurring goals below. Stack all panels at compact widths. Each panel has a labeled add action and a compact empty state. Long-term cards display milestones or the provided progress value. Short-term rows show deadline or completion state and optional parent association. Recurring rows show the interval, optional duration and reminder, current-period check control, and recent occurrences where available. Represent occurrence data with accessible labels such as **Completed on Tuesday**.

Show milestones for a selected goal in its detail view. Provide a **Milestones** entry under the path summary for checkpoints attached directly to the path. Use the same compact form style for a new path, goal, milestone, or recurring rule. Use only the fields applicable to the record. Surface validation under the relevant field, and retain the draft when linking to a stale record fails.

### Tasks · REQ-007–009

Show title, status filters, local text filter, and path selector. Keep the quick-add input above the result list. Organize rows into overdue, pending, and completed groups and show only groups that belong to the selected filter. Preserve standalone tasks in **All paths**. Overdue uses a warning glyph with visible **Overdue** wording. Due today, reminder set, and completed each have a text equivalent. Row selection opens details and has a separate checkbox hit area.

Use the Stitch 8:4 balance for the task list and detail, with at least 440 px for the list and 300 px for details. At medium widths, use a split view only when both minima and the 16 px gap fit. On smaller widths, open details as an in-page destination with Back in the header. The detail displays title, path, goal and optional milestone, deadline, reminder, subtasks, and **Start focus on task**. Optional fields expose an edit action and do not show fabricated values. When no record is selected, use **Select a task to see its details** in wide views. Distinguish an empty database from a filter with no matches and offer **New task** or **Clear filters** as appropriate.

Place the Stitch trash icon in the selected task's detail header with the **Delete task** tooltip and accessible name. Open a confirmation titled **Delete task?** with the task's title and a concise explanation that the task and subtasks will leave the task list and past activity will remain in history. If a reminder is set, say it will be canceled. Focus **Cancel** initially and use the destructive **Delete task** button as the explicit confirmation. `Esc` cancels and returns focus to the trigger. After a committed deletion, return focus to the next visible task, the previous visible task, or the list heading when no tasks remain. In compact layouts, return from details to the filtered list. If deletion fails, retain the task and show the error inside the confirmation with the option to retry.

### Focus utility · REQ-008–009, REQ-014

The global idle button appears as **25:00** with the timer icon and an accessible **Start 25-minute focus** label when the default is 25 minutes. One click starts focus. The same button displays the remaining time and opens the timer panel when active. The panel is reachable from the shell or the palette, and shows the phase label, time remaining, association if present, and cancel or end-break action. Use a compact popover on wide windows and a width-capped modal for tight windows. Configure the default 25/5 lengths in Settings. Support optional association on a selected task, learning goal, path, or general activity.

| State | Display and feedback |
| --- | --- |
| Focus started | Accent timer and **Focus** label. Brief **Focus started** toast, with no focus transfer. |
| Focus completed | Save the full measured focus and increment completed work immediately. Switch the accent to a success cue with **Break** plus remaining time. Notify **Focus complete. Break started.** |
| Break completed | Notify **Break complete** and show the idle button. Another cycle needs a new action. |
| Minimized or in tray | Keep phase timing. Use generic Windows notifications with no task or journal content. Tray menu exposes **Open Frodigy** and **Exit**. |
| Wake or hibernate return | Resume the same phase with its remaining time. Update countdown and accessible state when the window is visible. |
| Exit or crash during focus | On next launch show a compact **Focus interrupted** notice and send the user to the affected record in Progress if they open it. Show last recorded partial time in Interrupted focus. |
| Exit or crash during break | Retain the completed focus and its activity count exactly once. If showing a notice, use **Focus saved. Break interrupted.** The completed activity remains in Progress. |
| Cancel active focus | Show a confirmation when ending unfinished work. Record the canceled outcome and leave completed focus unchanged. |

Announce phase changes and completion, not individual seconds. Persist the selected phase text and elapsed-time semantics when changing layouts. If Windows suppresses notices, keep the phase and relevant missed alerts available in the app.

### Journal · REQ-010

Wide and medium layouts show a date/search list beside the writing pane, roughly 4:8. Give the list at least 280 px and the editor 420 px. Use a single list or editor when those minima do not fit. Navigation within the list retains the selected date and scroll position. Show **New entry**, local search, date, and a short excerpt. The editor shows date and optional life day, title, body, and a plain-text save action with status **Unsaved**, **Saving**, **Saved locally**, or **Couldn't save**. Limit the readable prose column to approximately 70 characters per line on wide windows. Use the full editor width on narrow ones.

For a blank journal, show **Write your first entry**. If opening a different entry would discard unsaved text, offer **Save**, **Discard changes**, and **Keep editing**, with a safe default. Preserve drafts on save failure. The launch editor follows the approved plain-text workflow. The export's tag controls remain prototype references.

### Progress · REQ-008–009, REQ-011–012

Place the title and path/date controls above summary tiles. Show four tiles when each has at least 220 px, two per row at medium widths, and one per row on compact widths. Use **Today's focus**, **Completed focus**, **Tasks and milestones**, and **Active learning days** as the first set. Give Interrupted focus its own quieter summary with duration and a route to its history. The focus totals and completion counts are based on successful focus phases. A break interruption does not subtract completed work. Daily figures use local day boundaries and all historic sections use the active path and date filters.

The heatmap shows up to the most recent 52 calendar weeks with Monday-to-Sunday rows and actual month boundaries. Render the approved five bands from the design system. Future days are blank, and dates with no activity have the zero band. When the available width is smaller than the grid, open the scroll position to the most recent weeks and keep the day labels and legend reachable. Use 16 px tiles centered in 24 px targets. Arrow keys move day-by-day or week-by-week within the grid. The readout gives the full localized date and event count on hover or focus. Enter or click selects that day and filters history. Provide a date control and visible readout for the same operation without using the grid.

Below it, put the weekly focus trend and chronological accomplishment history in a 7:5 split at wide widths, stacked in that order otherwise. Show dates, durations, and counts as labels or in the readout. Distinguish canceled, interrupted, and completed work in records. Preserve the active filter when opening an accomplishment. An empty period keeps the filters and shows **No activity in this period** with an action to reset filters. Exclude invented counts and static prototype dates.

### Settings · REQ-001–002, REQ-008, REQ-013–019

Keep Settings within the global shell. Its left section index is secondary navigation visible only in Settings. At wide widths, use an approximate 3:9 split and keep the index at 200–288 px. At medium and compact widths use a horizontal section menu or a compact **Jump to section** control. Section order is **Personalization**, **Focus Sessions**, **Windows Integration**, **Data Management**, **Keyboard Shortcuts**, and **About Frodigy**. Group Focus and Windows Integration into adjacent cards only when both have at least 320 px. Use stacked labeled fields when columns get tight.

| Section | Content and feedback |
| --- | --- |
| Personalization | Preferred name and optional date of birth. Show a validation message for invalid or future dates, preview the accessible life-day label when present, and allow saving an empty profile. Display the default appearance through the normal UI theme. |
| Focus Sessions | Editable focus and break minutes with units and positive-length validation. Confirm the saved defaults. Changes apply to the next cycle. |
| Windows Integration | Show launch window mode (**True full screen** default vs **Maximized window** showing taskbar), launch at Windows sign-in, close to system tray, and reminder/notification controls. Give clear inline status when Windows denies a registration or notifications are disabled. |
| Data Management | Show private storage and the agent workspace separately, with named Open Folder actions and copyable local paths. Provide **Allow external agent access** off by default, concise scope and privacy text, and **Open agent instructions**. Show **Create backup** and **Restore backup** with visible progress and persistent errors. |
| Keyboard Shortcuts | Display the exact in-app command names and key labels from the shortcut table. The palette and settings index remain keyboard-accessible. |
| About Frodigy | Use the mark, app name, tagline, and real packaged version. Keep prototype publisher, build, and update-check data out of the release interface. |

When enabling external access, explain that authorized local tools can edit supported productivity records and that private journal content is excluded from the supported API. Confirm the setting after it is saved. For stale or rejected edits, preserve the user's form draft and provide **Reload record** and a way to review their input. For restore, choose the file, show compatibility and scope, describe the data replacement and pre-restore backup, and use **Restore backup** with **Cancel** as the safe default. Keep status visible during the operation. A successful restore shows what was restored and that external access is disabled. A failed or incompatible restore explains whether the original was retained or recovery was used.

## Shared states and Flutter handoff

Use the [design system](design-system.md) across the native Flutter controls. A theme supplies colors and text styles, with semantic roles for instances that are not covered by Material defaults. Use the same visual treatment for buttons, list rows, forms, dialogs, charts, and status. Draw the shared mark and activity graphics with Flutter primitives or local assets. Use native-like focus traversal, IME-friendly fields, and a modal scope that prevents keyboard focus from moving behind it. Make focus rings visible when scrolled into view. Honor Windows text scaling, Narrator labels, and reduced motion. Keep color and layout behavior testable without an internet connection.

| State | Expected treatment |
| --- | --- |
| First run and loading | Open Overview promptly. Show a useful static loading state only where data is pending. Seed the one default path from the approved requirements. |
| Empty and filtered empty | Say what is empty and provide the applicable action. Keep filters visible and show a clear-filters action where it helps. |
| Saving and busy | Preserve content and selection. Mark the affected action busy, prevent duplicate submission, and acknowledge success after persistence. |
| Failed save and validation | Keep the input. Name the affected field or action, state the reason, and offer retry when applicable. |
| Disabled and unavailable | Keep labels legible. Explain the missing prerequisite where it matters, such as a disabled Windows notification permission. |
| Recovery and conflicts | Use inline results for stale edits or unavailable reminders and a persistent progress/result panel for backup restore. Keep completed focus visible when only the break was interrupted. |

The exports include example profile data, counts, journal text, and records. Use those as design and QA fixtures. The shipped first-run view reads the real profile and starts with empty work lists. Theme alternatives, journal tags, and update checking remain prototype references.

## Asset manifest

| Asset | Value and intended use | Readiness |
| --- | --- | --- |
| Overview | [PNG](designAssetsStich/overview.png) · [HTML](designAssetsStich/overview.html) | Verified 1280 × 1024 pair. Reference for shared shell, greeting, and daily workflow. |
| Learning Paths | [PNG](designAssetsStich/learningpath.png) · [HTML](designAssetsStich/learningpath.html) | Verified 1280 × 1024 pair. Path selector, progress, and goal groups. |
| Tasks | [PNG](designAssetsStich/tasks.png) · [HTML](designAssetsStich/tasks.html) | Verified 1280 × 1024 pair. Filters, task list, and details. |
| Journal | [PNG](designAssetsStich/journal.png) · [HTML](designAssetsStich/journal.html) | Verified 1280 × 1024 pair. Editor, date list, and writing density. |
| Progress | [PNG](designAssetsStich/progress.png) · [HTML](designAssetsStich/progress.html) | Verified 1280 × 1024 pair. Summary, timeline, and chart patterns. |
| Settings | [PNG](designAssetsStich/settings.png) · [HTML](designAssetsStich/settings.html) | Verified 1280 × 1024 pair. Section layout, data management, and settings density. |
| Frodigy mark and wordmark | The mark is an identical 24 × 24 vector in all six HTML headers, and the wordmark is set in Space Grotesk. Geometry is specified in the design system. | Source present in the supplied export. Owner review of the release mark is part of design approval. |
| Windows taskbar and tray icon | Build a multi-size icon from the supplied mark for the runner and tray, including small 16, 20, 24, and 32 px frames and larger 48 and 256 px frames. Test the small glyphs at fractional Windows scaling. | [Scaffold ICO](windows/runner/resources/app_icon.ico) exists. Branded ICO is a Developer packaging task following approval of the mark. |
| Typefaces and Material Symbols | Space Grotesk 600, Geist 400/500, Space Mono 400/700, and Material Symbols Outlined. Used icon subset and source licenses are in the design system. | HTML font declarations and upstream source licenses verified. Bundled files and license notices are pending Developer setup. |

The supplied PNGs are review artifacts. Build layouts from the design tokens and Flutter controls. Keep design references out of the release bundle. No photography is required.

## Related patterns reviewed

The supplied screens are the source of the product's visual identity. These references informed familiar interactions, as reviewed on 2026-12-22.

- Microsoft To Do's My Day presents a day's work as a dedicated list. Frodigy uses its own daily commitments and pending task groups. [My Day](https://support.microsoft.com/en-gb/todo/my-day-and-suggestions)
- Todoist exposes task capture through a shortcut and a focused input. Frodigy adopts the title-first flow with optional details. [Quick Add](https://www.todoist.com/help/todoist/features/use-task-quick-add-in-todoist-va4Lhpzz)
- TickTick documents task context near focus and habit features. Frodigy uses one global timer and attaches context only when provided. [TickTick features](https://ticktick.com/features)
- Obsidian's Daily Notes makes dated reflection directly accessible. Frodigy uses a dated list and a plain-text editor. [Daily Notes](https://obsidian.md/help/plugins/daily-notes)
- GitHub's contribution graph defines which events count. Frodigy pairs its own five-band legend with a date and exact-count readout. [GitHub contributions reference](https://docs.github.com/en/account-and-profile/reference/profile-contributions-reference)

## Design acceptance

| Requirements | Review walkthrough |
| --- | --- |
| REQ-001–002 | Review the six surfaces against the PNG hierarchy and the exact design tokens. Resize from compact to wide and back at 100%, 125%, and 150% Windows scaling. Check a narrow snapped window, 1366 × 768, and 1920 × 1080. Navigate using only keyboard and Narrator. Verify focus, overflow, visible primary actions, and a clear return path from Settings and dialogs. |
| REQ-003–007 | Create and rename a path, review three goal groups, add a checkpoint, and create a task with a subtask. Check empty, selected, completed, overdue, and validation states. Resize while editing to verify the draft and selection survive. Cancel and then confirm task deletion by keyboard, and verify focus lands on an available task or the list heading. |
| REQ-008–009, REQ-013–015 | Start from Tasks and close to tray. Check Windows and in-app feedback for focus and break. After sleep, verify the phase resumes with the remaining time. Exit during focus and check Interrupted focus. Exit during the next break and verify the finished work is counted once. Check sign-in presentation, contrast and reduced-motion settings, and that the hidden window has no visual animation loop. |
| REQ-010–012 | Save and retrieve a journal entry, change a path filter, and inspect a heatmap day with keyboard and pointer. Verify completed focus, interrupted focus, and no-activity labels. Confirm a completed focus phase appears before its break ends. |
| REQ-016–019 | Enable external access in Settings, inspect the scope and agent folder links, and exercise a refresh or conflict. Create a backup, then walk through confirmation and an incompatible or failed restore. Verify state remains readable with error recovery available and that private records stay local. |

The representative journey starts in Overview, captures a task by keyboard, opens the task, starts focus, and closes to the tray. The focus-end alert arrives and the completed time appears in Progress. If the app exits during the break, the focus entry and heatmap event remain. If a journal save fails after reopening, the editor retains the draft and offers retry. The visual references, token matches, and interaction walkthrough were checked at design time. Windows resizing, Narrator, motion, notifications, and performance require a built app for verification.
