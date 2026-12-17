# Kestrel — Development Prompt Template

This is the skeleton every development prompt for Kestrel should follow. It's adapted
from a batch-prompt format used on another project, with the git workflow tightened
for this repo (public, solo-maintained, no auto-commits).

Keep this file at `docs/PROMPT_TEMPLATE.md`. Copy the JSON block below as the starting
point for every new prompt handed to Claude Code; fill in the fields, drop anything
genuinely not applicable, but keep `master_rules` intact across prompts — it doesn't
change per-feature.

---

## Template

```json
{
  "task": "feature_development",
  "prompt_id": "<milestone>.<sequence>",
  "sequence": "One line on where this sits relative to other prompts — what it depends on, what it's independent of",
  "title": "Short imperative title",
  "project": "kestrel",
  "target_version": "v0.0.0 (build N)",
  "background": "Why this prompt exists, what state the app is in before it, what problem or gap it closes. Reference the relevant section(s) of project-plan.md, SCREENS_AND_DATA.md, or DESIGN.md by name rather than restating them.",
  "master_rules": {
    "code_style": "No emojis anywhere — code, comments, commit messages, PR text, UI strings. No unnecessary comments; code should be self-documenting, only label comments where genuinely needed. SwiftUI native components only — no custom controls, no third-party UI libraries. Follow DESIGN.md for every visual decision (colour tokens, box types, typography, spacing); if DESIGN.md doesn't cover something, ask rather than inventing a pattern.",
    "hardware_safety": "Nothing is written to the bike unless the prompt names the exact characteristic and the exact payload. Never write to 5503, to the f000ffd0 / ffd1 maintenance service, to Generic Access, or to any characteristic not named in the prompt; never replay bytes that were captured or not understood; never attempt firmware, OTA, reset or pairing-reset operations. No retry loops. Reconnecting (amended for milestone 4): Kestrel may keep exactly ONE outstanding connection request to the remembered peripheral, managed by the operating system (CoreBluetooth connect without a timeout), and re-issue it only after a disconnect event and not sooner than a fixed minimum delay; it must never loop on its own, never scan in a loop and never retry a failed connect attempt in a tight cycle. If a connect call is refused immediately, if discovery or notify fails after the link is up, or if a write of the opening sequence fails, it stops and shows the failure until the owner acts; it does not retry. The opening sequence runs at most once per connection. M changes the name the cluster stores and greets the rider with; any future M write needs the exact text approved by the owner in advance and is never part of an automatic sequence. If the bike behaves unexpectedly (surprise disconnect, error on a read or write), stop, log it, and report instead of trying variations.",
    "file_management": "NEVER delete files — move to a deprecated/ folder instead if something is being replaced. Keep the Swift package structure modular (BikeProtocol, BikeKit, NavKit, App, LiveActivity, Watch as described in project-plan.md's Architecture section). No unnecessary renames of existing types, files, or functions unless the prompt specifically calls for it.",
    "terminal_safety": "Do not run destructive commands (rm -rf, git reset --hard, force pushes, database/scheme deletion, etc.). If a destructive step seems necessary, stop and ask the user to run it manually and share the output.",
    "version_management": "Version format is v0.0.0 (MAJOR.MINOR.PATCH), with the Xcode build number incrementing on every build per Apple's own CFBundleVersion mechanism. Single source of truth for the marketing version is the Xcode project's version setting; do not hardcode version strings elsewhere. Bump the version only when the prompt's on_completion block says to.",
    "mock_data_rules": "Bluetooth/bike protocol is not yet reverse-engineered. All bike data (speed, RPM, gear, connection state, handshake) comes from MockBikeService until a prompt explicitly says otherwise. Mock data should be plausible and varied enough to exercise every UI state (connected/disconnected, riding/parked, phone-mounted/not, with/without Watch heart rate, empty states) — not just one happy-path value.",
    "git_workflow_rules": {
      "commit_style": "One-line commit messages only, Conventional Commits format: 'type: short summary' (feat:, fix:, chore:, docs:, refactor:, test:, ci:). No body, no footer, no emoji.",
      "confirmation": "Claude does not run any git command that changes repo state (add, commit, push, branch, merge, tag) without showing the exact command(s) first and getting explicit approval. This means printing the literal command line(s) to run — not a description of the intended action or a suggested commit message on its own. Claude waits for an explicit yes before executing. Staging (`git add`) is included in this — nothing is assumed safe to run silently.",
      "branching": "`dev` is the primary working branch. `main` only receives merges via PR, and PRs into main are the only place auto-release tooling (once set up) will trigger from. Never push directly to main. Feature work happens on `dev` directly or on short-lived branches off `dev`, per what the prompt calls for.",
      "pr_rules": "PR titles and descriptions stay minimal — a one-line summary, no lengthy write-up, no emoji. Anything that needs explaining goes in this chat, not in PR comments or commit messages, since the repo is public and commit history/PRs are visible to anyone.",
      "ci_cd": "Until auto-builds are set up, only CI checks (build + test) run on PRs into main. No release automation yet — that comes later once the app is more stable."
    }
  },
  "requirements": [
    "Ordered, concrete list of what this prompt must produce. Reference specific screens/features from SCREENS_AND_DATA.md by name."
  ],
  "explicitly_out_of_scope": [
    "Call out adjacent work this prompt should NOT touch, especially anything belonging to a later milestone or a different prompt already in flight."
  ],
  "files_likely_involved": [
    "Approximate paths — Claude should adjust as needed, this is a hint not a contract"
  ],
  "on_completion": {
    "version_bump": "none | patch | minor | major",
    "target_version": "v0.0.0 (build N)",
    "changelog_note": "One line, same tone as commit messages",
    "run_tests": true
  }
}
```

---

## Notes on how this differs from the source format

- **Git confirmation is stricter.** The original project only had Claude ask before
  running `git commit`. Here, Claude must show the literal commands (add/commit/push,
  in order) and get a yes before running any of them — not just propose a commit
  message and assume the add/push part is fine.
- **`mock_data_rules` is new** — specific to Kestrel's current phase (UI-first,
  BLE not yet reverse-engineered). Drop this field once real `BLEBikeService` work
  starts and mock-vs-real becomes a per-prompt choice rather than the default.
- **No `version_management` importlib-style detail** — Swift/Xcode owns build
  numbers natively (`CFBundleVersion`), so there's no equivalent to reading version
  from `pyproject.toml` at runtime; the rule just says where the version lives.
- **`ci_cd` sub-field added** under `git_workflow_rules` to keep the "checks only,
  no auto-release yet" state explicit per-prompt, since that will change later and
  old prompts shouldn't silently imply it's still true.

## Where this fits in the overall flow

1. `CLAUDE.md` gets built next, from project-plan.md / SCREENS_AND_DATA.md / DESIGN.md
   — the persistent rules Claude Code reads every session.
2. A roadmap of prompts gets drafted from the Roadmap table in project-plan.md
   (milestones 1–8), broken into prompt-sized chunks.
3. Each actual prompt handed to Claude Code is an instance of the template above,
   with `master_rules` copied verbatim and everything else filled in per-feature.
