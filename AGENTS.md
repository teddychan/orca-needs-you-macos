# Agent notes for Orca Needs You

This repository is public. Keep it free of anything private: no real bot names, computer names,
item text, email addresses or home paths, in code, tests, fixtures, commits or pull requests.
Test fixtures use made-up bots ("Ada - Builder") and Macs ("Workshop Mini").

## Build and test

- `swift test` runs every test headless.
- `bash scripts/run.sh <commit-count> <commit-date>` builds, installs and launches the Debug app
  (`Orca Needs You Debug`, `com.dragonapp.orca-needs-you.debug`). Never change that id: the
  notification permission is tied to it.
- `bash scripts/run.sh --build-only <new-export-dir> <commit-count> <commit-date>` builds and signs
  the same Debug app into that folder, with a zip, and installs and launches nothing.

## Design

- One seam: `OrcaSource.fetchAll()`. Behaviour tests drive `NeedsYouStore` and `Notifier` through
  a fake source and an injected clock and check what a person would see (count, order, bell
  state, which notifications fire). Parser tests read recorded Orca output in
  `Tests/NeedsYouCoreTests/Fixtures`.
- `NeedsYouCore` has no AppKit. The app target only shows the store's state.
- The app reads only. It never answers, snoozes or changes an item.
- Every visible string goes through `Sources/OrcaNeedsYou/Resources/en.lproj/Localizable.strings`
  with `L("app.…")` keys. English only for now.
- DragonKit owns the lifecycle menu, the Settings shell and the shared panes; follow its
  `CONFORMANCE.md` (`.dragon-conformance.json` declares this app).
