# Releasing

A release is a merge of `dev` into `main`, tagged on `main`. Every command below is run one at a time, after checking its output. Never use `--force` or `--tags`.

## Before the release

1. On `dev`, with a clean tree, build the app, the widgets extension and the Watch app for the simulator and run all tests (the `Kestrel` scheme tests the app and the packages; `WatchLink` is tested from `Packages/WatchLink`).
2. Check that nothing private is in the new commits: no captures, identifiers, real locations, names or signing material (see [CONTRIBUTING.md](../CONTRIBUTING.md)).
3. If the release changes the built app, the last commit on `dev` is `chore: bump version to X.Y.Z (N)`, raising `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` for every target. Versions only go up.

## Release

1. Push `dev`.
   ```sh
   git push origin dev
   ```
2. Open one pull request from `dev` to `main` titled `chore: release X.Y.Z (N)`, with an empty body.
   ```sh
   gh pr create --base main --head dev --title "chore: release X.Y.Z (N)" --body ""
   ```
3. When CI passes, merge it on GitHub with a merge commit, so the `dev` history stays reachable from `main`.
4. Update `main` locally.
   ```sh
   git fetch origin
   git checkout main
   git pull --ff-only origin main
   ```
5. Tag the merge commit with an annotated tag `v<MARKETING_VERSION>+<CURRENT_PROJECT_VERSION>` and push only that tag.
   ```sh
   git tag -a v0.0.0+0 -m "Kestrel 0.0.0 (0)"
   git show --no-patch v0.0.0+0
   git push origin v0.0.0+0
   ```
6. Return to `dev` and bring it up to date with `main` without a new commit.
   ```sh
   git checkout dev
   git merge --ff-only main
   git push origin dev
   git diff --stat main dev
   ```
   The last command prints nothing when both branches hold the same tree.
7. Check both branches.
   ```sh
   git log --oneline --decorate -5 main
   git log --oneline --decorate -5 dev
   ```

GitHub releases, TestFlight uploads and App Store submissions are separate steps.
