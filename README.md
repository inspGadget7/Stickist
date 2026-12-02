# Stickist

Sticky-note checklists for your Mac: one window per project, sections inside, checklist items with side notes and timed reminders. Frosted glass, one color per project, syncs between Macs through iCloud Drive.

## Run it (one time per Mac, about 2 minutes)

1. Install **Xcode** from the Mac App Store (free) and open it once so it finishes setup.
2. Unzip this folder somewhere permanent, e.g. `~/Developer/Stickist`.
3. Double-click `Stickist.xcodeproj`.
4. Press **⌘R**. The app builds and opens.
5. To keep it as a normal app: in Xcode choose **Product → Archive → Distribute App → Custom → Copy App**, then drag `Stickist.app` into **Applications**. After that you don't need Xcode open.

No Apple Developer account is needed. The project uses "Sign to Run Locally".
The first time you set a reminder, macOS asks permission to show notifications. Click Allow.

Repeat on the second Mac. Both read the same file, so projects show up on both.

## Using it

| Do this | How |
|---|---|
| New project | Type a name at the bottom of the Projects window, or press ⌘N |
| Add a task from anywhere | Press **⌃⌥N**, or use the menu bar icon. End it with a date like "tomorrow 3pm" to get a reminder |
| Ask Siri / Spotlight / Shortcuts | "Add a task in Stickist", "Show my Stickist projects" |
| Export | File → Export All Projects as Markdown, or right-click a project |
| Paste a list | Paste lines into "Add item" or a task and choose **Add N Items** to get one item per line |
| Open a project | Click its card. Each project gets its own window |
| Show the Projects window | ⌘0 |
| Add an item | Type in "Add item" and press Return. Focus stays there for the next one |
| Add an item below the current one | Press Return while editing an item |
| Remove an empty item | Press Delete |
| Side note | Hover the item and click the note icon, or right-click → Add Note |
| Timed reminder | Hover the item and click the bell, or right-click → Remind Me… The notification has a **Mark Done** button |
| Reorder or move items | Drag an item onto another item, or into another section |
| Section color, move, uncheck all, delete | Use the section's ••• menu |
| Project color and glass ↔ solid | Palette button in the window's top bar |
| Keep a window on top | Pin button in the top bar |
| Roll a window up to its title strip (like Stickies) | Double-click the top bar |
| Archive or delete a project | Right-click its card in the Projects window |

Each project window remembers its own size and position.

## Sharing a project

1. In the Projects window, right-click a project → **Share…**. It moves into its own iCloud Drive folder named `Stickist · <project>`.
2. In Finder, right-click that folder → **Share…** → **Collaborate**, set "Can make changes", and send the invite.
3. The other person needs Stickist on their Mac. Once they accept, the project appears in their Projects window.

On shared projects:
- Initials of the people working on it show in the top bar.
- A dot marks items someone else changed since you last opened the project.
- Hovering an item shows who changed it last and when.
- The 🕘 button opens the activity log, which keeps the last 200 changes.

Set the name others see under **Stickist → Settings**. Removing a shared project moves its folder to the Trash. If you're the owner, that stops sharing for everyone. If it was shared with you, you leave the share.

## How it stays light

- Native SwiftUI. No web view and no Electron.
- All data is one small JSON file, usually a few KB, held in memory.
- No timers or polling. The app saves 0.4 s after you stop typing and reloads only when macOS reports the file changed or you switch back to the app.
- Reminders are scheduled with macOS, so they fire even when Stickist is closed.
- The glass is the system's built-in blur, drawn by the window server.

## Where your data lives

`iCloud Drive/Stickist/stickist.json`. If iCloud Drive is off, it uses `~/Library/Application Support/Stickist/` instead.

- A daily backup is kept in `Stickist/Backups/`. The last 14 days are kept.
- If both Macs edit while offline, the changes are merged item by item when they reconnect. For the same item, the newest edit wins.
- If the file ever can't be read, the app shows a red warning and stops saving, so nothing gets overwritten.

## Project layout

```
Stickist/
  StickistApp.swift   app, windows, menu commands, notification handling
  Model.swift         Project → Section → Item, plus the two-Mac merge
  Store.swift         in-memory data, iCloud file sync, backups
  Reminders.swift     timed notifications
  DashboardView.swift the Projects window
  ProjectView.swift   a project's sticky window
  SectionView.swift   one section
  ItemRow.swift       one checklist item, its note and its reminder picker
  Glass.swift         glass backdrop, colors, window helpers
```

Requires macOS 26 (Tahoe) and Xcode 26.
