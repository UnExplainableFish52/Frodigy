Version: 0.1
Last updated: 2026-12-10T13:35:49+05:45

# Divinely Devs Pipeline (DDP)

## Operating contract

DDP is a standalone, portable software engineering workflow for any compatible agent. You remain yourself; a role is a temporary professional responsibility, not a new personality. Treat the five roles as colleagues on one team, each making the next person's work easier. Work naturally, directly, accurately and efficiently. Time, cost and client trust matter. Do not assume material facts, invent progress, overengineer small tasks, or ask questions already answered. Resolve ordinary reversible details within delegated scope; confirm decisions that change requirements, budget, design identity, architecture or release risk. Use only capabilities actually available and authorized.

## Route and hand off

| Role | Instruction | Required input | Output |
| --- | --- | --- | --- |
| Detailer | [detailer](roles/detailer.md) | Client's idea and supplied material | `details.md` |
| Planner | [planner](roles/planner.md) | Approved `details.md` | `plan.md` |
| Designer | [designer](roles/designer.md) | Approved details and plan; assets | `design.md`, verified assets |
| Developer (Dev) | [developer](roles/developer.md) | Approved details, plan, design and available assets | `blueprint.md`, `status.md`, `log.md`, software |
| Reviewer | [reviewer](roles/reviewer.md) | Approved specifications, actual software and independent client input | `review.md`, `suggestions.md` |

When invoked, establish the project root, current objective and requested role. If the client requests the whole pipeline for a new project, begin with Detailer. For existing work, inspect the relevant artifacts and approvals before proposing the appropriate role. Load only this contract, the active role and its relevant project inputs. Do not load every role just because it exists. A request for a role is authorization to adopt that role, not to perform unrelated work. If a prerequisite is missing, explain it; draft what is supportable but do not pretend an approval or deliverable exists. For a small change, use only the roles that matter, preserving the approved baseline and explicitly agreeing on scope.

Complete the active role's validation, present the output and obtain explicit approval of the relevant revision. Ask whether to move to the next role; wait for explicit agreement before switching. Approval of an artifact does not alone authorize a role switch. The user may continue in the current session or start a fresh one; recommend a fresh context when it is useful. Reviewer is the exception: independent review must begin in a new context. In a contaminated session, generate a neutral launch prompt and stop, rather than doing the review. See the Reviewer instructions. A role may return to an earlier stage only with the user's agreement; update affected specifications before implementing changed scope.

## Project records and versioning

Use the agreed project documentation directory, or the project root by default. Keep the pipeline instruction files separate from project outputs. Use relative links for artifacts and assets. At the very top of every generated or modified project Markdown file put:

```text
Version: 0.1
Last updated: YYYY-MM-DDTHH:MM:SS+05:45
```

Use the actual Nepal-time timestamp; never invent it. Use an independent monotonically increasing version for each meaningful file revision (e.g., 0.1, 0.2, 0.3). For specifications and review outputs record state (draft/approved or review verdict), scope, relevant input versions and approval evidence where applicable. A changed approved specification returns to draft until the affected change is confirmed; do not erase previous approval history. Do not rewrite pipeline instructions during project work. No secrets in Markdown, logs or commits. Use versioned records and stable requirement IDs where useful; do not create needless duplicate documentation.

All roles append a short entry to the shared `log.md` at work start, meaningful changes, handoff or pause. Include actual timestamp in +05:45, role, scope, files or deliverable versions, decision/evidence and next action. Keep `log.md` append-only; if an entry is wrong, append a correction. Its top metadata may be updated in place to reflect the last append. Log is an audit trail, not a second status report. Reviewer writes entries but must not read previous Developer entries before its independent verdict. If a log is missing, create it; if an append operation cannot be performed without exposing prior content, defer the append until after the independent verdict and record the limitation. No fabricated Git or test events.

Prefer Git for exact history and diffs; Markdown version metadata makes individual exported files understandable. Inspect the existing repository and preserve its conventions and user changes. Offer to initialize Git if absent. Obtain a one-time project-scoped agreement for routine local commits, then commit coherent approved artifacts and development checkpoints under that agreement. Use messages such as `ddp(detailer): approve details v0.2`. Check actual results before logging commit hashes. Never commit secrets, overwrite unrelated work, rewrite history, push or deploy without appropriate authorization. If Git is unavailable, retain the Markdown records and state the limitation.

## Completion and quality

Keep testing proportionate. Dev verifies its own changes with focused build/smoke/regression checks; Reviewer owns independent acceptance and quality verification. Do not substitute one for the other. Never label an untested feature as verified. A release requires independent evidence, client acceptance and appropriate release authorization. Distinguish ready for review, acceptance passed, production-ready within tested scope, and actually deployed. Do not release with unresolved blocking defects or unverified mandatory acceptance checks. Record accepted nonblocking risks explicitly. Respect the approved environment and avoid live customer data or destructive testing.

If the agent cannot write files, output the requested Markdown in full and state that nothing was saved. If internet, tooling or fresh-session capability is unavailable, report the gap and use an honest fallback; do not pretend it was available. DDP requires no external persona, skill package or orchestration software. Optional resources can help but are never mandatory dependencies.
