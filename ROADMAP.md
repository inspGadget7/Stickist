# Stickist roadmap

Based on the research report *Stickist winning product strategy* (Nov 2026).

**Position:** a visual project manager that feels like sticky notes on your desk. Each project is a native window that stays visible, and a small team can see the same projects.

**Rule:** no feature may make capturing or glancing at a sticky slower for the person doing the work. A project has to fit on a note.

## Weeks 1–4: validate and harden (now)

**Code**

| Item | Status |
|---|---|
| Pinned stickies stay on top across Spaces and beside full-screen apps | ✅ v1.2, needs testing on the Mac |
| Glass follows Reduce Transparency (goes solid); Glass ↔ Solid slider | ✅ v1.2 |
| Global hotkey ⌃⌥N, a floating quick-add box, and a menu bar icon | ✅ v1.2 |
| Dates typed at the end of a task ("tomorrow 3pm", "fri", "in 20 min") become reminders | ✅ v1.2 |
| Progress bar on each section | ✅ v1.2 |
| Markdown export (one project, or all) | ✅ v1.2 |
| Spotlight / Shortcuts / Siri: "Add a task in Stickist", "Show my Stickist projects" | ✅ v1.2 |
| Paste a multi-line list → one item per line | ✅ v1.2 |
| Daily automatic backups (14 days) | ✅ v1.0 |
| Crash reporting (Sentry) and opt-in, privacy-friendly analytics (TelemetryDeck) | ⏳ needs Dave's accounts |
| Signing, notarization and auto-update (Sparkle) | ⏳ needs the Apple Developer account |

**Dave**

- [ ] Recruit 30–50 Mac testers (draft post in `LAUNCH.md`)
- [ ] Track day-7 and day-30 "stickies still open"; interview people who stop
- [ ] Apple Developer account ($99/yr)
- [ ] Trademark search for "Stickist" (USPTO + EUIPO, classes 9 and 42); register the domain
- [ ] Private GitHub repo; Claude Code running on the Mac mini

## Weeks 5–8: separate the data layer, launch solo

- Move the Mac's working copy into a local SQLite database (GRDB). iCloud Drive stays the personal sync method, behind an interface Supabase can plug into later.
- Release recurring tasks, calendar view of reminders, and project widgets.
- Set up Paddle or Lemon Squeezy, then launch the personal tier: about $29–39 one-time, 14–30-day trial, capped early-bird price.
- Launch: build in public (GIFs) → waitlist and Discord → r/macapps beta → Product Hunt and Show HN on different days → pitch Mac press.

## Weeks 9–13: team layer prototype

1. Supabase schema with row-level security. First job: free read-only web share links.
2. Invites with owner/member roles only
3. Assignees and team-visible due dates
4. Comments with @mentions
5. Notification inbox plus email/push, with per-person controls
6. Activity feed (from an append-only change log)
7. Board (column) view on the web

Beta with five friendly teams of 2–5 people. Charge per seat (free up to 3, then about $6–10 per person per month) only after they keep using it for a month.

## Deliberately not building

Gantt charts, custom fields, permission matrices, guest-role complexity, time tracking, automations, reporting dashboards, deep hierarchies, an "AI-first" pitch. On-device AI (Apple Foundation Models) is fine as a quiet convenience later, e.g. "turn this pasted note into a checklist".
