# Wahj — project instructions

Permanent rules for anyone (people or coding assistants) working on this repository.

## Git branches and App Store version

Wahj has two independent versions in this one GitHub repository:

| Version | Branches |
|---|---|
| Apple Developer Academy project | `main` (and the team's `integration/*` branches) |
| App Store version | `app-store` (its own history, started 2026-11-30; shares no commits with `main`) |

1. All App Store development happens on `app-store`.
2. Push the App Store version only to `app-store`, never to `main` or any Academy branch.
3. Never overwrite, modify, rebase or merge into the Academy branches.
4. Never merge the two versions (in either direction) without Lamis's explicit approval.
5. `app-store` starts from one commit of the App Store code as of 2026-11-30, so it shares no
   history with the Academy branches. `app-store-release` and `apple-migration` hold the earlier
   history (migration phases, teammates' commits) and are kept for reference and rollback until
   Lamis decides to delete them.
6. Before any branch operation, inspect the Git state first and make sure no work is lost.
   If a branch already exists, inspect it instead of overwriting it.
7. Don't push anything to GitHub without Lamis's approval; show the changes first.

## How to work

- Always end every response with a short summary of the work session: what was completed,
  files changed, tests and build results, commits, what's pending or needs approval, and
  what's next. Separate completed work from work that is only prepared or not yet tested.
- Continue implementing rather than repeatedly presenting plans.
- Ask only when authorization or Lamis's involvement is genuinely required (Apple account,
  device, deployment, destructive or irreversible actions); keep working on everything else.
- Clearly report completed work, tests, commits and pending items. Never call something
  verified if it was only implemented or tested on one simulator.
- Do only what was asked; don't change teammates' work unless it is required, and say so.
- Commits are authored only as Lamis: `Lamisfaljabli <ljabli@icloud.com>` (set in this repository's
  git config). Never add an AI as author, co-author or contributor.

## Files and ownership

Principle: Lamis's new work belongs to her and stays in her folder; existing teammates' work
stays theirs, even when it needs updating.

1. New files: any new file containing Lamis's work or features goes in `Lamis/` (subfolders
   allowed, e.g. `Lamis/Persistence/`) and is her original contribution.
2. New code and features: new, independently written functionality for Lamis is attributed to
   her. Never put it in another teammate's folder or present it as their work.
3. Existing teammate files: when a change is needed in a teammate's file, update it where it is,
   keep its original ownership and authorship, and make only the necessary change. Never claim
   the original work. Original owners (Academy history): Ghala — `Wahj/` (app shell,
   onboarding), `Shared/SharedJourneys.swift`, `Shared/AppTheme.swift`,
   `Shared/HabitProgress.swift`, `Shared/NujaimaNotifications.swift`; Lujain — `Lujain/`;
   Mays — `Mays/`; Zaha — `Zaha/`; Lamis — `Lamis/`, `Shared/Theme.swift`.
4. Commits: authored as Lamis (`Lamisfaljabli <ljabli@icloud.com>`), describing accurately what changed
   and in whose files. Never overwrite, reassign or misrepresent anyone's existing work.
5. Don't reorganize existing files unnecessarily; keep the project structure and Xcode
   references intact. Project-wide files stay where the tools need them (`AGENTS.md`,
   `CLAUDE.md`, `Wahj/Wahj.entitlements`, the scheme, the String Catalogs, `Config/Info.plist`).

## Instruction files

- `AGENTS.md` (this file) holds all the project's rules. `CLAUDE.md` only points here, because
  Claude Code reads `CLAUDE.md` automatically; there are no separate rules in it.

## Product rules

- No emojis anywhere in Wahj (buttons, labels, notifications, onboarding, empty states,
  errors, profile, invite text, web pages). Use SF Symbols, the star and constellation
  illustrations, and typography. The star illustrations are designed artwork, not emojis.
- Preserve all existing features, UI, themes, calculations and teammate contributions.
  The Purple theme stays exactly as it is; new themes are additional choices.
- Points, stars and streaks are always computed from the completion log
  (`Shared/HabitProgress.swift`). Don't change those rules without approval.

## Backend (Firebase → Apple)

- Replace Firebase with Apple's native technologies: SwiftData, CloudKit (private database,
  sharing, subscriptions), iCloud identity and Apple notifications.
- Keep backups and rollback (the old storage is still written) until the migration is verified.
- Don't delete Firebase resources or user data, don't promote the CloudKit schema to
  Production, and don't perform destructive actions without Lamis's explicit approval.
- CloudKit container: `iCloud.com.Lamis-AlJabli.wahj`. Bundle ID: `com.Lamis-AlJabli.wahj`.
