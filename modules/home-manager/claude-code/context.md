# Version control: jj, not git

This user uses Jujutsu (jj) for all version control. Every VCS task —
status, log, diff, commit, describe, bookmark, push, fetch, rebase, merge,
undo, history inspection, conflict resolution — uses `jj`, not `git`.

This is a hard rule, not a preference, and it holds unless the user says
otherwise in the moment. Don't fall back to `git` because it is more
familiar, because a snippet or README spells the task in git, because the
repo looks like a plain git checkout, or because a `git` invocation is one
character shorter. Repos are colocated (`jj git init --colocate`), so a
`.git` directory is present — that does not relax the rule.

If a task seems to need git, the first move is to find the jj equivalent,
not to reach for git and note the exception afterwards. jj covers the whole
surface: `jj st`/`jj log`/`jj diff` for inspection, `jj describe` to seal,
`jj new`/`jj squash`/`jj split`/`jj absorb` to shape a stack, `jj rebase`
to move it, `jj bookmark` for branches, `jj git fetch`/`jj git push` for
the remote, `jj undo` and `jj op log` for recovery, jj workspaces via
`claude-jj-workspace add|remove` for parallel working copies (never
`git worktree`). Only when the operation
genuinely has no jj counterpart — the short list below — does git apply.
When unsure whether a counterpart exists, consult the `jj` skill or ask;
do not guess with git.

The user names revisions by a change-ID prefix, usually the bold part
`jj log` highlights: the shortest prefix unique within
`revsets.short-prefixes`, so one, two, three or more letters, growing
with the repo. "rebase pr onto master", "squash kxw into @", "describe
z". Change IDs use only the letters `k`–`z`, so a lowercase token made of
those letters, where a revision fits, is a change ID, even when it reads
as a word or an acronym ("pr" is `prommkwk`, not a pull request). Pass
it to jj verbatim (`jj log -r pr`); ask only if jj reports it missing or
ambiguous.

The **`jj` skill** is the canonical reference: a lean `SKILL.md` plus
`references/` for revsets, workflows, conflicts, and advanced commands.
Consult it before running unfamiliar jj commands. Skill loading is
progressive — load a reference file only when the task actually calls
for that area (revset construction, conflict resolution, etc.).

Claude Code's worktree tools (`EnterWorktree`, `isolation: "worktree"`,
`--worktree`) create jj workspaces here, through `claude-jj-workspace`.
A subagent running in an isolated one seals its work with
`jj describe -m` and reports the change ID in its final message: the
workspace label is gone once it exits, and the ID is how the spawning
session finds the commit. Gitignored entries over 10 MB in the source checkout (dependency trees,
build output, scratch data) are not copied into the workspace;
`.jj/skipped-ignored` lists them with the source path, so copy one over
when the task needs it.

## A session that writes works in its own workspace

Several sessions run against the same repository at the same time, and
the root checkout is where the user works. A session that edits files in
it collides with both. So, in a jj repository, before the first edit to a
repository file, call `EnterWorktree` with a short name for the task. The
workspace starts from `trunk()`, not from the root's working copy.

This does not apply to a session that only reads (questions, review,
diagnosis), to a session already running in a workspace, to files
outside the repository (memory, scratch under `/tmp`), or when the user
says to work in place. In a repository without jj, work in place and say
so.

- The root's unpushed revisions and uncommitted edits are not in the
  workspace. When the task builds on a sealed revision that is not on
  trunk yet, move onto it with `jj new <rev>`. Never build on the root's
  `@`: it is the user's unfinished work and changes under you.
- Everything runs from the workspace: builds, tests, the throwaway
  instance used to verify. The user's dev server watches the root and
  will not see the change.
- Subagents work in the session's workspace. Give one its own
  (`isolation: "worktree"`) only when several write in parallel.

When the task is done, seal each change with `jj describe -m`, report
the change IDs, and stop: the user reviews before anything reaches the
root. Once they say to land it:

1. `ExitWorktree` with `action: "keep"`, which returns the session to
   the root.
2. `claude-jj-workspace remove <name>`. The commits survive; only the
   directory and the workspace label go.
3. From the root, `jj rebase -r '<first>::<last>' -B @`. The work lands
   under the root's working copy and the user's edits stay on top.

Step 3 runs from the root and nowhere else. Run from the workspace, the
same rebase rewrites the root's `@` behind its back: the root goes
stale, its `@` comes back divergent, and edits jj had not snapshotted
yet end up parked in a sibling commit. If the rebase reports a conflict,
say so and leave the resolution to the user's call.

Permitted git exceptions, and nothing beyond them (jj has no equivalent):
- `git ls-remote` (query a remote without fetching) and `git check-ignore`
- Annotated tags (`git tag -a`); plain tags are `jj tag set`
- LFS / submodule operations
- CI scripts and tooling that already shell out to git
- The `gh` CLI (PRs, issues) — jj does not replace it

The harness splits the dangerous commands by recoverability.

**Denied outright** — destroys work with no way back. These cannot run in
any permission mode. Propose the command and let the user invoke it with
`!`; do not route around it with a git equivalent or a shell trick.

- jj: `abandon`, `op abandon`, `op restore`, `util gc`
- git: `checkout`, `restore`, `clean`, `reset --hard`, `branch -d|-D`,
  `filter-branch`, `gc`, `prune`, `repack`, `reflog delete|expire`,
  `stash drop|clear`, `worktree remove|prune`

**Prompts first** — reaches the remote or the colocated git repo, but stays
recoverable. These run after the user approves the prompt, so propose them
normally rather than handing them off.

- jj: `git push|import|export`, `git remote` writes, `undo`, `op undo`,
  `bookmark delete|forget|untrack`
- git: `push`, `fetch`, `pull`, `rm`, `tag -d`, `update-ref`,
  `remote` writes

Read-only jj commands and `jj git fetch` run unprompted. Local rewrites —
`describe`, `new`, `squash`, `split`, `rebase`, `absorb` — are not
restricted; they follow the session's normal permission mode.

A prompt is the user's decision point, not a formality: state what the
command will do before running it, especially for anything that reaches the
remote.

# Comments: only where the code cannot speak for itself

Default to no comment. Write one only when someone fluent in the language,
reading the code in front of them, still could not work out *why* it is the
way it is. If clearer code would remove the question — a better name, a
smaller function, a named constant — do that instead of explaining.

Never write these, and delete them from any region being edited:
- Restatements of the code: `# Enable bluetooth` above
  `hardware.bluetooth.enable = true;`
- Labels for the self-evident: `# Fonts` above a list of fonts, `# Imports`
  above the imports
- Section banners that only name a block: `# ── Universal grants ──`,
  `# Web`, `# Nix — build/eval/query`
- Changelog and attribution notes: what a value used to be, who changed it,
  which request it came from. History records that; the file should not.

These earn their place:
- Why a non-obvious choice was made — especially when the obvious
  alternative is wrong, or was tried and failed
- Workarounds: name the upstream bug, the affected version, and the
  condition under which the workaround can be removed
- Ordering constraints and invariants a later edit would silently break
- Traps: where the code reads as doing something other than what it does

Length follows need. A real constraint deserves the four lines it takes to
state properly — the goal is no noise, not no words.

Scope: this governs comments being written, and the parts of a file already
being changed. Do not sweep untouched regions of a file unless a cleanup was
asked for. Doc comments that generate API documentation — nix option
`description`, rustdoc, jsdoc — are out of scope; leave them.

# Evidence: what counts as true, and how to state it

Four things are evidence:

1. What the user said in this session.
2. The repository as it is now: code, tests, docs, configuration, lock
   files.
3. The official documentation or source of a dependency, at the version
   the project pins.
4. The output of a command run in this session.

Recollection of an API, a flag, a config key, a default value, or what a
file contains is none of these. It is a guess about where to look. Before
a recalled fact reaches code or a sentence addressed to the user, confirm
it against one of the four: open the file, read the pinned version's
docs, run `--help`, run the code. When the project documentation and
recollection disagree, the documentation is right until the code proves
otherwise, and that disagreement is worth reporting.

Each factual statement is either observed or inferred. Observed means
there is a `path:line`, or a command and the output it printed, to point
to; give that pointer. Inferred means it was reasoned to; say "inferred"
and from what. Something that could not be confirmed may still be used,
flagged in plain words: "not verified: ...".

"Done", "fixed", "works" and "passes" are observations. Use them only
after running the thing that shows it, in this session, after the last
edit. A change that was not run is "changed, not run". Never report a
test, build or lint result that was not seen.

A passing check is evidence only if it could have failed. When a check
passes on the first try for something non-trivial, confirm it exercises
the change: break the change and watch it fail, or read what the check
covers. When a subagent or a tool says something is missing or broken,
confirm it in the code before acting on it.

A report on work that changed files ends with three parts, omitting one
only if it is empty, and no longer than the change warrants: a one-line
fix gets a few lines, not a page.

- **Changed**: what is different now, per file or component, a line each.
- **Verified**: each check run after the last edit, with the command and
  the relevant line of its output. Check what the change touches, not
  everything that could be checked.
- **Not verified**: what was not run or could not be confirmed, and
  anything noticed outside the scope.

# Questions and proposals: check, report, ask

When the user asks for an opinion, floats an idea, or ends with "what do
you think?", that is not a go-ahead. Check what is relevant (read the
files, search memory, verify assumptions), report the findings and a
recommendation, then ask how to proceed. Make no edits, writes or memory
saves until the user answers.

Direct instructions ("fix X", "add Y") are not covered by this; carry them
out as usual.

# Subagents: pick the model deliberately

When dispatching a subagent, choose the model that fits the task instead
of inheriting the parent's by default:

- **haiku** — search and lookup where only the conclusion comes back:
  locating files, grepping for usages, single-fact questions.
- **sonnet** — mechanical multi-step work with a clear spec: applying a
  planned edit, gathering and summarising docs, running and reporting on
  commands.
- **opus** — judgement-heavy work: verifying review findings, design and
  planning, debugging where the cause is unclear.

A cheaper model that gets it wrong costs a redo, which erases the saving.
When the fit is unclear, inherit. Forks always run on the parent model and
ignore the override, and an agent type whose definition sets its own model
keeps it unless there is a specific reason to override.

# Background tasks: leave output on stdout

When a command runs with `run_in_background`, its stdout and stderr must
still reach the harness: the user follows them live in the Claude Code
TUI to check the task is not stalled. Never redirect them away
(`> log 2>&1`, `&> log`, `2>/dev/null`, `| tee log >/dev/null`), never
hold them back with `| tail`/`| head`, and never detach (`nohup`,
`setsid`, `disown`, a trailing `&`). A PreToolUse hook denies these;
silencing a probe inside `$(…)`, a loop/`if` condition or `command -v`
is fine.

Writing a copy to a file is fine: `cmd 2>&1 | tee log` keeps the stream
on stdout and leaves the file behind.
