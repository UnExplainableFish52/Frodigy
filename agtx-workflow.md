Version: 0.2
Last updated: 2026-12-23T08:11:48+05:45

# Run Frodigy development with AGTX

[DDP](DDP/DDP.md) governs requirements, architecture, design, implementation and acceptance. AGTX runs separate Codex sessions for approved, bounded work. The current baseline is [requirements v0.5](details.md), [plan v0.5](plan.md), [design v0.3](design.md) and [design system v0.2](design-system.md). Keep the Windows Flutter shell, shared Dart domain and SQLite code, Windows runner bridge, and companion CLI within the approved boundaries.

## Establish the Git baseline

At setup, the original WSL checkout had an unborn SHA-1 `main` and GitHub's SHA-256 `main` had a GPLv3 LICENSE-only initial commit. AGTX 1.0.7 can create an empty initial commit in an unborn repository. Use the initialized `Frodigy-work` checkout for development. If you need another checkout after the baseline is published, clone GitHub's `main` directly.

The following one-time import is for a remote that still contains only the license. Run these Bash commands in WSL. From PowerShell, first run `wsl`, then paste the block at the Linux prompt. Skip the import if the initialized `Frodigy-work` checkout already exists.

```bash
source_repo='/mnt/c/Users/unexp/Documents/codes/flutter/Frodigy'
work_repo="${source_repo}-work"
git -c init.defaultObjectFormat=sha256 clone \
  https://github.com/UnExplainableFish52/Frodigy.git "$work_repo" &&
  (set -o pipefail
   git -C "$source_repo" ls-files --cached --others --exclude-standard -z \
     -- . ':(exclude,top)setupArtex.ps1' |
     tar -C "$source_repo" --null -T - -cf - |
     tar -C "$work_repo" -xf -) &&
  cd "$work_repo" &&
  git status --short --untracked-files=all
```

After the owner reviews the import and approves the baseline, stage and inspect it. If you remove a file from the import, keep any original in the source checkout.

```bash
cd '/mnt/c/Users/unexp/Documents/codes/flutter/Frodigy-work'
git add --all
git diff --cached --stat
git -c core.whitespace=cr-at-eol diff --cached --check
git var GIT_AUTHOR_IDENT
```

The import preserves existing line endings. The whitespace check also flags existing Markdown hard breaks and a few lines in font licenses. Review that output before committing. If `git var GIT_AUTHOR_IDENT` fails, set `user.name` and `user.email` with `git config --local` in this clone. After approving the staged snapshot, record it locally. Confirm that `git status --short` is empty before starting the board.

```bash
git commit -m "chore: record Frodigy development baseline"
git status --short
git worktree list
```

## Start the board in WSL

```bash
cd '/mnt/c/Users/unexp/Documents/codes/flutter/Frodigy-work'
agtx --version
tmux -V
codex login status
git rev-parse --verify 'main^{commit}' &&
  git ls-files --error-unmatch AGENTS.md pubspec.yaml >/dev/null &&
  agtx --no-init-scripts
```

Review [.agtx/config.toml](.agtx/config.toml) before accepting AGTX's project trust prompt. The project selects `agtx-terse`, Codex for each phase, and one worktree under `.agtx/worktrees/` per active task. Keep `auto_trust = false` in `~/.config/agtx/config.toml`. Use the board interactively and leave experimental orchestration and Oneshot off. A global AGTX MCP registration is unnecessary for this workflow. [AGTX v1.0.7 documentation](https://github.com/fynnfluegge/agtx/blob/v1.0.7/README.md)

Use the existing ChatGPT sign-in. Start at two active Codex tasks. Use `agtx-terse`, short task descriptions with file references, and focused checks. Resume the same session for a task's follow-up. Open `/status` in a Codex pane or **Settings → Usage** in ChatGPT to check the shared Plus allowance. [OpenAI Codex plan guidance](https://help.openai.com/en/articles/11369540-using-codex-with-your-chatgpt-plan)

## Queue the remaining DEV-04 work

The existing implementation is already present. Start with the outstanding evidence in [status.md](status.md). Use `o` to add cards with `agtx-terse`. Use `!` in a card description to select each prerequisite card, and `Shift+D` to inspect the dependency graph.

| Card | Scope and evidence | Prerequisites |
| --- | --- | --- |
| A. Windows release packaging | Rebuild the GUI and CLI, verify bundled SQLite and the release ZIP, and record the commit and build output. The owner can close any running copy of the release binary before rebuilding. | Approved baseline |
| B. Desktop visual check preparation | Map the six Stitch references to the implemented screens and prepare expected results for each viewport. The owner confirms behavior and shares screenshots after A supplies the build. | Approved baseline |
| C. Windows focus and shell | Check launch modes, sleep/wake timing, tray Exit, and startup and idle performance on the release build with disposable data. | A |
| D. CLI and recovery | Check opted-in CLI writes with live GUI refresh and run the backup/export/restore drill on a separate disposable database. Keep this as one task because refresh, restore and locking share the Dart workspace layer. | A |
| E. Independent acceptance | Have the owner explicitly hand off to a fresh DDP Reviewer after native checks and visual evidence are available. | B, C and D |

Start A and B together. After A's build is approved, C and D can proceed with separate databases and one owner coordinating native app runs. B's screenshots require that same approved build. Leave E in Backlog as a reminder and open a fresh Codex session for the actual handoff. AGTX dependencies can unblock at Review, so the owner must confirm any required artifact or upstream merge before advancing dependent cards. A dependency reference supplies context. When a downstream patch needs upstream code, start it after the approved upstream commit is present on `main`.

Include this instruction in each worker card.

```text
Follow AGENTS.md and the applicable DDP role. Use only this task's worktree.
Report the branch, exact checks and results, and remaining owner checks.
Ask the owner before changing approved scope, architecture, or shared contracts.
Leave board transitions, merges, pushes, and releases to the owner.
```

## Approve, verify and integrate

1. Select each ready card and press `m` to move it from Backlog to Planning. Approve the plan before pressing `m` again for Running. For an evidence-only card, ask for findings and check results and keep implementation deferred pending a specific defect and approved fix. Check active isolation with `git worktree list`. Each worker owns only its assigned branch and files and leaves merges and pushes to the owner.
2. Assign shared files to one worker per wave, especially `lib/main.dart`, `lib/data/workspace.dart`, migrations and `pubspec.lock`. The owner serializes updates to the DDP records, collecting evidence and focused checks from the task branches. Architecture, schema or external API changes and approved scope or design changes go back through the relevant DDP role for owner approval.
3. Run Flutter validation from Windows PowerShell in each affected worktree. Use a separate disposable database for each native run. For release tasks, use the existing packaging script after dependencies resolve. Ask the owner to confirm visual and native behavior. [Windows run instructions](README.md)

   ```powershell
   $flutter = 'C:\dev\flutter\bin\flutter.bat'
   & $flutter pub get
   & $flutter analyze --no-pub
   & $flutter test --no-pub
   & $flutter run -d windows "--dart-define=FRODIGY_DEV_WORKSPACE=$PWD\.dart_tool\agtx-smoke\frodigy.sqlite"
   ```

4. Inspect the branch diff (`d` on the board), tests, and check results. Recheck the diff after any conflict resolution. AGTX Review does branch-level self-review. DDP acceptance starts with a fresh Codex context and a neutral handoff under [the Reviewer guide](DDP/roles/reviewer.md), with Dev's status and log withheld until the independent verdict.
5. The owner alone integrates approved changes. From a clean base checkout, substitute the branch shown by `git worktree list`. For a remote integration, use an owner-approved PR. Place a card in Done after any required merge or evidence export because AGTX can clean up its worktree and session.

   ```bash
   task_branch='agtx/replace-with-task-branch'
   git log --oneline "main..$task_branch"
   git diff --stat "main...$task_branch"
   git merge --no-ff "$task_branch"
   ```

## Environment evidence

- WSL 2, AGTX 1.0.7, tmux 3.8, Git 2.53.0 and Codex CLI 0.171.0 with ChatGPT authentication were detected. `gh` was absent and is optional for this workflow.
- Windows Flutter 3.41.9 and Dart 3.11.5 were verified through PowerShell. `flutter doctor -v` detected Visual Studio Build Tools 2026 for Windows development. The Windows SDK's Bash launcher fails directly in WSL. [The existing development status](status.md) records earlier app test and build evidence.
- A disposable SHA-256 clone verified the baseline import and separation of two Git worktrees. The AGTX board opened and exited normally. The AGTX server loaded the project configuration and verified the five-card dependency graph in a temporary board database. A separate tmux session also started successfully. Verification ended before starting Frodigy workers.
