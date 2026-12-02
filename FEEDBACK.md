# Test feedback log

Dave's observations from testing, and what was done about each.
Status: ✅ fixed in code · 🔨 in progress · 💬 needs a decision · ⏸ parked

## Waiting to be redeployed

Packaged as v1.1 on Oct 29. Moves to "Deployed and confirmed" once tested on the Mac mini:

| # | Observation | Status | Fix |
|---|---|---|---|
| 1 | A note opened by accident can't be removed | ✅ | Empty notes disappear when you click away. Esc, Delete on an empty note, a hover ⓧ and right-click → Remove note all clear one |
| 2 | No delete button for tasks | ✅ | 🗑 appears when you hover a task. Right-click → Delete also works |
| 3 | A typed task only saves after pressing Return | ✅ | It also saves when you click elsewhere in the window or switch to another window or app |
| 4 | Want more than one note per task | ✅ | Each task has a list of notes. Return adds the next one, and each note has its own ⓧ. Existing notes are migrated |
| 5 | After closing the Projects window there's no way back to it | ✅ | **Stickist menu → Show All Projects** (⌘0), the same item in the Window menu, a grid button on every project window, and a Dock-icon click when no windows are open |
| 6 | Share a project so another person can edit it, with a light "who changed what" | ✅ | Right-click a project → **Share…** moves it into an iCloud Drive folder "Stickist · Name", which you then share in Finder (Share → Collaborate). Shared projects show initials in the top bar, a 🕘 activity popover (only on shared projects, last 200 changes), the last editor on hover, and a dot on items others changed since you last opened the project. Name is set in Stickist → Settings. Removing a shared project moves its folder to the Trash |
| 7 | No way to turn a shared project back into a private one | ✅ | Right-click a shared project → **Make Private…** keeps a private copy and moves the shared folder to the Trash, which ends the share for the owner or leaves it for others |
| 9 | What if two people edit the same item while out of sync? | ✅ | Sync merges the state, not the clicks, so both checking an item leaves it checked. Items now merge field by field: if one person checks an item while the other adds a note to it, both changes are kept. Before this, the later edit replaced the whole item |

## Fixed after v1.1

| # | Observation | Status | Fix |
|---|---|---|---|
| 10 | The sharing instructions only show the first time | ✅ | A shared project's right-click menu has **Invite People…**, which opens Finder at the folder and shows the instructions again |

## v1.2 (from the strategy research)

| # | Change | Status | Notes |
|---|---|---|---|
| 11 | Pinned stickies stay on top on every desktop (Space) and beside full-screen apps | ✅ | Needs testing on the Mac: over another app's full screen may need a different window type |
| 12 | Glass goes solid when Reduce Transparency is on | ✅ | System Settings → Accessibility → Display |
| 13 | ⌃⌥N anywhere opens a floating quick-add box; menu bar icon with every project | ✅ | Menu bar icon can be hidden in Settings |
| 14 | A date at the end of a task becomes a reminder | ✅ | "tomorrow 3pm", "fri", "tonight", "in 20 min", "at 9:30". Works in Add item and quick add |
| 15 | Progress bar on each section | ✅ | |
| 16 | Markdown export | ✅ | File → Export All, or right-click a project |
| 17 | Spotlight / Shortcuts / Siri actions | ✅ | "Add a task in Stickist", "Show my Stickist projects" |

## v1.2 additions

| # | Observation | Status | Fix |
|---|---|---|---|
| 18 | Pasting a list with line breaks makes one giant item | ✅ | Paste into "Add item" or a task and Stickist asks: **Add N Items** (one per line, in order, right where you pasted) or **Keep as One Item**. Blank lines are skipped, "- ", "• ", "1. " are removed, "[x]" lines arrive checked. Large pastes go in as one change and one activity-log entry |

## Parked / needs a decision

| # | Request | Status | Notes |
|---|---|---|---|
| 8 | Shared edits arrive faster than iCloud Drive's few seconds to a minute | ⏸ | Real speed-up means switching shared projects to CloudKit push (about 1–2 s). Needs the $99/yr Apple Developer account, which also makes the app installable on other Macs without the security warning. Revisit when sharing is used regularly |

## Deployed and confirmed

_(none yet)_
