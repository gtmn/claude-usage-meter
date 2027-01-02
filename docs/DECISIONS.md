# Design decisions

Why the app works the way it does. `README.md` and `docs/GUIDE.md` say *what* it does; this file keeps the reasons and the
options that were ruled out, so they aren't tried again.

## Claude Code's login

- **Read the token through `/usr/bin/security`, not `SecItemCopyMatching`.** Claude Code writes the Keychain
  item with the `security` CLI, so reads through the same tool need no dialog. Direct reads prompted after
  every rebuild and every token refresh. Touch ID ("biometric proxy") can't replace that dialog.
- **Never refresh the OAuth token.** That would rotate Claude Code's refresh token and sign Claude Code out.
- **When the token has expired, run `claude mcp list`** (no model call, costs nothing), at most every 30
  minutes, from an empty folder. Ruled out: `claude auth status` (only reports the expiry, doesn't renew) and
  `claude -p` (renews, but costs usage).
- **Signing in again happens in Terminal, started by a click** (2026-11-25, [SIGN-IN-AGAIN.md](SIGN-IN-AGAIN.md)).
  Once the nudge runs and the login doesn't come back, the popup offers **Sign in…**, which opens a
  `.command` file running `claude auth login`; the app then watches the Keychain item's expiry. Ruled out:
  running `claude auth login` in the background (it can fall back to asking for a pasted code, which a
  background process can't get, and the app would be driving a sign-in it can't see) and signing in
  without a click (it would open browser tabs unasked). Copy-the-command only is the fallback when
  Terminal can't be opened. The menu bar item fades while signed out, since its numbers are getting old.
  Tried for real on 2026-11-25 (worked; the refresh token lasts about four weeks). A long-lived
  `claude setup-token` token was ruled out on 2026-11-26: the usage endpoint answers 403 to it.
- **A notification when signed out** (2026-11-26), "Notify when signed out", on by default: the faded item
  is easy to miss, and nothing else gets the login back. Once per sign-out (saved, so restarts don't repeat
  it; switching the setting on while signed out doesn't send it late), only once the nudge has failed
  (`signedOut`), never for a fetch that merely failed. Its Sign in… button runs the popup's Sign in….
  Clicking the notification itself does nothing more: a `MenuBarExtra` has no way to open its popup from
  code. Permission is asked when the first one is due, not at launch, so nobody who is never signed out is
  asked. Checked with `--test-notification`: an ad-hoc signed copy can post them.
- **Old numbers show in the menu bar** (2026-11-25): signed out, or more than 15 minutes old with the
  latest fetch since then failed (three missed 5-minute fetches; after waking, the wake fetch comes
  first). The item fades and its fills turn grey: old numbers have no pace worth colouring. Dots has no fill
  to grey, so a red dot takes the place of its pace dots, the only thing at full strength. Off, with no
  graphic, is only greyed out (a dot there would add a graphic Off is meant to be without). The fade alone
  was easy to miss: on 2026-11-25 the bar sat at 13:17 numbers for ten hours after Claude Code's refresh
  token ran out (`loginEnded: time_limit`, well before the 7 Dec it was expected).
- **Status line as the fallback source.** Claude Code passes `rate_limits` to status-line commands, so the
  script works without the token. It only runs where Claude Code runs status lines: in our checks the
  terminal, not the desktop app's Code tab.
- **The status line warns by tokens in context, not by % of the window** (2026-12-01). Most of a
  session's cost is re-reading a large context, so what matters is the absolute size: yellow from 200k
  (`/compact` or a fresh session at the next break), red from 90% of the auto-compact window. With a 1M
  window a percentage warns far too late: claude-powerline's default critical colour at 80% is 800k, and
  ccstatusline has no warning colours. Both were looked at (both MIT) and their ideas re-implemented,
  no code copied: tokens = input + both cache halves (no output), the bar against the auto-compact window
  where one is set (ccstatusline's "usable" %), and the size after `/compact` from the transcript's
  `compact_boundary.postTokens` while Claude Code passes `current_usage: null`. Left out: cache hit rate
  and miss widgets, a cache countdown (it only moves with `refreshInterval`; a plain `cache cold` says what
  costs money), compaction counts, git and themes. The 5h/7d colours go by the number now, not the
  projection, which stays in the app. Plain bash 3.2 and the system `jq`, four `jq` runs per redraw.
- **Claude's daily spend endpoint is not used.** `claude.ai/api/organizations/{org}/usage/spend` rejects OAuth
  tokens and sits behind Cloudflare's bot check. Don't try to get around the bot check.

## Budget and projections

- **The budget resets at 00:00 UTC on the 1st**, as in Claude's own UI (which computes it in the browser). A
  drop within 20 minutes of that time is remembered as confirmation and removes "(assumed)".
- **Early projections use last period's pace** until 15% of the period has passed, then the current pace.
  A period counts once a quarter of it is recorded (the pace is usage over the time covered); if the last
  one has less, the most recent earlier period in the history stands in, named "an earlier week's".
  Not from Claude Code's logs: they cover one Mac, at list prices, without claude.ai, and can't be scaled
  without real totals.
- **An early burst isn't "too early"** (2026-11-19): with no earlier period (the 5 h session), the first 15%
  holds projections back only while usage is at most 15%. Past that it's ahead of an even pace for the
  whole first 15%, which isn't noise, so it projects at usage ÷ the first 15% (the slowest it can be going:
  warns without overstating) and the pace colours apply. 58% twenty minutes in: runs out in about 30
  minutes, where the rate so far would say 15.
- **One forecast, formatted everywhere** (2026-12-24). `UsageWindow.forecast` (UsageReader.swift, since the CLI is
  built without the other files) says where a limit is heading, as a state: full, too early, runs out at,
  lasts at, … The popup, the menu bar item, the charts, the colours and the CLI repeated the "can we project
  yet" check, and the popup read the outlook's English back, so they disagreed. Settled with it:
  - **Full means full everywhere:** a session or week from 99.5%, where it shows as 100%; a $ limit once the
    money is gone or Claude says so, as $1,992 of $2,000 isn't used up (red from 99.5% all the same). Nothing is
    projected past a full limit: the chart drew on above it.
  - **Extra usage at $0 shows its forecast**, as weeks and budgets with an earlier pace do: the popup warned
    while the bar stayed grey.
  - **A projection is never below what's used,** also in the popup and the charts, not only the item.
  - **When at risk** takes old saved numbers at the pace up to their fetch time, like the rest.

## Menu bar

- **Extra usage as a dot alone** (2026-12-24), for a quieter menu bar. Dot with no Value and no
  projection was greyed out, as it would be for the 5h/7d item, where nothing to click could be left; beside that item
  an extra dot that isn't there hides nothing. It has no `$` and no When ahead, whatever those are set to. In Alerts
  there's no dot until yellow; in Mono it's in the text colour, as it's all there is; with old numbers it's grey.
  The 5h/7d item keeps its rules: without text, use Bars, Circle or Gauge. Tried and taken out the same day: the `$`
  inside the ring (a third choice in Labels); it wasn't liked.
- **At 100% the time to the reset takes the projection's column** (2026-12-24). A full limit has no projection,
  but the other limit's (`→70%`) kept the column open, so `100%` and `3h 5m to reset` stood apart with a hole
  between them. Now `100% ↻3h 5m` over `67% →70%`: → is where a limit is heading, ↻ when it starts over. The
  column is left-aligned while a ↻ is in it, so both marks follow the numbers. 63 pt narrower with both limits
  shown. Ruled out: the words in that column (the hole comes back once the week runs out too, as its
  `1.5d left` moves right), a clock time (`↻14:30`; every other time in the item is a duration) and the time
  instead of `100%`. With Projection or Number off there's no hole, so the words stay.
- **Extra usage in the menu bar: When used by default, Used or Left** (2026-12-02). Extra usage stays at
  $0 until a session or weekly limit runs out, so an item that always shows mostly says `$ 0%`. Off ·
  When used · Always: When used shows it from the first cent this month to the monthly reset, not only
  while a limit is at 100% (when it's actually being spent): the money already spent stays spent this
  month, and an item coming and going with every session reset would be noise. A setting saved before
  (on or off) keeps its meaning (on is Always); never set, it's When used. Left counts down from the
  monthly limit (`$37 left`, `→$10 left`), like the chart's Left but its own setting (the menu bar's
  settings are in the settings, the chart's in its View menu). The fill shows what's left, like a
  battery; the colour still follows what's used, as for every limit, so a nearly empty bar is red.
- **Both projections in Day, Week and Month** (2026-12-05). Each view drew one dashed projection (Day
  the session's, Week the week's, Month extra usage's), so whether the other limit runs out meant
  switching views. Now the others are drawn beside it in their own colour, each as its own series
  (sharing one, Charts joined them into one line). The hover still follows the view's own. In Week
  the session's projection is minutes wide, so instead of a line its end label carries it: `5h 57% → 65%`
  (to 5, as its own label); Day keeps the line too.
- **Extra usage customised by Value, Indicator and Projection** (2026-12-05). Counts, Number and Also
  show (Left, Limit or Projection, one of them) made combinations impossible (a fraction with its
  projection) or turned a look into "Custom" after one change. Now: Value (Used, Left, Used · left,
  Left · used, Fraction, None: the text), Indicator (any), Projection (On or Off, beside any value) and
  Labels. Saved in the same keys (Counts, Number, Also show), Projection on its own
  (`menuBarExtraProjectionOn`, Also show's "on" moved there once). Settings no look makes are named
  by what they are ("Fraction · Bar · projection"). Counts left the popup: Value says which comes
  first, and the chart follows it.
- **Extra usage: a fraction, its own Labels, one meaning for the projection** (2026-12-05). ● and ○ for
  spent and left needed learning, and Harvey balls filled to each share read the wrong way round once
  more is spent than left. A fraction says both at once: spent over the limit, `$12` over `$50` with a
  hairline (Also show: Limit, the Fraction look; in % the share alone, since 24% over 100% says
  nothing), right-aligned like the 5h/7d numbers (2026-12-05). Pairs such as `$12 used` / `$37 left` stay
  left-aligned, so the `$` signs line up. The extra item has its own Labels (Words or Off): it followed the 5h/7d item's, so a look
  without labels there took its words too. Its projection is always what's spent by the reset, or
  when it runs out ("out 16 Dec"): with Counts Left it read "→$5 left" under "$35 left", which looked
  like a contradiction.
- **Looks pick from pictures; ● and ○ without labels** (2026-12-05) — the symbols were replaced the same day (above). A macOS menu shows names but not
  reliably pictures, so the look list is a popover of rows, each drawn with the user's numbers. New
  looks: Projection + alert dot (Number off, Projection on, Dots, Alerts: the only look that sets
  Colours, since its dot needs Alerts), and Used · left / Left · used, which set Counts (what comes
  first). With two values both carry their word ("$12 used", "$38 left"); with Labels off a symbol
  instead, ● spent (filled, like the spent part of a ring) and ○ left, one character as the projection's
  arrow is. A projection keeps its word ("→$10 left").
- **The version in the ⋯ menu and at the bottom of the settings** (2026-12-26). It only showed in the
  update check's answer, which sat in the settings' last row while the check itself is in the ⋯ menu: with
  the settings closed, nobody saw the answer. Now both places name the version, with the answer after it.
- **One row per menu bar item: preview, look menu, Customise…** (2026-12-05). The grid of look tiles
  showed every look all the time, though one is picked once and then mostly looked at. Now each item
  is one row: how it looks now, a menu of the looks (each drawn with the user's numbers) and
  Customise… (a popover with every switch). The groups are a row or two each, so they no longer
  fold. The app's own switches (update check, signed-out notice, open at login) moved to a ⋯ menu in
  the header: set once, they took two rows for good.
- **Settings start with looks, the switches under Customise** (2026-12-05). About 20 switches built a
  tiny menu bar item without showing it; tidying them (aligned widths, a "More" fold) still left the
  user to imagine the result. Now each menu bar group starts with previews drawn with the user's own
  numbers (`MenuBarImage.item`, as in the menu bar): one click sets Indicator, Number, Projection and
  Labels (Usage) or Show, Indicator, Number and Also show (Extra usage). The switches stay under
  Customise…, in a popover per group (folded in place they still made the popup grow and shrink); a combination no look makes shows as a Custom tile with the user's own item.
  Extra usage's Counts and Unit became one setting for its item and its chart (they could disagree:
  Left in the menu bar, Used in the chart, or an Amount item beside a % chart); on the first start of
  0.2.5 the menu bar's choices win (`ExtraPreset.migrate`). Only a chosen Number counts (2026-12-24): a
  fresh install's saved default (%) used to turn its own chart to % too. Until a unit is picked, the item
  is in %, its own chart in $, and the Unit switch shows the item's. The chart keeps room for end labels only
  when a line ends in its last 20%: mid-week the labels sit inside, and the room was an uneven margin
  (no room at all since 2026-12-10, see "The chart's plot runs to the right edge" under Popup).
- **Used up: out, `$0` or `$–`** (2026-12-10), a switch in the extra usage item's Customise. "out" stays
  the default, so nothing changes for settings never touched. In % both other choices show the number
  itself (100%, or 0% left). `$0` reads as "nothing left" also with Value Used, where the amount used
  isn't zero. First tied to Labels Off (`$–` there, the same day): a switch of its own lets words and
  the used-up text be chosen apart. A budget's own item always says "out".
- **Extra usage in menu bar: Also show, not only Projection** (2026-12-04). The second value after its
  number was the projection or nothing, so used and left couldn't show together. Also show: Off, Left
  (Used when Counts is Left) or Projection, one value in the projection's place, saved under the
  projection's key (`menuBarExtraProjection`: "off", "other", "on"), so a saved Projection On stays.
  One value, not several: a third would make the item too wide beside the 5h/7d one.
- **Extra usage projected from the hours at 100%** (2026-12-04). An even pace over the month made a
  burst look like a steady rate: a sum spent on two days with the week full projected to several times
  that for the month, and the early-burst rule (more than 15% used in the first 15%) made it worse. Extra usage
  only grows while a limit is at 100%, so it's projected from that: what an hour at 100% cost (its
  rises at a full limit over the hours at 100% since it was first recorded, last 4 weeks) times the
  hours at 100% ahead (the session or the week from its projected run-out to its reset, then after the
  week's reset the share of time a limit was at 100% in the last 4 weeks). A share of time rather than
  full weeks, because weeks don't always last 7 days (a free reset, a plan change). Hours count as
  recorded (a point's span is at most 30 minutes), in the rate and the share alike, so a Mac that was
  asleep counts the same in both. Nothing spent at 100% yet: no projection, and the outlook says why.
  Open: whether an hour over the session costs the same as one over the week; one rate for both.
- **Settings named by where they act; chart choices in the settings, not the View menu** (2026-12-04).
  The groups are Usage in menu bar, Extra usage in menu bar and Bars and graphs in popup ("item"
  didn't say where). Extra usage's chart choices (Own chart or In limits, Used or Left, % or $) moved
  from the View menu into Bars and graphs in popup, next to Fable and Time used: they're lasting
  settings like those, and two places for chart settings was one too many. The View menu is left for
  picking an account (a choice of what to look at, shown only with several accounts). The settings sit
  right under the charts, so a change still shows at once.
- **The chart hover names each line by its colour** (2026-12-04). Its rows ("7d 20%", "Fable 12%")
  were plain white: which line each meant was a guess. Each row now starts with a short stroke in its
  line's colour, as in the legend, and the hovered points get a ring in the background colour, so they
  stand out where lines cross.
- **Extra usage item: When at risk, and "out"** (2026-12-04). A fourth Show choice for those who want the
  `$` item only as a warning: while it's projected to run out before the monthly reset, or once it has.
  When used stays the default (see below). Used up, the number reads `out` in red (any Show choice, and
  a $ budget too): `100%` or `$50` doesn't say that work has stopped. No `+N` beside it: nothing is
  ahead of anything any more.
- **A Bars and graphs group in the settings** (2026-12-04). Settings for the popup's bars and charts
  sit together under the menu bar ones: Fable and Time used under each bar, which was among the app's
  checkboxes at the bottom. The extra usage chart choices stay in the View menu, so nothing is set in
  two places. Fable: Always, When used (the default) or Off, for its bar and its line together: an
  unused Fable week is a 0% bar and a flat line that only take room. The line follows the period shown,
  so an earlier week where Fable was used still has it.
- **The Fable setting also without a 7 d week** (2026-12-05). It was left out there, as if Fable were
  the week itself; but on a seat with a session and Fable, an unused Fable week is the same 0% bar and
  flat line. Its reset still sets the chart's week (Week, Long view) when it's hidden.
- **No focus when the popup opens** (2026-12-05). With Keyboard navigation on, AppKit gave the first
  checkbox or button focus, or the last one clicked, and drew its ring each time the popup opened. The
  popup clears the first responder when it becomes key; Tab still works from there. Turning focus rings
  off altogether (`focusEffectDisabled`) was ruled out: keyboard users would lose them.
- **Settings groups fold on their own, and scroll when too tall** (2026-12-04). With three groups the
  settings filled most of a laptop screen. All open by default, each folds by hand (remembered; a
  folded one sums itself up on its heading line), and when the whole popup would be taller than the
  screen the settings scroll, at least 160 pt of them showing. Tried first: one group open at a time
  (it hid settings that would have fitted) and folding groups by themselves when too tall (more code,
  and groups closing on their own surprise). A Settings window (⌘,) was ruled out: a menu bar app's
  window can open behind others, and the settings would leave the popup, where each change shows at
  once in the bars and charts above.
- **A full limit says whether extra usage carries on** (2026-12-04). At 100% the limit alone read as
  "blocked" while extra usage was paying for the work. The response says nothing like "in use now",
  so it's read from the history: in use once its amount rose since the limit filled (the start of the
  latest run of full points). Whether it's turned on comes from `spend.enabled`, else
  `extra_usage.is_enabled`, and is saved with the last numbers; `balance` still isn't. The popup only,
  not the CLI: `claude-usage` is built without the history (here and in the tap's formula).
- **The extra usage item has its own settings** (2026-12-02). It's its own item with its own `$`, but it
  took the limits' Indicator, Number and Projection: Number Off for 5h/7d also hid its amount, and its
  "Extra as" saved into the budget's Number (`menuBarBudgetAs`). Now an Extra usage item group:
  Show, Indicator (Same by default, or its own), Number (%, Amount, Off), Counts, Projection, When ahead
  and Pace tick, saved apart (`menuBarExtraStyle`, `menuBarExtraNumber`, `menuBarExtraProjection`,
  `menuBarExtraAhead`, `menuBarExtraPace`; the last two from 0.2.2). Colours and Labels stay shared:
  those are how the menu bar looks as a whole, two palettes side by side would read as two apps, and the
  `$` label is only worth turning off together with 5h and 7d. When ahead and its pace tick measure
  against spending the monthly limit evenly over the month; extra usage only grows once a limit runs
  out, so it's mostly far below that, then jumps (said in its help). Labels and Pace tick stay checkboxes:
  Apple's HIG (Toggles, macOS) prefers a checkbox for a single on/off setting and says not to swap
  existing checkboxes for switches. The first start of each version copies what it followed (Number,
  Extra as, Projection in 0.2.1; When ahead, pace tick in 0.2.2), so nothing changes on the update. Dot or Off with no number and no projection would be an
  empty item: greyed out in the settings, and left out if the limits' Indicator changes under Same.

- **The README is short** (2026-11-24): what the app does, the menu bar at real size, install, how it works in
  three sentences, and the project layout. Every feature and setting is in `docs/GUIDE.md`, building and
  releasing in `docs/DEVELOPMENT.md`: the full text was over 4,000 words before anyone saw how to install it.
  The menu bar previews are two sheets (2026-11-26), Pro/Max and Enterprise: one row per setting, named
  as in the popup, with the item at real size on a dark menu bar (like the popups); Labels off has two rows
  (Bar, Dot), enough to show it, not a column for every row. They replaced 18 separate strips in six tables, which said less (a name under
  each image, no combinations) and took more room. Dark only: light added nothing. The Dot + Alerts rows
  say why no dot shows while nothing is projected to run out, with samples where it appears (`over`: the
  budget; `runout`: the session, with the week on track), and old numbers (offline, rate-limited, signed
  out) have rows of their own. Each note wraps under its caption, clear of the items. The separate
  real-size strip with a clock (`.bar.png`) went with them.
- **No Labels setting and no `$` label on a $ budget.** There's only one bar, so a label tells nothing apart,
  and the amount (`$306`) carries its own `$`.
- **The Projection setting is text only, rounded to 5% and not capped** (2026-11-24): the bars
  stay on current usage (the colours follow the projection, below). `→140%` says it runs out, as When ahead says in time. Just Off and On: On puts it
  after the number, and on a second line beside a single bar or ring (one row has no room for two numbers).
  With Number off it takes the number's column, and the plain number shows until there's a projection: a
  bar with no text early in every window would look broken. (0.1.14 had Instead and Beside; both load as On.) The menu bar's amounts have no thousands separator
  (`$1990`): it only takes room, and a budget stays in four digits; the popup keeps it (`$1,990`).
- **Colours follow the projection, red once reached** (2026-11-30): green below 80% at the reset, yellow
  from 80%, orange from 90% (running out included), red at 100%, on the Projection setting's rounded figure,
  so a `→80%` is never green. Was ClaudeUsageBar's pace rule (yellow ahead of pace, orange 15+ points ahead
  or 90% used) plus Claude's own `severity`: a budget at 76% with a day left showed orange, because Claude
  sends "warning" at a fixed share whatever the date. Claude's warning is left out now: under this rule it
  would only matter once the limit is projected to be reached, which is orange already. Ahead of pace means
  heading past 100%, so that's orange now, not yellow. Red was left out before as harsh on a thin bar; it
  only marks a reached limit, where the bar is full and the number says 100%. Orange and red use their
  dark-mode variants on every menu bar (red #FF4245: 3.4:1 on white, 6.1:1 on black, 1.5:1 on a mid-blue
  tinted bar, where its hue still stands out; green, yellow and orange are lower on light bars). The history
  graph's points where a limit ran out stay orange.
- **Indicator: Bars, Circle, Dots, Gauge or Off** (2026-11-24). Was "Style"; Off is the numbers alone (saved as
  `text`, its first name), Circle the earlier Compact (still saved as `compact`). On a $ budget the names are
  singular (Bar, Dot). Dots puts a dot before each row for its colour, since the text stays in the text
  colour; Mono has no dots, Alerts shows one only from yellow up. Without a dot the text starts at the edge: kept
  room read as a gap, and the width changes with the numbers anyway. The dot is small (4 pt stacked, 5 pt on
  one line, 2 pt gap). Gauge (saved as `icon`) is Apple's gauge symbol (also shown when there's no data),
  tinted like the worst limit, its needle at the highest use. Without numbers beside it, the gauge
  stands alone at the single-line size (labels with no value are left out); the full menu bar height looked
  too big. It isn't the Claude logo:
  it's Anthropic's mark, and a lookalike would suggest an official app; a burst of rays (`laser.burst`) came
  too close to it. With Dots or Off nothing else is sure to show, so the popup greys out combinations that would
  leave the item empty (nothing to click); settings saved before that show the plain number. The palette has
  its own row (Colours), hidden with Off. Circle's rings are 15 pt (one) and 17 pt (two nested), up from 13
  and 16, to sit level with the 14 pt gauge.
- **Sparkle taken out** (2026-11-25): the Indicator option that drew Apple's `sparkle` symbol in the pace
  colour. A saved Sparkle (`splash`) opens as Gauge, the closest look (a glyph in the pace colour).
- **A model's own weekly limit (Fable) is a third line in the week graph**, not a chart of its own: same 0-100%
  scale over the same week. Ochre, because violet merges with the blue week line for colour-blind readers.

## Popup

- **Month in the limits chart, with or without extra usage in it** (2026-12-24). It was only offered with extra usage in
  the chart, so its own chart, or its line off, took Month away from 5h, 7d and Fable. Without it the month is the
  calendar one in UTC, the same as extra usage's, with the week's projection.
- **Lines: the graph's lines, each on or off** (2026-12-24), for a graph with only what you act on. Checkboxes in Bars
  and graphs, and clicks on the legend (below). Saved as
  the hidden ones (`chartHiddenLines`), so a line added later shows. They only change the graphs: Fable's own setting
  (Always, When used, Off) still covers its bar and its line together. Other accounts' 5h and 7d lines follow them,
  their budgets don't. The week still runs from the 7 d reset while its line is off.
- **A click on the legend hides or shows a line** (2026-12-25), the same saved choice as the checkboxes, which were
  too far away for something switched while looking at the graph. Ruled out a day earlier because a hidden line needs
  a greyed-out entry to bring it back; that entry also says that a line is hidden, which nothing in the popup did. The
  last line showing can't be clicked away (the graph would go, and the legend with it); the checkboxes still can. Not
  for accounts that aren't signed in: their lines follow. Ruled out: a "Lines" menu beside the ranges (two clicks, in
  a full row) and a right-click on the graph (hard to find).
- **Extra usage in the limits chart is the % of the limit it had then** (2026-12-25). It was the recorded money over
  today's limit, as `utilization` is rounded up. After the limit went from $25 to $2, $21 was drawn at 1,059%: far
  above the popup, so in Day and Week the line seemed to be missing. The recorded % never passes 100; the line steps
  where the limit was changed. The hover's money is the recorded amount, with what was left only while the limit was
  today's. Other accounts' budgets there work the same way. Ruled out: capping today's calculation at 100%, which would
  show a limit as used up on days it wasn't.
- **The long view is always offered, and its legend switches lines** (2026-12-25). It went away with the Week line
  hidden (and Fable's unused or hidden too), though it draws one weekly line only, so there's nothing to hide in it.
  Now it's there with any weekly limit, and a click on Week or Fable in its legend draws that one instead, saved on
  its own (`chartLongLine`): the other views' lines stay as they are. No legend with one line to draw (no Fable, or
  Fable off).
- **The charts draw less, and only when they changed** (2026-12-24). The popup opened slowly, most of all with the
  chart on Month and other work on the Mac. Counted in CPU instructions, which the Mac's load doesn't change (24 days
  of history): opening with Month 563 → 317 million, any change in the model while it's open 404 → 50. The popup without
  a history takes 180 and 50.
  - A fetch starting, its time or an error drew every chart again. The charts are now compared by what they show
    (`==` in `LimitsHistoryChart` and `BudgetHistoryChart`; a new input belongs there too), and the popup's minutes
    count from when its rows first showed: from `.now`, each redraw was at another time, so never equal.
  - Lines draw without the middle of flat stretches (`ChartPoint.corners`), which is the same line with about a
    quarter of the points. Hovering still finds every point. Thinning further was left out: it would change the picture.
  - Month and the overview took gaps from their hourly points, which are often more than an hour apart, so a line
    recorded all along came out in pieces, partly faint (225 gaps for 8 real ones). They now come from all the points
    (`ChartPoint.hourly`, RecordedLine.swift, tested in `tests/history-src`).
  - Tried without much gain: `LinePlot` (macOS 15) instead of a mark per point; kept, with the marks for macOS 14.
- **A starting fetch redraws only the refresh button** (2026-12-25). Most openings start a fetch, and `isLoading` in the
  model drew and laid out the whole popup again, chart included, just as it appeared. It's now in `FetchActivity`,
  which only `RefreshButton` observes; the spinner takes the button's place at its size, so the header no longer
  shifts. Counted in the real popup, in million CPU instructions: a fetch starting 131 → 12, so opening with it
  234 → 111 (settings open 425 → 168).
  - macOS keeps the popup alive between openings: only the first after a launch builds it (about 850), later ones
    take about 100, closing 50. The counts in the entry above are for building it. Ruled out for that reason: showing
    a picture of the last graph first and the settings later, which would only help the first opening.
- **Extra usage is managed on claude.ai: the popup only links there** (2026-12-10). **Manage on web…** at the
  end of the extra usage row, and after "Extra usage is off" under a full limit (which has no row of
  its own), opens claude.ai's Settings > Usage in the browser, where it's switched on or off and its
  monthly limit set. Not for a seat's budget, which its admin sets. Ruled out: switching it or changing
  the limit from the app. Nothing documented allows it: Claude Code's `/usage-credits` (once
  `/extra-usage`) opens the same page, the Admin API is for Console and Enterprise organisations and its
  Spend Limits API is Enterprise only, and no Claude Code setting stops at a plan limit while extra
  usage is on (`DISABLE_EXTRA_USAGE_COMMAND` only hides the command). Claude Code can raise or remove
  the limit from its own prompt, so a write endpoint exists, but it's undocumented: using it would
  have the app change billing with a login that Claude Code's terms keep for Claude Code, and break
  unseen when it changes. Sources (read 2026-12-10):
  [usage credits](https://support.claude.com/en/articles/12429409-manage-usage-credits-for-paid-claude-plans),
  [costs](https://code.claude.com/docs/en/costs), [env vars](https://code.claude.com/docs/en/env-vars),
  [Admin API](https://platform.claude.com/docs/en/build-with-claude/administration-api),
  [legal and compliance](https://code.claude.com/docs/en/legal-and-compliance). The page's address
  (`UsageReader.extraSettingsURL`) is in none of them: they give the menu path only.
- **Manage in Claude…: the usage settings in the Claude desktop app, where it's installed**
  (2026-12-12); Manage on web… stays for everyone else. One link, named for where it goes. The
  app's link (`claude://claude.ai/settings/usage`, `extraSettingsAppURL`) is undocumented: read from
  the app (18.35363, whose own menu bar item opens the same path) and tried by hand. It loads the page
  afresh, so the chat or Code session open there is left. The app's own ⌘, moves inside the loaded
  page and keeps it, but only key presses from outside could reach that: ruled out, they need
  Accessibility and land on another settings page. Should a later version drop the link, the app
  comes to the front without the settings and nothing here can tell. Opened in that app by bundle
  id, not through whatever has taken the `claude:` scheme. Renders always draw Manage on web…, so
  they're the same on every Mac.
- **The chart's plot runs to the right edge** (2026-12-10). It kept 34 to 62 pt free on the right for the
  end labels ("7d 95%") whenever a line ended in the last 20% of the period, which read as a chart
  cut short, more so in a popup where the labels didn't show (seen once, not reproduced in renders:
  only a hover hides them). Now the end labels show only while the lines end mid-way, where they sit
  inside the plot; near the edge the rows above and the hover give the same numbers and the legend
  names the lines. Ruled out: the labels left of the line ends (they land on the lines).
- **Both look menus in one column** (2026-12-10): the previews of Usage in menu bar and Extra usage
  took what each row's menu name left, so they ended at different places. The menus share the wider
  name's width (up to 140 pt; a longer name keeps its own).
- **One line under each bar** (2026-12-02): the outlook where it says something, then the reset
  once ("On track for about 45% · resets 20:09", "Limit reached · resets tomorrow 04:59"). Before,
  an outlook line and a grey "Resets Thu 3 Dec, 04:59 · 62% of time used" line: a reached limit
  said its reset twice, and "Lasts until the reset —" only restated the line below it. Replaces
  "the reset time has its own line" (BACKLOG, Done): the reset is still said once, now on the same
  line; a runout keeps its wording, which names its reset already ("8 h before Saturday's reset").
  The full date is in the line's hover, the time gone in the pace tick's ("20% used, 62% of the time
  gone: under pace"; it said "62% expected by now", but there's no expected usage, only the time
  gone), and after the line with **Time used under each bar** (on by default since 2026-12-10: asked for; a
  saved choice stays, a switch never touched now shows it). A
  limit at 0% says only when it resets; one that resets within two minutes of the row above says
  "resets with the week" (Fable's week and the all-models week, 04:59 and 05:00). The CLI and the
  status line keep `outlook` and their own reset line (`popupLine` is the popup's). Amounts lose
  their cents from a $1,000 limit ("$0 of $4,000 · $4,000 left"), where they're noise.
- **A $ limit's reset between its amounts, an assumed one footnoted** (2026-12-02): "$413 used of
  $2,000 · resets 1 Jan* … $1,587 left", the outlook alone below, so a budget row has two lines,
  not three. "Resets 1 Jan (assumed)" didn't fit there: a * and a one-line footnote at the bottom,
  under "Updated …" with the other small print ("* Reset assumed: not in the usage data", the reason
  in its hover; first under the row, which took a line there), while it's assumed, nothing once
  confirmed. Time used goes between the amounts too; when both don't fit, it stays and the reset
  moves below (a runout names its reset already, marked "reset*"). `ViewThatFits` picks the first
  choice whose amounts' line fits, the line below given no width of its own (it wraps): measured
  with it, every choice was too wide. A first version measured with NSString and 20 pt to spare
  instead, which was too careful: "$0 used of $4,000 · resets 1 Jan* · 6% of time … $4,000 left"
  fits, and it put the reset below.
- **The View menu's label says only what differs from the default** (2026-12-02): `View ▾`, `View:
  Left ▾`, `View: Together · Left ▾`; the menu spells the choices out ("In the limits chart", "Left
  of the limit"). "All · Together · Left" was cryptic, and the default said nothing the legends
  don't. Replaces the label "saying what's shown" (One controls row, below).
- **The legend on one line where it fits** (2026-12-02): shorter names once it's crowded (Week,
  Session, Fable: the end labels say 7d and 5h), other accounts' budgets as "Earlier budget" (by
  account name with several; the budget's size on hover), no amounts in the names (5h and 7d
  never had theirs there; extra usage's "$50 = 100%" is in its entry's hover), no "Extra usage: none
  this week" (its row above already says $0), and the note on how a budget and extra usage differ behind an ⓘ at its end, on hover
  (it took two lines under every such chart for something read once). It wraps to a second line
  (other accounts, then the note) where it doesn't fit. Replaces the legend row per account and the
  caption under the chart (the shared $ chart, below). Renders show the ⓘ, not its text.
- **5 h limit hits in Day, Week and Month: ticks along the bottom** (2026-12-02), as in the long
  view, with a count above days with several. Orange dots at 100% crowded the week's own line there
  once the week reached its limit.
- **Ranges: Day · Week · Month · Long view** (2026-12-02; the budget's Day · Month · Per day · Long
  view): "Weeks" beside "Month" read as one more period, not the long view, and differed by plan.
  The long view's title says which ("Recent weeks", or months for a budget). Replaces Weeks /
  Months in "named by its period" (below), which still holds for Month.

## History and estimates

- **The budget graph's running total is named by its period** (2026-11-24): Month / Per day (Week for
  a weekly budget), like the limits graph's Week; the long view is "Long view" since 2026-12-02 (Popup). "Total" didn't say of what, and "This month" would be
  wrong after stepping back to an earlier month with ‹.

- **History is kept without a time limit** (2026-11-19), so past weeks and months can be looked back at.
  Points older than 60 days are thinned to one per window per hour, keeping each hour's highest point so a
  period's peak before its reset survives. About 2 MB a year; it was 40 days before.
- **A Day view for Pro/Max** (2026-11-25): one calendar day (local, 00:00 to 24:00), where a week's scale
  squeezes a session into a sliver. The session is the point there: its resets are dashed lines (a recorded
  drop, or the current session's start from its reset time), and the dashed projection is the session's,
  not the week's. Only shown within the day: a session that runs out or resets after midnight shows its
  projection from that day on. For the budget too since 2026-11-26 (below).
- **A Day view for the budget** (2026-11-26): ruled out at first (Per day already gives a bar per day, and
  spending within a day only goes up), but a bar doesn't say when in the day the money went. The line
  starts at what was already used at 00:00 (the last point before, moved there) and the scale fits the
  day, so $16 on top of $397 isn't a sliver; "+$16.20" beside the title is what the day added (after a
  reset, the new amount counts). Local days, like the Pro/Max Day view: it's the user's own day. A monthly
  reset falls inside a local day (00:00 UTC), so the line can drop there, with a dashed line. No projection
  (the budget's runs to its reset). Not for a daily budget, whose Month view is already the day.
- **Per day in local days** (2026-11-26), like Day, so a bar is that day's Day total; it was UTC days, as on
  Claude's own usage page, which no longer matches exactly. The budget resets at 00:00 UTC, so a period
  doesn't start at local midnight: it shows the local days it covers for at least half the day (in Zurich
  1 to 30 Nov; 1 Dec 00:00–01:00 still belongs to November's budget but sits in 1 Dec's bar; in New York,
  with the reset at 19:00 on the 30th, 1 to 30 Nov too), so each day is in one period. A day across a reset
  counts both sides, the new amount after the drop.
- **Looking back: ‹ › through periods, and a long view as one line** (2026-11-19). The long view is the weekly
  % (or the budget's money) as one line over 8 weeks (6 months), a dashed rule at each reset and the value
  each period reached labelled before it, orange where it ran out. Tried first as one bar per period at its
  peak; a line reads better, and with the resets marked the sawtooth (climb, drop at the reset) is the
  point rather than noise. Drawn from one point per hour (the highest). Periods are reset to reset, stepped
  back from the current reset (calendar months in UTC for the budget). Only recorded points count; past
  periods aren't estimated from the logs. The 5 h session's line is left out (it resets too often to say
  much there); its limit hits are shown instead.
- **5 h limit hits come from the history** (2026-11-19): a session counts once from its first point at 100%
  until usage drops (the reset). Blocked time runs to that first lower point; if nothing was recorded for
  over 30 minutes before it, the reset time isn't known and the time counts "at least" to the last 100%.
- **Marks for holding back are set by hand and only record** (2026-12-31). A week can end at 99% with the limit
  having held you back for days; nothing in the numbers says so. No estimate of what would have been used
  otherwise, no effect on projections, and no reminder. Weekly limit only.
  - *Own file, `marks.json`*: they can't be recorded again, so they stay apart from the history and its
    thinning. As points in `history.json`, every reader would have to skip them; `accounts.json` is about whose
    the history is. No account in a mark: it belongs to the one signed in at its time, so Carry over and Separate
    work for marks too. A file that can't be read is never written over, and each change starts from the file.
  - *Ended by the recorded drop*, not the calculated week, so an early reset ends them too. After 7 days at the
    latest: with the Mac off across the reset, or another account signed in, there may be no drop.
  - *Neutral grey shading*, so the lines and the orange hits keep their colours. The stronger one is as strong
    as the week's blue line allows at 3:1 (measured in renders: 3.2:1 dark, 3.3:1 light).
  - *A flag at the week's row*, not the ⋯ menu, which holds what's set once. The popover opens without
    keyboard focus: with it on the first button, a stray Space would set a mark.
  - *Adding and editing take the popover over* (2027-01-01). Beside the list, the form's three kinds sat under the
    three buttons that set a mark right now, easy to mix up, and editing happened inside a scrolling list. Not a
    popover of its own: that would be the third layer, where a click outside can lose what was typed.
- **History stays 10-minute for 60 days, then hourly** (2026-11-19). Finer isn't available: the app fetches
  every 5 minutes, and more often runs into the rate limit. Keeping 10-minute points beyond 60 days would
  be about 6 MB a year instead of about 2, rewritten on every fetch, for nothing visible: the long view
  draws hourly peaks.

- **The history knows which account it's from** (2026-12-02). The usage data has no account in it, so
  the app reads who is signed in from Claude Code's `~/.claude.json` (`oauthAccount`): only the
  organisation and account IDs, kept as a 16-digit SHA-256 hash, and the organisation's name. Who was
  signed in when is a list of periods in `accounts.json`, not a field on every point: `history.json`
  keeps its format and size, and a point belongs to the period it falls in. Carrying an account over
  joins its periods to another account (a permanent move) and can be undone. History from before the
  app tracked accounts is split where the kind of plan last changed (budget only, or session and
  weekly limits), counting the fetch at the time as the latest; without a change it's the current
  account's, since a switch between two accounts of one kind can't be seen afterwards. Any session
  or week makes it a limits plan, whatever $ comes with it (corrected below).
- **Each account's charts on their own, signed-in account first** (2026-12-02). Other accounts show
  under their name as when last seen: their saved limits (keys, resets, budget size; no usage
  numbers, those are in the history) with the last recorded numbers, resets that passed moved on by
  whole periods, and no projection or log estimates. History from before accounts were tracked has
  no saved limits: its budget's size is worked out from amount ÷ share, monthly, in the signed-in
  account's currency. A switch asks once whether to carry the earlier account over (a permanent
  move) or keep it separate (switching back and forth). Log estimates only use Claude Code
  activity from while the signed-in account was signed in. Each chart keeps its own ‹ ›: a month
  and a week don't step together (the range is shared since the controls row, below; ‹ › isn't).
- **Accounts share charts by unit, a line each** (2026-12-02), not one block per account: seeing
  the old and the new account's spending side by side is the point. Budgets share a $ chart (in
  dollars, not %: $500 and $2,000 budgets give % of different limits), session and weekly limits
  a % chart (each line is % of its own limit). Never summed: two accounts' money isn't one budget.
  Per day puts the accounts' bars side by side, not stacked, for the same reason. Extra usage
  joins the $ chart only as the signed-in account's (below), named as extra usage. Budgets in different currencies
  don't share a scale. In the $ chart the signed-in account is the usual blue and others ochre
  (validated for Fable's line; no Fable line in a $ chart); in the % chart colour already means
  week, session or Fable, so other accounts are thinner (1.25 pt) at 80% opacity, which keeps blue
  at 3:1 or more in both modes (55% gave about 2:1). Other accounts' lines are never dashed (that's
  a projection here), get no end labels in the % chart (they landed on the signed-in account's),
  and are named by the legend and the hover. A long view spans every account's periods, each
  labelled from its own.
- **A seat's budget and session: ruled out, a misreading** (2026-12-02). An account read as a $
  budget with a 5-hour session got its own layouts (Together, Separate, Budget or Session; Day ·
  Month · Per day · Months in %, its session's daily highs as bars). It has a session and extra
  usage (see "Extra usage sent without utilization"), and no account with both a budget and a
  session has been seen, so the code was removed the same day. If one turns up: not the session in
  the $ chart on a second axis (where $ and % lines cross means nothing).
- **One controls row: `View ▾` and one range switch** (2026-12-02). There were
  rows of account chips, a layout choice and a range switch per chart, which got in each other's
  way. Now one small Menu (accounts with checkmarks, the extra usage choices, Carry over), its label
  saying what differs from the default (first what's shown: `View: All · Separate`; see Popup), and the range switch on the same row for every chart shown. Each chart keeps
  its ‹ › title and legend. Not one switch where the ranges don't line up (Day · Week · Weeks beside
  Day · Month · Per day · Months: a Pro/Max plan next to a budget, or extra usage under the 5h/7d
  chart): those charts keep a switch each. With one account and no extra usage there's no menu, and
  the chart looks as before. Carry over moved from a button beside a picked account into the menu:
  it's rare, and the menu lists every account it's offered for. Renders without a window
  (ImageRenderer) can't draw a Menu: they draw its label as text.
- **Extra usage in the 5h/7d chart: Together or Separate** (2026-12-02). Once the session or the
  week is pinned at 100%, work goes on paid from extra usage, which only showed in its own $ chart.
  Together draws it in the % chart as % of its monthly limit (each chart in one unit), without the $
  chart, so nothing shows twice; Separate is the default. Day and Week only: over eight weeks a
  monthly limit would need resets of its own marked. Its line is the recorded % (since 2026-12-25, below),
  and only where some was used: extra usage is spent only once a
  limit runs out, so for most of a month it's $0, and a line flat along 0% says nothing and covers
  the session's. With none in the range it's left out (the legend said "Extra usage: none this
  week" until the popup cleanup; its row above says $0); otherwise it starts at the last 0% before the spending. Its own chart does the same with a
  one-line "none this month ($50 limit)" instead of a chart at $0. Never named "Budget".
  Colour: a neutral mid grey, `#a6a6a6` in dark mode and `#8a8a8a` in light (2026-12-10: softer, asked
  for; `#6b6b6b` was still too strong in light; contrast 6.8:1 and 3.5:1 against the background, OKLab ΔE to blue / magenta / ochre 19 / 20 / 14
  and 17 / 16 / 13 for normal vision, so under the 20 kept before, nearest to Fable's ochre; the legend
  and the hover still name the line). Until then near-white (`#d9d9d9`) and near-black (`#3a3a3a`),
  ΔE 20+ from each, which read as too stark beside the coloured lines. No
  fourth hue stays apart from blue, magenta and Fable's ochre (checked with the dataviz skill's
  validator, ported to Python, OKLab ΔE: aqua and magenta 1.6 with protan/deutan simulated, violet
  and blue 1.9 to 3.5, coral and lime and ochre 2 to 4, teal and grey and magenta 6 to 8, brown and
  magenta 14.5 for normal vision, under the 15 floor; green is the "ok" colour, orange the warning
  one). The neutral is 20+ from each, for normal vision and colour-blind, in both modes. First it was
  ochre with a light fill under it to tell it from Fable; with Left the line runs near 100% and the
  fill covered most of the chart. A solid 2 pt line, so it doesn't read as the 1 pt muted reference
  rules (limit, hover); named by the legend, its end label and the hover. End labels within 12 points of each other are spread
  apart (they piled up with three or four lines).
- **Extra usage says what's left, and can count down** (2026-12-02). Extra usage has a known
  monthly limit, so its labels give both ("$12 · $38 left", hover "used … · … left"): what's left is
  what a user plans with, what's used is what's billed. A **Used · Left** choice in the View menu
  turns the line around, counting down from the limit (its projection "≈ $X left"); not two lines in
  one chart (used and left mirror each other, so the second adds nothing the labels don't say). Left
  only where a line runs up through a period (Day, Month, the limits chart's line): Per day is what
  each day spent, and Months' line would just be upside down. Not for budgets: their labels stay as
  they were (the outlook line already says when a budget runs out).
- **The limits chart's ranges: a model's week, and Month with extra usage** (2026-12-02). Without a 7 d
  limit (a session and Fable's weekly limit), Week was "the last 7 days" and Weeks missing: the week
  now follows Fable's reset, and Weeks pages Fable's weeks in its ochre. With extra usage in the chart
  (Together), Month is extra usage's month: the lines from each hour's highest point, the hits smaller,
  and extra usage's projection (none with Left, whose line runs the other way). Not Per day or Months
  there: those are money views (what each day, each month spent); in % of a monthly limit beside a
  session at 100% they'd be slivers, and two scales in one chart was ruled out. They stay on extra
  usage's own chart (Separate).
- **Extra usage in % or $, each place's own by default** (2026-12-02). In the limits chart it's in %
  (the chart's unit) and on its own chart in $, unless the View menu says otherwise. In % on its own
  chart the axis is 0–100% of the limit; in $ in the limits chart the line stays on the % scale (it
  has to share it) and only its labels and hover are money, its legend entry's hover saying "$50 = 100%" (the name said it until the popup cleanup).
  Per day stays in $: a day's spending is a sliver of a month's limit.
- **The signed-in account's extra usage beside earlier budgets: one $ chart** (2026-12-02), when it
  has a chart of its own and the budgets are in its currency: moving from a budget-only account to a
  plan with extra usage, the money before and after is in one place. The legend names each line as
  extra usage or budget, and a caption says what differs: extra usage is only what went past the
  limits, a budget is all usage, so never added up. There it's money used (Left or % would put a
  line on another scale than its neighbours'); the View menu's Used · Left and % · $ apply when the
  account is picked on its own. Other accounts' extra usage stays in their own view. With the extra
  usage in the limits chart (Together), the budgets follow it there, each as % of its own budget,
  as the session and week lines are % of theirs (so any currency): a thin line in the extra usage's
  neutral ink (both are money), named "Earlier budget" (first "… budget (% of $2,000)"; see Popup),
  the amount in the hover, and a note that a budget counts all usage (behind the legend's ⓘ). Not a $ chart of their own beside it: then the old and the
  new money were in two places. Other accounts' names get a legend row of their own (a budget's
  name doesn't fit beside four lines).
- **A 5 h limit hit's tick is as tall as it was blocked** (2026-12-02), from 3% of the chart for a
  few minutes to 20% for a whole 5-hour session, so a long block stands out; the hover gives the
  time. History older than 60 days keeps one point per hour, so its hits are mostly "at least" (the
  reset isn't seen) and their ticks shorter than they were.
- **Carrying over can be done later and undone** (2026-12-02): **Carry over** beside an account
  picked on its own, **Separate** in the settings' Accounts row. Nothing is lost either way: the
  periods stay in `accounts.json`, a carry-over is one entry. Only offered between accounts with the
  same kind of limit: carried into an account of another kind, the history would be there but not
  drawn (a budget account's charts don't show a week).
- **One account reading, always up to date** (2026-12-23). The signed-in account's numbers need three steps
  in a set order (an assumed reset confirmed, last period's pace, extra usage's forecast) and that
  account's own history. Three callers repeated the steps and one passed every account's history: with the
  old and the new account both at 100%, the popup could say "Now on extra usage" with nothing new spent.
  `AccountReading` (Accounts.swift) does it in one place, its steps private, again whenever the numbers,
  the history, the accounts or the reset seen change; before, Carry over and Separate only reached the
  projections with the next fetch. Sample renders go through it too, so their extra usage is projected
  as in the app. Only for the signed-in account: the others have no projection (above).
- **The step in the amounts at an account switch isn't spending** (2026-12-23), also with the earlier account
  carried over: two accounts' extra usage are two counters. "Now on extra usage" compares the signed-in
  account's own amounts, and the forecast's cost of an hour at 100% leaves the step out. The pace and the
  charts keep the joined history: that's what carrying over is for.
- **Extra usage sent without utilization** (2026-12-02; first read as "a budget sent only as `spend`").
  An Enterprise seat with a 5-hour session sends `extra_usage` with `is_enabled: true`, its
  `monthly_limit` and `used_credits`, but `utilization: null`, which the app skipped (only objects with
  a numeric utilization become windows). It's built from the amounts instead (share = used ÷ limit),
  under the usual `extra_usage` key, and not while `is_enabled` is false. It's extra usage, not a
  budget: billed only once the session (or week) runs out, so it stays at $0 while the session covers
  the work. So a session or week with $ is a limits plan (`PlanKind.limits`; logs that said
  `budgetSession` read as that), and only a budget alone is the account's own budget (title "Extra
  usage", after the session, no "budget runs out" outlook). A model's weekly limit can come only as a
  `limits` row (`kind: weekly_scoped`, `scope.model.display_name`: "Fable"): it becomes
  `seven_day_fable`, as a top-level object would. The windows' `utilization` is kept, not
  `utilization_precise` (`percent_precise` in the rows): the same 0–100 scale, rounded up (12.1 → 13),
  and the rounded value is the one Claude reports.

- **Unrecorded stretches are estimated from Claude Code's logs** (`~/.claude/projects/**/*.jsonl`, deduplicated
  by message id + requestId, priced at list prices), scaled to the real totals at both ends of a gap.
- **Drawing rule:** everything the app didn't record itself is drawn in grey. The hover says "no activity"
  only where the logs show none, and "(estimated)" where spending was placed. The grey is a washed-out
  slate, 3.1:1 against the background in both modes: #5c6c80 in dark mode, #8394a9 in light mode (same
  hue and chroma). Not the blue at 45% opacity, which came out darker on a dark background (1.9:1) and
  too faint on white (1.8:1). Not the blue at 75% either: that reaches 3:1 but is hard to tell from the
  solid line (1.45:1 between them); the slate differs in colour, not just brightness (OKLab ΔE 15-16).
  The gap line (a stretch with no activity, the blue at 25%, 1.4:1) stays faint on purpose: it shows
  where there is no data. A gap with the same amount on both sides stays solid: nothing happened, and
  that is known.
- **Pro/Max extra usage is recorded only, never estimated from logs.** On Pro/Max most activity is covered by
  the plan, so the logs can't tell which part was paid extra.

## Distribution

- **Homebrew builds from source:** no quarantine, no notarization needed. The version comes in through
  `USAGE_METER_VERSION`.
- **`brew services` replaces the app's Open-at-login switch** in Homebrew copies (hidden there), because the
  switch would remember the versioned Cellar folder, which changes with every upgrade.
- **GitHub releases carry pre-built universal zips**, ad-hoc signed only. Notarizing would need an Apple
  Developer ID.
- **Updates are opt-in** ("Check for updates", off by default), because the app promised to talk only to
  `api.anthropic.com`. At most one unauthenticated request a day to GitHub's latest-release API: the time
  of the last answer and the version it named are saved, so restarts (login, `brew services restart`, dev
  builds) don't ask again but still show an offer found earlier. An hourly timer and waking from sleep look
  whether the day is up, because a 24-hour `Timer` doesn't count sleep and can stretch to days on a Mac that
  sleeps at night. A failed request isn't saved, so the next hour tries again. **Check now**
  sends one right away even with the setting off, because the user asked for it, and counts as the day's check. A Homebrew copy reads the
  version from the tap's formula (through the same API), not the releases: a release goes out minutes before
  the tap is bumped, and offering it then would end in "Homebrew doesn't have it yet". Update installs
  the way the copy came: Homebrew runs `brew update` + `brew upgrade`, then `brew services restart`
  in a session of its own (`posix_spawn` with `POSIX_SPAWN_SETSID`). Not `launchctl kickstart -k`: launchd
  keeps the code signature it recorded when the job was loaded, an ad-hoc signed rebuild doesn't match it,
  and the new copy is refused (`OS_REASON_CODESIGNING`, seen on the 0.1.12 → 0.1.13 update). Only unloading
  and reloading the job records the new one. In its own session because unloading ends everything in the
  job's process group: started normally, the restart dies halfway and leaves the job unloaded (both checked
  with a throwaway launch agent). A download is checked against the release's `SHA256SUMS.txt` (catches a
  broken download, not a compromised GitHub account: the same trust as downloading by hand). Not
  Sparkle: it needs signing keys, a feed and an embedded framework, and fits badly with ad-hoc signing
  and a `swiftc`-only build. Worth revisiting with a Developer ID. When a Homebrew update fails, **Copy
  command** offers the same steps for Terminal (`UpdateCheck.brewCommand`), so nobody has to retype them
  from the error message.
- **Uninstalling is documented, not automated** (GUIDE, Uninstall): a Homebrew formula has no `zap` or
  uninstall hook (only casks do), so `brew uninstall` can't remove the history, log and settings. The
  guide lists every file the app writes instead.
- **Two taps:** the public `gtmn/tap` (repo `gtmn/homebrew-tap`, fresh history, only this app) and a private
  one. Each has its own weekly livecheck workflow (GitHub Actions, Linux).
