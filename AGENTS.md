# Repository Guidelines

## Project Structure

- [DDP/DDP.md](DDP/DDP.md) defines the Divinely Devs Pipeline (DDP), including role handoffs, project records, and acceptance checks.
- `DDP/roles/` contains the five role guides. Detailer captures requirements, Planner defines the implementation approach, Designer specifies the experience and assets, Developer implements, and Reviewer verifies the result.
- When asked to use DDP, start with the pipeline contract, the active role guide, and its relevant project inputs. Keep project outputs such as `details.md`, `plan.md`, and `log.md` in the agreed project documentation directory.

## Writing and Validation

The current workspace contains Markdown documentation. Review changes in a Markdown preview and check that relative links resolve, tables render, and role names and filenames agree across the contract and affected role guides. Trace any workflow change through its handoff so the next role still has the inputs it needs. Record the checks performed when handing off a change.

Use sentence-case headings, fenced code blocks for multiline examples, and relative links for local files. Follow the existing lowercase filenames in `DDP/roles/`. For DDP project records, follow the contract's per-file versioning and use the actual Nepal-time timestamp with the `+05:45` offset.

## Commits and Pull Requests

The pipeline contract gives `ddp(detailer): approve details v0.2` as an example commit message for an approved artifact. Keep commits focused on one change or checkpoint. In a pull request, describe what changed, name the affected roles or handoffs, report validation, and link the relevant issue or approved specification when available.

## Agent Workflow

Before editing, identify the objective, the files involved, and how to verify the result. Work directly within the workspace without delegating to subagents. When app behavior needs visual confirmation, ask the user to run the app and share screenshots or feedback.
