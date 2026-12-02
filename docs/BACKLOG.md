# Backlog

## Next

1. **Test the Update button's restart with 0.1.14 → 0.1.15.** 0.1.12 → 0.1.13 installed fine (2026-11-21,
   "brew upgrade to 0.1.13 exited with 0") but the new copy didn't start: `launchctl kickstart` kept the old
   code signature (see DECISIONS, Distribution). Fixed with a detached `brew services restart`, which ships in
   0.1.14; the update *to* 0.1.14 still runs 0.1.13's restart, so run `brew services restart
   claude-usage-meter` after it. On the next one, check the log for "brew services restart exited with 0"
   and that the app comes back by itself.
2. **Test the downloaded copy's Update** (still untested): unpack an older release zip into a scratch folder,
   open that copy, click Update, and check that it replaces itself and reopens as the new version. Also check
   whether its Open at login item still works after the swap (macOS may have recorded the old signature
   there too).
3. **Accounts (branch `claude/subscription-account-migration-4c2f42`, not merged or released).** Run it with `MenuBar/dev.sh` first: the first fetch writes `accounts.json` and splits the
   existing history where the plan kind changed (checked read-only on a real history, 2026-12-02).
   Then check the switch note's two buttons, Carry over on a picked account, Separate in the settings, the
   All / account chips, the shared $ chart's Per day and Months views, and the Together / Separate / Budget /
   Session choice with real data. Renders: `docs/DEVELOPMENT.md` (`accounts`, `accounts=same`, `account=N`,
   `carried`, `charts=…`). Next step after that: merge (fast-forward) and release. Open:
   - The menu bar on a seat with a budget and a 5-hour session: its settings still say "Extra usage" for
     the seat's own budget (`extraUsage` is kept as it was, so the budget doesn't drop out of the menu bar).
   - Grey log estimates only fill gaps for budget-only accounts, not for a budget with a 5-hour session.
   - A session-limit cap per $ isn't known: one evening's readings put a full 5-hour session at about
     a three-figure amount of Claude Code use at list price (not in the app).

4. **Chart controls redesign (agreed 2026-12-02, not built).** On the accounts branch, after item 3's checks:
   - **Accounts and layout independent, always combined.** With All, every layout includes every account:
     Together (one % chart) also draws other accounts' budgets as % of their own budget (thinner, lighter,
     like other accounts' % lines); Separate and Budget keep the shared $ chart; Session shows other
     accounts' sessions. Picking one account shows only it, in the chosen layout.
   - **Together and Session get Day · Month · Per day · Months** for a seat (budget + 5h session), instead of
     Day/Week: Month = the budget period with the budget's % and the session sawtooth; Per day = bars side by
     side per day (share of the budget spent that day, the session's highest point that day); Months = the
     budget's % per month with each peak labelled and 5h limit hits as ticks (like Pro/Max Weeks). No Week
     for seats. In Separate both charts follow one range, so the switch shows once.
   - **One controls row** instead of three (account chips, layout switch, per-chart range switch):
     `View: All · Together ▾` on the left (a small Menu, label = current choice; sections Accounts with
     checkmarks, Charts for seats only, and Carry over…), the range switch on the right for all charts shown.
     Charts keep only their ‹ › title and legend. Exception: a Pro/Max account next to a budget account under
     All keeps a switch per chart (Day/Week/Weeks vs Day/Month/Per day/Months don't line up).
   - Files: `MenuBar/Sources/HistoryChart.swift` (`HistoryChart`, `SharedCharts`, `AccountCharts`,
     `LimitsHistoryChart`, `SeatCharts`), GUIDE and DECISIONS, renders (`live charts=…`, `accounts`,
     `accounts=same`, `account=N`) light and dark.

## Ideas (not decided)

- **The same subscription on several Macs.** Each Mac records the same account-wide curve, but only while it
  runs; merged, they'd give the whole curve. One history file per Mac in iCloud Drive (`history-<Mac>.json`:
  each Mac writes only its own, so no sync conflicts); the app reads all of them and merges by time (one point
  per window per 10 minutes, as now). Only worth it once the curve is watched on more than one Mac.
- From ClaudeUsageBar, another menu bar app: notifications, reset countdowns, service status, a global
  shortcut, and hiding the numbers while on pace (its PR #124).
- **When ahead from the projection, not 15 points ahead of pace.** Since 0.1.19 the colours follow the
  projection, but When ahead (`+14`, `2.5d left`, `2d early`) still waits until a limit is 15+ points ahead of
  pace (`PaceLead.wellAhead`, MenuBarImage.swift). A week heading to run out 2 days early gains about 5.7
  points a day, so the bar turns orange right away while the text appears only after about 2.6 days. The idea:
  show it as soon as a limit is projected to run out before the reset, with a minimum so it doesn't say "0.5h
  early" (about an hour on the week, 10 minutes on the session). Not sure it's better: early in a window the
  projection still jumps around, so the text would come and go more often, and Projection On (`→140%`)
  already says how far over it heads. Try it on a real week before deciding.
- Developer ID signing and notarization for the download (needs a paid Apple developer account).
- Bump the tap formula from the release workflow (needs a token with write access to the tap as a secret).
  It would also close the gap between a release going out and Homebrew copies hearing about it.

## Done

- **"Sign in…" tried for real** (2026-11-25): Claude Code's refresh token ran out (`loginEnded:
  time_limit`), the dev build showed it signed out, Sign in… opened `claude auth login` in Terminal and new
  numbers came two minutes later. Open: no "sign-in: login valid until" log line. A long-lived
  `claude setup-token` token was ruled out (403 from the usage endpoint). See
  [SIGN-IN-AGAIN.md](SIGN-IN-AGAIN.md).
- **Contrast of the estimated line** (2026-11-25): a washed-out slate instead of blue at 45%, 3.1:1
  against the background in both modes (was 1.9:1 dark, 1.8:1 light). The fainter gap line (0.25, 1.4:1)
  stays as it is on purpose.
- **"Sign in…" when Claude Code's login can't be renewed** (2026-11-25): opens `claude auth login` in
  Terminal and fetches as soon as the new login is there; the menu bar item fades while signed out.
- **The settings are open on first start** (closed with the gear, and remembered). A copy that never
  touched the gear also opens them once after the update, since "not set" now means open. Left that way
  on purpose (2026-11-25): no migration, it happens once and shows settings that may never have been found.
- **Last period's pace no longer names the reset date** ("At last month's pace: about $1,990 by the reset"),
  like the other outlooks: the reset time has its own line.
- **The app renews Claude Code's login** (confirmed 2026-11-17). With Claude Code and the Claude app quit
  overnight, `~/Library/Logs/UsageMeter.log` showed two renewals (16 Nov 19:31, 17 Nov 04:40), each after the
  login had expired; `claude mcp list` exited with 0 and the login was renewed for about 8 hours.
  If it ever fails: the log file is only written when the app tries a renewal, and the app's other messages
  go to the system log, which Claude sessions can't read. Run this in your own Terminal:
  `/usr/bin/log show --predicate 'process == "UsageMeter"' --last 1d`.

## Not checked yet

- Pro/Max extra usage (menu bar item and graph): checked only with sample data so far.
- Whether the desktop app's Code tab renews Claude Code's login itself (README says it doesn't seem to).
