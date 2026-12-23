Version: 0.2
Last updated: 2026-12-22T15:14:45+05:45

# Frodigy Design System

**Status** — Approved implementation baseline  
**Approval** — The owner directed use of this design system and approved basic task deletion on 2026-12-22.  
**Companion** — [Frodigy interface specification v0.2](design.md)  
**Source** — Six matching Stitch configurations and six rendered PNGs in [designAssetsStich](designAssetsStich/).

This specification defines the default graphite and sky-blue theme. The HTML gives the authored token values. The PNGs give the rendered hierarchy and density. Flutter-specific adjustments are identified below. Use one set of semantic roles for the app, with all dimensions in logical pixels and text sizes subject to the user's text scale.

## Brand and icons

Use **Frodigy** as the product name and **Prodigy Level of Productivity** as the tagline. Set the wordmark in Space Grotesk 600 at 16/22. Use the tagline once in Overview or About where it provides context.

The six HTML files have the same first inline SVG. Its 24 × 24 viewbox contains a rounded square at (2, 2), 20 × 20, radius 5 and stroke 2. The stroke path runs from (8, 16) to (8, 8) to (16, 8), with a width of 2 and round caps and joins. The filled dot has center (14.5, 14.5) and radius 2. Draw the mark with `primary` on the default dark shell at 24 × 24. For a small tray raster, leave clear space and inspect the mark at actual size. The exact vector is present inline in the export. The release icon work and approval are described in the asset manifest. [Overview source](designAssetsStich/overview.html)

Use Material Symbols Outlined, fill 0, weight 400, grade 0, and optical size 20 for compact interface glyphs. Use 18 logical pixels for shell destinations, 16 for inline metadata and buttons, and 20 for section leaders or prominent empty states. Give icon-only actions a tooltip and an accessible name. Bundle a licensed subset or equivalent local glyph assets in the build. [Google Material Symbols guide and license](https://developers.google.com/fonts/docs/material_symbols)

| Area | Symbols |
| --- | --- |
| Navigation | Overview `dashboard`, Learning Paths `route`, Tasks `check_circle`, Journal `menu_book`, Progress `insights`, Settings `settings` |
| Shell actions | `search`, `add`, `timer`, `more_horiz`, `arrow_back`, `close` |
| Common actions and states | `play_arrow`, `edit`, `delete`, `calendar_today`, `repeat`, `flag`, `bolt`, `check`, `check_circle`, `warning`, `notifications_active`, `filter_list` |
| Settings and data | `person`, `desktop_windows`, `database`, `folder_open`, `backup`, `restore`, `keyboard`, `info` |

## Palette

| Role | Value | Use |
| --- | --- | --- |
| `canvas` | `#101319` | Window background and space between sections |
| `panel` | `#191C22` | Header and card surface |
| `row` | `#1D2026` | Rows, metric tiles, and inset groups |
| `raised` | `#272A31` | Active navigation, selected row, secondary button, and menu surface |
| `raisedHover` | `#32353C` | Neutral button hover, pressed row and scrollbar thumb |
| `surfaceBright` | `#363940` | Neutral hover emphasis when a raised surface needs it |
| `input` | `#0B0E14` | Text fields, search, and unchecked control fill |
| `text` | `#E1E2EB` | Main content and headings |
| `textMuted` | `#C1C7D3` | Supporting text, field labels, and completed labels |
| `textQuiet` | `#8B919D` | Tertiary metadata on canvas or panel |
| `divider` | `#414751` | Decorative rule, card outline, and passive separators |
| `controlBorder` | `#8B919D` | Checkbox and editable control boundary when needed for identification |
| `primary` | `#A4C9FF` | Key actions, links, selected values, and focus indicators |
| `onPrimary` | `#00315D` | Text/icons on primary fill |
| `primaryContainer` | `#60A5FA` | Supporting accent and chart fill |
| `onPrimaryContainer` | `#003A6B` | Text/icons on primary container |
| `success` | `#45DFA4` | Completed work, success messages, and daily progress bars |
| `onSuccess` | `#003825` | Check/icons on success fill |
| `warning` | `#FABD34` | Due soon, interrupted state, and warnings |
| `onWarning` | `#412D00` | Text/icons on warning fill |
| `danger` | `#FFB4AB` | Overdue, validation errors, and destructive confirmation |
| `onDanger` | `#690005` | Text/icons on danger fill |
| `dangerContainer` | `#93000A` | Error callout background with `#FFDAD6` text |
| `scrim` | `#000000` at 56% | Modal backdrop, Flutter adaptation |

The Stitch files also declare a light palette and Settings previews two dark variants. The first-release palette is the default dark theme. The Windows contrast theme is an accessibility mode. The prototype variants below have partial overrides from Settings. Theme options require a complete token set and their own validation before they appear as selectable settings. [Settings source](designAssetsStich/settings.html)

| Prototype override | Midnight Charcoal | OLED Pure Black |
| --- | --- | --- |
| Canvas, input | `#0B0E14`, `#080A0F` | `#000000`, `#000000` |
| Panel, row, raised | `#131822`, `#18202E`, `#1F293B` | `#070A09`, `#0D1311`, `#131C18` |
| Divider, main text, muted text | `#283548`, `#F1F5F9`, `#CBD5E1` | `#1F2D27`, `#F8FAFC`, `#CBD5E1` |
| Accent text, filled action, on filled action | `#38BDF8`, `#3B82F6`, `#FFFFFF` | `#34D399`, `#10B981`, `#022C22` |

Midnight's prototype white-on-blue button measures 3.68:1 at its normal label size. Use the default button palette for the first release.

| Progress heatmap role | Value | Meaning |
| --- | --- | --- |
| `heatmapSurface` | `#0D1117` | Grid background |
| `heatmapBorder` | `#30363D` | Grid and legend section boundary |
| `heatmapLabel` | `#8B949E` | Weekday and month labels on the grid |
| `heatmap0` | `#161B22` | 0 events |
| `heatmap1` | `#0E4429` | 1 event |
| `heatmap2` | `#006D32` | 2–3 events |
| `heatmap3` | `#26A641` | 4–6 events |
| `heatmap4` | `#39D353` | 7 or more events |

### Contrast and state colors

Calculated sRGB contrast on solid colors is 13.23:1 for `text` and 10.06:1 for `textMuted` on `panel`, 7.75:1 for `onPrimary` on `primary`, and 9.59:1 or more for success, warning, and danger text on `row`. The `divider` is 1.82:1 on `panel`. Use it for decorative edges. The `controlBorder` is 5.39:1 on `panel` and 6.10:1 on `input`. Reserve `textQuiet` for canvas or panel where it passes 4.5:1. Use `textMuted` on raised surfaces where quieter text may fall below that threshold. [W3C contrast and non-text contrast criteria](https://www.w3.org/WAI/WCAG22/quickref/#contrast-minimum)

Use `#B7D4FF` for primary hover and `#91B7EF` for pressed primary while keeping `onPrimary` unchanged. These Flutter adaptations keep text contrast above 6.3:1. A focused interactive control uses a 2 px outer `primary` ring with a 2 px gap of the surrounding base surface. The gap keeps the ring distinct around filled primary controls and selected rows.

Use icon and text together for overdue, completed, error, and interrupted states. Render the heatmap's date and count in its reachable readout and day selector. Low-intensity fills intentionally carry visual texture and have limited contrast against the grid. Use a visible focus ring and a selected outline, and make the same day and count available without distinguishing green shades.

## Typography

The three families and listed base scales are identical across the six HTML configurations. Ship fonts as local app assets with their license notices. Use Segoe UI for missing proportional glyphs and Consolas for missing monospaced glyphs, followed by the platform text fallback. Keep typed text selectable in journal and technical paths. Font binaries were referenced by the export and are not present in the supplied directory. [Space Grotesk license](https://github.com/google/fonts/blob/main/ofl/spacegrotesk/OFL.txt) · [Geist license](https://github.com/vercel/geist-font/blob/main/OFL.txt) · [Space Mono license](https://github.com/google/fonts/blob/main/ofl/spacemono/OFL.txt)

| Style | Family | Size / line | Weight | Tracking | Use |
| --- | --- | --- | --- | --- | --- |
| Display | Space Grotesk | 36 / 42 | 600 | −0.50 | Overview greeting on wide and medium layouts |
| Display compact | Space Grotesk | 28 / 34 | 600 | −0.25 | Overview greeting when compact |
| Heading large | Space Grotesk | 28 / 34 | 600 | −0.30 | Page title and journal entry title |
| Heading medium | Space Grotesk | 20 / 26 | 600 | −0.20 | Section title or dialog heading |
| Heading small | Space Grotesk | 16 / 22 | 600 | −0.10 | Card title, wordmark, Settings subsection |
| Item title | Space Grotesk | 14 / 20 | 600 | 0 | Goal, selected task, or entry preview title |
| Body large | Geist | 15 / 22 | 400 | 0 | Longer prose |
| Journal prose | Geist | 15 / 24 | 400 | 0 | Writing area adaptation of the export's relaxed line height |
| Body | Geist | 13.5 / 20 | 400 | 0 | Task text, forms, standard paragraphs |
| Body small | Geist | 12 / 17 | 400 | +0.10 | Supporting detail and descriptions |
| Label large | Geist | 13 / 18 | 500 | 0 | Primary navigation labels |
| Label | Geist | 12 / 16 | 500 | +0.10 | Buttons, fields, filters |
| Label small | Geist | 12 / 14 | 500 | +0.20 | Badges and supporting control labels |
| Monospace metric | Space Mono | 28 / 34 | 700 | −0.30 | Large Progress totals, adapted to the actual bundled weight |
| Monospace large | Space Mono | 20 / 26 | 700 | −0.20 | Life-day number and Overview metrics |
| Monospace small | Space Mono | 12 / 16 | 400 | 0 | Timers, dates, counts, shortcut keys, and paths |

Translate the target line height to Flutter as line height divided by size. Text grows with the system scale, then wraps and expands its container. Avoid fixed single-line heights for prose or user-entered content. Ellipsize only preview text and any long path label with a way to see or copy the full value. Keep numbers present beside any status-only bar.

## Spacing and surfaces

| Token | Value | Use |
| --- | --- | --- |
| `space2` | 2 | Icon and text fine alignment or line padding |
| `space4` | 4 | Closely paired labels and compact inner gap |
| `space8` | 8 | Rows, inline control groups, icon/text gap |
| `space12` | 12 | Compact padding and stacked field groups |
| `space16` | 16 | Standard panel padding and grid gap |
| `space24` | 24 | Page gutter on wide layouts and major section spacing |
| `space32` | 32 | Larger separations before content blocks |
| `radius2` | 2 | Heatmap square corners |
| `radius4` | 4 | Checkbox, keycap, small thumbnail |
| `radius8` | 8 | Button, input, list row |
| `radius12` | 12 | Panel, menu, used dialog corners |
| `radius16` | 16 | Large standalone overlay where a softer edge is intended |
| `radiusPill` | Half the chip height | Filter chips and progress bars |
| `stroke` | 1 | Normal outline or divider |
| `focusStroke` | 2 | Keyboard focus outline |

The prototypes use 24 px page margins, 16 px grids, 4 and 8 px inline gaps, a 56 px shell, and a 1400 px outer content cap. Flutter retains these baselines, lets header rows grow with text, and uses 16 px page gutters at compact widths. Default panels have a 1 px `divider`, `panel` fill, and no elevation. Rows use `row` without nested card outlines unless selected or interactive. For a floating overlay, use `raised` or `panel` with a 1 px edge and black shadow at 32% with 16 px blur and 6 px vertical offset. Use full-width internal dividers inside a panel sparingly.

## Components and states

Minimum dimensions describe hit areas and can grow with content. Use 32 px minimum for toolbar actions, 36 px minimum for normal buttons and fields, 40 px minimum for primary list rows, and 28 px for filter chips. The compact export often draws smaller chrome inside these larger hit areas.

| Component | Default geometry and colors | State rules |
| --- | --- | --- |
| Primary button | 36 px minimum, 12 px horizontal padding, 8 px corner, `primary` fill and `onPrimary` content | Hover and pressed colors above, visible keyboard ring, stable size with progress indicator |
| Secondary button and icon button | `raised` or `row`, `text`, 8 px corner, 1 px edge or surface contrast | Hover `raisedHover`, pressed `surfaceBright`, selected `primary` text and outline |
| Destructive confirmation | Primary button dimensions with `danger` and `onDanger`. The delete icon starts in the neutral icon-button style. | Hover the icon with `danger` and show the accessible label. Keep the confirmation label explicit and focus Cancel on open. |
| Navigation destination | 32 px hit area, 18 px icon, Label large. Active chip uses `raised` and `primary`. | Selected route is announced. Hover and focus are visually distinct from route selection. |
| Input and dropdown | 36 px minimum, 12 px horizontal padding, 8 px corner, `input`, persistent label and `textMuted` placeholder | Hover strengthens outline, focus ring always visible, invalid uses `danger` with inline cause and correction. Read-only paths retain selection and copy. |
| Checkbox | 16 px square, 4 px corner in a larger row target, `controlBorder` unchecked | Checked uses `success` and `onSuccess`. Accompany completion with check and status text. Use strikethrough as supplementary emphasis on rows. |
| Toggle | 36 × 20 track, 14 px thumb, with 32 px minimum row target | Off uses `raised` with a `controlBorder` outline. On uses `primary` and an `onPrimary` thumb. Show the saved setting and state text where consequences matter. |
| Filter and badge | 28 px min interactive pill, 8–12 px horizontal padding, `raised` fill | Selected filter has `primary` fill and `onPrimary` label. Passive context uses `textMuted`. Warning and error badges add text and icon. |
| Task, goal, or entry row | 40 px minimum, 8 px internal padding, 8 px radius, `row` fill | Hover uses `raised`. Selected uses `raised` with a 1 px `primary` edge. Keyboard focus has a separate ring. Let rows grow to keep the status readable. |
| Linear progress | 6 px compact or 8 px emphasis, `raisedHover` track, pill ends | Use `success` for daily completion and `primary` for path progress. Pair with numerator/denominator or percentage. Empty progress displays its own label. |
| Metric tile | 12–16 px padding, 8 or 12 px radius, `row` or `panel` | Label → value → optional detail. Long values wrap without truncating. Reserve accent for focus or status. |
| Dialog and command palette | 12 px corner, 16–24 px padding, max width 520 for forms or 560 for palette, capped by available width | Keep heading and actions visible. Scroll inner content if needed. Restore focus on close, and keep error details where retry is possible. |
| Toast or inline notice | 8 px radius, 8–12 px padding, icon and message on `raised` | Confirmation toast lasts about 3 seconds and does not take focus. Errors requiring action persist inline until resolved or dismissed. |
| Chart and heatmap cell | Use `primaryContainer` or `primary` for bars and `success` for the current day. Heatmap tiles are 16 px in a 24 px target. | Use dates and numeric values on focus, hover, or a paired readout. Selection has both a visible edge and an exposed selected state. |

For disabled actions, keep the label legible in `textMuted`, remove hover and pressed changes, and give the user the reason where it affects the next action. In busy states, retain the initiated action's label and indicate progress. Provide a static status under reduced motion. Preserve unsaved text on failure. Prefer a persistent inline message and a retry when a save, authorization change, or restore cannot be completed.

Use the exported 100 ms ease-out for color state changes, 200 ms entry with curve (0.2, 0, 0, 1), and 150 ms exit with curve (0.3, 0, 1, 1). Prefer short fades for surfaces and keep keyboard focus immediate. When reduced motion is requested, switch directly. In Windows contrast mode, honor the contrast palette, preserve borders and focus rings, and keep chart readouts usable with text and outlines. Verify those behaviors with the packaged Windows app. [Windows keyboard interactions](https://learn.microsoft.com/en-us/windows/apps/develop/input/keyboard-interactions) · [Flutter keyboard focus](https://docs.flutter.dev/ui/interactivity/focus)
