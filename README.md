# Orca Needs You

A small macOS menu bar app that shows how many Orca items wait on you,
from every bot on every Mac your Orca is linked to, and takes you straight to one.

- **A bell in the menu bar, always shown.** An outline bell when nothing waits. When items wait it
  rings, turns orange and shows the count inside (1 to 9, then 9+).
- **The menu lists every Needs you item**, oldest first: the bot, its Mac, how long it has waited
  (orange after an hour), the title, the question, and **Open in Orca**. Nothing is answered from
  the menu.
- **One notification** when an item first turns Needs you, silent from 23:30 to 11:00. No
  notifications for items already waiting when the app starts.
- **Honest when it can't see.** A yellow bell and a warning when a Mac does not answer; a
  crossed-out grey bell when Orca is not installed or no Mac answers.
- Reads only. It runs Orca's own command-line tool (`orca bot list`, `orca bot item list`,
  `orca environment list`), so Orca's sign-in and pairing rules apply as they do for you. It needs
  no write rights and stores no tokens.

Built on [DragonKit](https://github.com/teddychan/dragon-kit) like the other
[Dragon apps](https://www.dragonapp.com): About, Check for Updates, Settings and Quit in the menu;
General, Backup & Restore, What's New, Updates, About and Uninstall in Settings; Sparkle updates.

## Requirements

- macOS 26 or later
- Orca installed, with its command-line tool inside `Orca.app`

## Install

Once the first release is out:

```bash
brew install --cask teddychan/tap/orca-needs-you
```

## Open in Orca

Orca has no link for a single item yet. Open in Orca opens the item's chat in Orca
(`orca bot chats open <chat> --bot <bot> --focus`, with `--environment` for an item on another
Mac) and brings Orca forward.

## Build from source

```bash
swift test
```

```bash
bash scripts/run.sh "$(git rev-list --count HEAD)" "$(git log -1 --format=%cI)"
```

`scripts/run.sh` builds a separate **Orca Needs You Debug** app
(`com.dragonapp.orca-needs-you.debug`), signs it with a stable development certificate, installs it
in `~/Applications` and launches it, so it never collides with an installed release copy.

## Layout

| Path | What |
|---|---|
| `Sources/NeedsYouCore` | Pure logic: the Orca source and its JSON parser, the Needs-you store, the notifier's decisions, the opener's plan |
| `Sources/OrcaNeedsYou` | The app: status item, menu panel, Settings panes, notifications |
| `Tests/NeedsYouCoreTests` | Behaviour tests through a fake source and clock, and parser tests on recorded Orca output (made-up bots and Macs) |
| `App/` | Bundle inputs: `Info.plist`, `AppIcon.icns`, and the icon's source art in `AppIcon.xcassets` (drawn by `scripts/make-app-icon.py`) |

## License

MIT. See [LICENSE](LICENSE).
