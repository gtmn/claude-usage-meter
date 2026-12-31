# Backlog

## Next

1. **Test the downloaded copy's Update** (still untested): unpack an older release zip into a scratch folder,
   open that copy, click Update, and check that it replaces itself and reopens as the new version. Also check
   whether its Open at login item still works after the swap (macOS may have recorded the old signature
   there too).
2. **Accounts, released in 0.2.0 (2026-12-02), still to try by hand.** The first fetch writes
   `accounts.json` and splits the existing history where the plan kind changed (checked read-only on a
   real history). To check with real data: the switch note's two buttons, the View menu (accounts,
   the extra usage choices, Carry over into …; renders draw only its label), Separate in the settings,
   the shared $ chart (an earlier budget beside the extra usage) in Day, Month, Per day and Months,
   extra usage Together / Separate, Used / Left and % / $, the limits chart's Month and Fable weeks,
   and the menu bar's extra usage When used / Left. Renders: `docs/DEVELOPMENT.md`. Open:
   - The session's $ cap: `five_hour` has `limit_dollars`, `used_dollars` and `remaining_dollars`, but
     they arrive as null (checked 2026-12-02, twice). The app logs their types once one of them has a
     value ("five_hour $ fields now sent: …" in `~/Library/Logs/UsageMeter.log`, never the amounts);
     then build the session row's "$… of $…" from that format.
3. **Marks for holding back, first use.** Add the marks of the week of 28 December in the app: easing off on
   Monday morning (85%, with a note that Sunday already looked tight), only sparingly from Tuesday 08:00 (98%).
   Checked so far with sample data only, and not yet by hand from the real menu bar popup.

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

- **Marks for holding back before the weekly limit** (2026-12-31): Easing off, Only sparingly and Back to normal, set
  from the flag at the week's row, shaded in the graph and summed up in a past week's hover. See DECISIONS (History
  and estimates).
- **The Update button's restart, tried for real** (2026-12-02, 0.2.0 → 0.2.1): "brew upgrade to 0.2.1
  exited with 0", then a new 0.2.1 process started by itself 14 s later as the Homebrew service;
  `brew test` passed. The log line "brew services restart exited with 0" turned out to report `date`'s
  status, not brew's (fixed in 0.2.2, which also writes its time as +01:00 like the other lines).
  Confirmed with 0.2.2 → 0.2.3 (2026-12-03): "brew upgrade to 0.2.3 exited with 0", then "brew services
  restart exited with 0" with a +01:00 time, and the new copy started by itself; `brew test` passed.

- **Chart controls redesign** (2026-12-02, accounts branch): one row with `View: All · Separate ▾`
  and the range switch; 5 h hit ticks as tall as the block; extra usage in the 5h/7d chart
  (Together) or its own, used or left, in % or $, with what's left in its labels; the signed-in
  account's extra usage beside earlier budgets in one $ chart. The seat layouts built first (a
  budget with a session) were removed once that account turned out to have extra usage. See
  DECISIONS (History and estimates).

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
