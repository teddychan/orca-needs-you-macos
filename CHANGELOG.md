# Changelog

## 1.0.2 (2026-12-20)

### Fixed

- The bell could say "Nothing needs you" while Orca showed something waiting. Orca also counts
  a chat that has stopped to ask you a question or for permission, and the bell now lists those
  chats too, under the bot that owns them. Open in Orca opens the chat's workspace on the Mac it
  runs on.

## 1.0.1 (2026-12-20)

### Fixed

- Open in Orca seemed to do nothing for an item on another Mac. Orca opens that item's chat in
  Orca on the Mac it lives on, because Orca on this Mac can't show another Mac's chats, and the
  menu now tells you so.
- When Open in Orca can't show a chat, the menu opens and says why: Orca's own error, no answer
  in time, or Orca not installed.

## 1.0.0 (2026-12-19)

### Added

- A bell in the menu bar that rings, turns orange and shows how many Orca items need you, from
  every bot on every Mac your Orca is linked to (1 to 9, then 9+).
- A menu listing each waiting item, oldest first, with its bot, Mac, wait, title and question,
  and an Open in Orca button that opens the item's chat in Orca.
- One notification when an item first needs you, silent from 23:30 to 11:00.
- A yellow bell and a warning when a Mac does not answer, or when Orca cannot list the other
  Macs; a crossed-out grey bell when Orca is missing or no Mac answers. A Mac that is slow to
  answer counts as not answering after 20 seconds, and the other Macs' items still show.
- Settings: launch at login, orange bell, new item banner, quiet hours, check interval, and each
  Mac with its state and item count.
