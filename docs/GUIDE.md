# Usage Meter guide

Everything the [README](../README.md) leaves out: what each part of the popup and the menu bar shows,
the settings, how the app gets its data, installing, and the command-line reader.

## What it shows

- **Menu bar**, with one of these indicators, switched under **Indicator** in the popup's settings (the gear button):
  - **Bars** (default): two mini bars, `5h` and `7d`, with percentages (or just one of them,
    see [Settings](#settings)), or a single `$` bar on an Enterprise/Team seat.
  - **Circle**: rings with their percentages beside them: the week outside and the 5h
    session inside (the week follows the weekly limit with the most urgent colour), or one budget
    ring on an Enterprise/Team seat.
  - **Dots**: no bars, just the numbers, each after a small dot in its colour.
  - **Gauge**: a gauge before the numbers, in the most urgent limit's colour, its
    needle at the highest use.
  - **Off**: just the numbers, no graphic and no colour.

  All but Off use the same colours, from where each limit lands at its reset (the
  **Projection** figure, rounded to 5%): green below 80%, yellow from 80%, orange from 90%
  (running out before the reset included), and red once a limit is reached. Early in a window,
  before there's a projection, it stays plain. Claude's own warning doesn't change the colour: it
  comes at a fixed share of the limit, also with the period nearly over. Switch **Colour** to
  **Mono** for bars or rings in the menu bar's text colour, like the numbers, or to **Alerts** for
  the text colour while green and the colour from yellow up. On a $ budget,
  the number can be the share used (`21%`) or the money spent so far (`$306`). The popup's settings
  turn on or off the `5h`/`7d` **labels**, the **number**, a **pace tick** where usage
  would be if spread evenly over the window, and, once a limit is 15+ points ahead, the points
  ahead of pace (`+24`: % used minus % of the window's time gone), the time left until it runs out
  at that pace (`1.5d left`), or how long before the reset that is (`3d early`). Times are rounded: half days from a day on (`1.5d`),
  whole hours below, and minutes under an hour for the 5h session only.
- **Popup**, per limit:
  - usage bar with a pace marker (how much of the window has passed; hover for both numbers, *20% used, 62% of the time gone:
    under pace*)
  - for the $ budget: the amount used, the budget and what's left, with the reset between them where it
    fits, e.g. *$12.40 used of $50.00 · resets 1 Jan … $37.60 left*; without cents from a $1,000 limit
    (*$413 used of $2,000 · resets 1 Jan … $1,587 left*). With **Time used** on, *· 6% of time* goes
    there too; if both don't fit, the time stays and the reset moves to the line below. An assumed reset
    is marked *resets 1 Jan\**, with a footnote at the bottom under *Updated …*: *\* Reset assumed: not in
    the usage data* (hover for why), both gone once the real date is known.
  - one line: the outlook where it says something, and the reset once, e.g. *On track for about
    45% · resets 20:09*, *Limit reached · resets tomorrow 04:59*, *Runs out Saturday morning, 8 h
    before Saturday's reset*, or only *Resets 20:09* (at 0%). A limit that resets with the one above
    says so (*resets with the week*: Fable's week and the all-models week). Hover for the full date.
    After it, where the pace tick is (*· 62% of time*); **Time used under each bar** in the settings turns that off.
- **The budget's reset date** isn't part of the usage data. The app takes the real one from
  the [status-line snapshot](#optional-claude-code-status-line) when you've set that up (Claude Code
  passes it as `rate_limits.spend_limit`, along with the period: monthly, weekly or daily).
  Without it, the app assumes 00:00 UTC on the 1st of each month and marks the date with \* and a footnote,
  until it sees a reset happen: the amount falling between two fetches within 20 minutes of
  00:00 UTC on the 1st confirms the date. A fall at any other time brings the \* back.
- **Pro/Max with extra usage turned on:** the same $ amounts appear as an *Extra usage*
  row below the 5h and 7d limits, with its own graph under the 5h/7d one (recorded only:
  Claude Code's logs can't tell which activity was paid extra). Its labels say what's left of the
  monthly limit too ("$12 · $38 left"; the hover "used $12.40 · $37.60 left"). Three settings
  for it: **Extra usage** under **Bars and graphs in popup**, **Counts** and **Unit** under **Extra
  usage** (shared with its menu bar item):
  - **Extra usage: In limits** (Together) makes it a neutral line (light grey in dark mode, dark grey in light) in the
    5h/7d chart, in % of its monthly limit, so work that goes on while the session or the week is
    flat at 100% shows as money being spent. The long view leaves it out. The line starts
    where the spending did; with none in the day or week shown, it's left out (its row above says $0). After a change of the limit, earlier days keep
    their % of the limit they had. **Own chart** (Separate, the default) keeps its own graph; a day
    or month with none says "Extra usage: none this month ($50 limit)" instead of a flat line at $0.
  - **Counts: Left** counts it down from the limit instead of up from $0
    (labels "$38 left · $12 used", the projection "≈ $0 left"); **Used** is the default. Day and
    Month (and the line in the limits chart); Per day and the long view stay what was spent.
  - **Unit: % or $**: its own graph is in $ and the line in the limits chart
    in % unless you pick the other; in % the axis and labels are shares of the limit, in $ the line
    in the limits chart is labelled in money ("Extra $12", the legend entry's hover "$50 = 100%"). Per day stays
    in $.

  Its projection isn't an even pace over the month: extra usage is only spent while the session or
  the week is at 100%. So it's what's spent, plus the hours at 100% ahead times what an hour at 100%
  has cost in the last 4 weeks. The hours ahead: from when the session or the week is projected to run
  out (or now, when full) to its reset, then, after this week's reset, the share of time a limit was at
  100% in the last 4 weeks. Its hover gives those numbers. Until extra usage has been spent at 100%
  once, it says so instead of projecting.

  In the menu bar it gets a `$` item of its own next to the 5h/7d one (see [Settings](#settings)):
  by default only once this month's extra usage is above $0.

  Under a session or weekly limit at 100%, the popup says whether work goes on: **Now on extra
  usage · $12.40 of $50.00 used, $37.60 left** once its amount rose since the limit filled (from the
  history), **Extra usage takes over · $37.60 of $50.00 left** before that, and in orange **Extra
  usage used up too ($50.00 limit)** or **Extra usage is off** when work stops until the reset.
  **Manage on web…** at the end of the extra usage row, and after **Extra usage is off**, opens Claude's usage settings in
  your browser, where extra usage is turned on or off and its monthly limit set (Claude calls it
  usage credits there). With the Claude desktop app installed it's **Manage in Claude…** and opens
  them there, which leaves the chat or session open in that app. The app itself only reads.
- **History graph** in the popup, a line over time like a temperature curve:
  - on an Enterprise/Team seat, money spent across the budget period, with a dashed
    projection to the reset (and the budget line once the curve gets near it): **Month** (or
    **Week** for a weekly budget). Switch to **Day** for one day, **Per day** for a bar per local day (each
    bar is that day's Day total; Claude's own usage page counts UTC days), or **Long view** for the
    totals of recent months.
  - on Pro/Max, the 5h and 7d percentages this week (from the last weekly reset to the next), plus a
    line for a model's own weekly limit (Fable) when the plan has one, with a
    dashed projection of the weekly limit to 100% or to the reset, matching the outlook line. Without
    a 7d limit (a session and Fable's weekly one), the week runs from Fable's reset to its next, and
    **Long view** pages through Fable's weeks.
  - **Month**: the calendar month, 1st to 1st, with the session and the weekly lines (each hour's
    highest point); with extra usage in the limits chart also its line, its dashed projection and other accounts' budgets. **Per day** and **Long view** are only on extra usage's own graph: they
    show what each day or month spent.
  - hover over it for the time and value at any point
  - **‹ ›** step back through earlier weeks (or budget months) as far as the history goes; click
    the title to return to now. Past periods show how they went, without a projection.
  - **Day** (Pro/Max) shows one calendar day, 00:00 to 24:00: the session line in front of the
    week's, a dashed line where each 5h session reset, its limit hits, and the current session's
    dashed projection to 100% or to its reset, like its outlook line. ‹ › step through earlier
    days ("Yesterday", "Mon 23 Nov").
  - **Day** on a budget (and for Pro/Max extra usage) shows one calendar day the same way: the
    amount used from what it was at 00:00, on a scale that fits the day, with what the day added
    beside the title ("+$16.20") and a dashed line where the budget reset. No projection: the
    budget's runs to its reset, not to midnight.
  - **Long view** switches to the long view (*Recent weeks*, or months for a budget): the weekly % (or the money spent) as one
    line over several periods, a dashed line at each reset with its date, and what each period
    reached labelled just before its reset (an orange point where it ran out or reached the
    budget). Hover for the time, the value, the period's dates and when it ran out. Eight weeks
    (six months) at a time; ‹ › page through older ones.
  - **5h limit hits**: each time the 5h session reached 100% is an orange tick along the bottom, in
    the week (or month) view with a count above days with several, and in the long view, where each
    period's label counts them (`5h ×3`). A tick is taller the longer that hit blocked the session,
    up to a whole 5 hours. Hover for when it was hit and how long it was blocked until the session
    reset ("at least" when the Mac was asleep around the reset, or for history older than 60 days,
    which keeps one point per hour).
  - **Holding back from the weekly limit** (Pro/Max): a week can be over before it reaches 100%, because
    you see the limit coming and use Claude less. The flag beside *Week · all models* marks that:
    **Easing off** when you start to use it less, **Only sparingly** when you hardly use it, each with or
    without the other. **Back to normal** ends it; otherwise the next weekly reset does (after 7 days at
    the latest, when no reset was recorded). While a mark runs, a line under the week's bar says so.
    - *Add an earlier one…* sets a mark for a time that has passed, with a note if you like; **Edit**
      changes or deletes one. Either form fills the popover until you save or cancel. The list also shows the weekly reset that ended each week with a mark in it,
      with day and time.
    - The graph shades the time in grey, light from Easing off and stronger from Only sparingly. Hover
      over it for the mark and its note; in the long view the hover sums the week up: "eased off Mon at
      85%, sparingly from Tue at 98%", "never hit 100% · held back for 2.8 days". The shading goes with
      the 7 d line.
    - Marks only record what happened: projections, pace and colours stay as they are. They're kept in
      `marks.json` next to the history and belong to the account signed in at their time. If that file
      can't be read, the popover says so and the app leaves it alone.
  - **Several accounts**: each Claude account keeps its own history. When you sign in to another
    one, the popup says whose the history before was. **Carry it over** if you moved to the new
    account for good, so the earlier history shows as the new account's; **Keep separate** if you
    switch between accounts. With **All**, kept-apart accounts share the charts, a line each and
    never added up: every account with a $ budget is in one $ chart (the signed-in account blue,
    others ochre, each with its own faint budget line; a bar each per day; a line each in the long view),
    and every Pro/Max account in one % chart (others' lines thinner and lighter in the same
    colours). The signed-in account's extra usage (in a chart of its own) joins the $ chart beside
    other accounts' budgets in its currency, its legend saying which line is extra usage and which a
    budget: extra usage is only what went past the plan's limits, a budget is all usage, so they're
    never added up. There it's always money used; Left and % apply to its graph on its own (pick the
    account in the View menu). With extra usage **In limits**, other accounts' budgets go
    there too, each as % of its own budget (a thin neutral line, "Earlier budget", or named by account
    with several; its size on hover over the legend, the amount in the chart's hover), instead of a $
    chart under their name. The legend fits on one line where it can (shorter names: Week, Session,
    Fable), no amounts in the names (as for 5h and 7d), and an ⓘ whose hover says how a budget and
    extra usage differ. The legend says which line is whose and the hover gives each account's number. An
    account that isn't signed in shows as it was when last seen: no projection. A chart the
    signed-in account isn't in is named by the account that leads it ("last seen 1 Dec, 23:05").
    Budgets in another currency get their own charts. The numbers at the top and the menu bar are
    always the signed-in account's.
  - **View** (above the charts, with more than one account): `View ▾`, or `View: <account> ▾` with one
    picked. Its menu picks the accounts (**All**, or one account's charts alone) and **Carry over into …**, which joins an
    account to the signed-in one later on, also after Keep separate. **Separate** in the settings
    (**Accounts**, shown once one is carried over) undoes it. Carrying over is only offered between
    accounts with the same kind of limit (two $ budgets, or two Pro/Max plans). The range switch on
    the right of that row (Day · Month · Per day · Long view, or Day · Week · Month · Long view) changes every chart
    shown; ‹ › stays each chart's own. Where the charts don't share their ranges (a Pro/Max plan
    beside a $ budget, or Pro/Max extra usage under the 5h/7d chart), each chart keeps its own switch.
  - on an Enterprise seat with a 5h session (and a model's weekly limit) instead of a budget, its $
    is extra usage, as on Pro/Max: spent only once the session or week runs out, shown after them as
    **Extra usage**, with the same choices.

  Claude's usage data only says "now", so the app records its own history from the first
  time it runs: one point per limit about every 10 minutes (and at every reset), in
  `~/Library/Application Support/UsageMeter/history.json`. Usage numbers only, never
  credentials. Which account was signed in when goes in `accounts.json` next to it: a hash of
  the organisation and account IDs from `~/.claude.json` and the organisation's name. It's kept without a time limit; after 60 days it's thinned to one point per
  limit per hour (the highest, so each period's peak before its reset stays), about 2 MB a year.
- **Before the app ran, or while the Mac was off,** the budget curve is estimated from Claude
  Code's session logs on this Mac (`~/.claude/projects`), drawn in grey:
  - The app reads only each request's time, model and token counts, never message content,
    and keeps nothing on disk.
  - Each request is priced at list price, and the curve is scaled so it ends exactly at the
    known total. The amounts are real and only the shape in between is estimated.
  - Everything the app didn't record is drawn in grey, quiet time included: the logs can't
    see spending elsewhere. The hover says "(estimated)" where spending was placed and
    "about $… · no activity" where the logs show none (a weekend, a night). An unrecorded
    stretch with the same amount on both sides stays solid, since nothing was spent in it.
  - Spending the logs can't see (the Claude apps, other computers) is spread over the
    Claude Code activity in the same stretch.
  - A stretch with no Claude Code activity stays a gap. In the per-day view, its spending
    counts on the day it was first seen, and the tooltip says so.

  Claude's own per-day chart (Settings → Usage) isn't available to the app: its endpoint
  doesn't accept Claude Code's login.
- Refreshes every 5 minutes, on wake, when the network returns, and when you open the popup.
  If a fetch fails, the last numbers stay and a short note explains why (e.g. *Offline*).
  That works across restarts too: the app keeps the last good numbers in
  `~/Library/Application Support/UsageMeter/last-usage.json` (limits, numbers and reset times
  only) and shows them at launch until a fetch succeeds, leaving out any limit that has reset since.
  While it shows saved numbers, the popup says so at the top, e.g. *Saved numbers from 01:57 ·
  Too many requests, will retry*.

Projections are a straight-line estimate from your average rate so far in the
window. In the first 15% of a window (45 minutes of the 5-hour window, about a day
of the week, about 4½ days of the month) that rate alone is too jumpy: $20 in the
first two hours of a month would project to $7,200. So the week and the budget start
from the previous period's average pace instead, from the app's own history, e.g.
*At last month's pace: about $600 by the reset*. A period counts once the app
recorded at least a quarter of it; if the last one has less (the Mac was off), the most
recent earlier one the history covers stands in (*At an earlier week's pace: …*). As the
first 15% goes by, this period's own spending counts more and more, and after it only this
period counts. The 5-hour session, and any limit without such a period, says
*Too early to project* until then, unless more than 15% is already used: that's ahead of
an even pace for the whole first 15%, so it projects as if that usage had taken all of it
(the slowest it can be going) and the colours and alerts apply, e.g. 58% twenty minutes
into a session: *Runs out around 10:52*.

## Settings

The gear button at the top of the popup shows or hides the settings (open on first start;
the app remembers when you close them). They sit under the graph: **Usage in menu bar**,
**Extra usage** (with extra usage turned on), **Bars and graphs in popup**, then the version and **Quit** (⌘Q also quits while the popup is open). The app's own switches
(**Check for updates daily**, **Check for updates now**, **Notify when signed out**, **Open at login**) are in
the **⋯** menu next to the gear, under the version.
Hover over a control to see what it does. With Keyboard navigation on (System Settings → Keyboard), no control has focus when the popup opens; Tab moves through them from there. When the popup would be taller than the screen, the settings
scroll inside it.

Each menu bar item gets one row: the item as it looks now, drawn with your numbers, its **look**
and **Customise…**. Clicking the look lists the ready-made looks, each drawn with your numbers; picking one sets
several switches at once (a combination no look makes reads **Custom**). **Customise…** opens a popover
with every switch. Usage in menu bar's looks: Minimal (dots and %), Bars, Rings + projection, Gauge,
Numbers and Projection + alert dot (only `→35%`, a dot once ahead; it also sets Colours to Alerts);
each sets Indicator, Number, Projection and Labels, and leaves Colours, Limits, When ahead
and the pace tick as they are. The switches:

- **Indicator**: Bars, Circle, Dots, Gauge or Off (on a $ budget: Bar and Dot). With Dots or Off the
  item needs a number or the projection, so the choices that would leave it empty are greyed out.
- **Colours** (not with Off): Colour, Alerts or Mono. In Dots, Mono has no dots and Alerts shows one only once ahead.
- **Limits** (Pro/Max): both, or only `5h` or `7d`. The popup and the graph keep showing both.
  An account without a 5-hour limit shows only `7d` anyway.
- **Number**: `%` or off; on a $ budget also the amount spent.
- **Projection**: off or on: where each limit is heading at its reset (`→35%`, `→140%` when it runs
  out first), after the number, or on a second line beside a single bar or ring. With **Number** off
  it takes the number's place, and the number shows until there's a projection (early in a window, or at 100%).
- **When ahead**: off, or how far ahead once a limit is 15+ points ahead of pace. At 100%, time left and
  early show how long until the limit resets instead: `3h 5m to reset`, or `↻3h 5m` in the projection's
  place with **Number** and **Projection** both on.
- **Labels** and **Pace tick** (only for Bars and Circle, which have a bar or ring to put it on). On a $ budget there's no Labels setting and no `$` label: one bar
  needs no label, and the amount (`$306`) has its own `$`.

**Extra usage** (Pro/Max with extra usage turned on): a `$` item beside the limits, with its own settings.
Colours and Labels are the limits' item's, so the two still read as one. Its looks: Number, Used · left,
Left · used (these two set Counts too, which decides what comes first), Fraction (`$12` over `$50`,
what's spent over its limit, right-aligned like the 5h/7d numbers), Ring, With projection, When at risk and Off. With two values both are
labelled (`$12 used` / `$38 left`); its own **Labels** (Words or Off, apart from the 5h/7d item's)
drops the words and the `$`. Its projection is always what's spent by the reset (`→$45`), or when it
runs out (`out 16 Dec`). Under its row **Unit** (Used or Left) and **Unit**
(% or $), for the item and its chart alike. Customise… has **Value** (Used, Left, Used · left, Left ·
used, Fraction, None), **Indicator**, **Projection** (beside any value), **Labels**, **Used up** (what it shows once the limit is spent: `out`, `$0` or `$–`; in % the number itself), When ahead and the
pace tick; **Dot** with Value **None** and no projection is just a dot: green, yellow or orange by pace, red once the limit is
spent, and with Alerts only there from yellow up; every combination works (a fraction with Labels on reads `$12 used` over `$50 limit`); the few that
would show nothing, or two things in one place, are greyed out with why; one no look makes is named by what it is (`Fraction · Bar ·
projection`). Further:

- **Show**: **When used** (the default) shows it from the first cent spent this month until the monthly
  reset: it stays at $0 until a limit runs out, and a `$ 0%` item would only take room. **When at risk**
  shows it only while it's projected to run out before the monthly reset, or once it has. **Always**
  shows it at $0 too; **Off** never. Once its monthly limit is used up, the item says `out` in red
  instead of its number, until the reset.
- **Indicator**: **Same** as the limits' item (the default), or its own Bar, Circle, Dot, Gauge or Off,
  e.g. the limits as Dots and extra usage as a bar.
- **Number**: on (in the Unit above: `25%` or `$12`) or off (the bar or ring alone).
- **Counts**: **Used** (`$60`, `2%`) or **Left** of the monthly limit (`$37 left`, `75% left`, the
  projection `→$10 left`). With Left the bar or ring fills with what's left, like a battery; its colour
  still follows what's used (red once the limit is reached).
- **Also show**: a second value after the number: **Left** (`$12 · $38 left`; with Counts Left it's **Used**,
  `$38 left · $12 used`) or **Projection**, where it's heading at the monthly reset (`→$45`). Off by default;
  with Number off, in the number's place.
- **When ahead**: off, `+N`, time left or early, once it's 15+ points ahead of spending its monthly limit
  evenly over the month. Extra usage only grows once a session or weekly limit runs out, so it's mostly far
  below that pace, then jumps.
- **Pace tick** (only for Bar and Circle): where it would be by now at that even pace.

**Bars and graphs in popup**: what the popup's bars and charts show.

- **Extra usage** (with extra usage turned on): its own chart or a line in the 5h/7d one, see
  [above](#what-it-shows).

- **Fable** (with a model's own weekly limit): its bar above the charts and its line in the 5h/7d
  chart. **When used** (the default) shows them only once it's above 0% this week (the line: where it
  was used in the day or week shown), **Always** also at 0%, **Off** never. Also on an account without
  a 7 d week (a session and Fable): the chart's week still runs from Fable's reset to its next.
- **Lines** (5h, 7d, Fable, Extra: those your plan has; all on by default): which lines the graphs draw, each
  with its projection, legend entry and hover. The bars above the graphs stay. Extra off also hides its own
  chart, and with every line off there's no graph. **Long view** doesn't follow them for its weekly line: it
  draws one, Week or Fable, and a click in its legend switches between them (remembered). Quicker: **click a name in the legend** above the limits graph to hide its line,
  and again to show it. A hidden line's name stays there, dimmed; the last line showing can't be hidden that way.
  Extra usage in a chart of its own has no such legend: use the checkboxes.
- **Time used under each bar** (on by default): how much of each limit's window has gone by (`· 62% of time`).

With Dot or Off, the choices that would leave it empty are greyed out. Before 0.2.1 it followed the limits'
Number and Projection, and before 0.2.2 their When ahead and Pace tick; each update copies them, so it looks
the same until you change it.

| Pro / Max | Enterprise / Team |
|---|---|
| <img src="screenshots/settings-pro-max.png" width="356" alt="Settings: Usage in menu bar as one row (the item as it looks now, a look menu, Customise…); Extra usage as one row with Unit % or $ under it; Bars and graphs in popup: Fable Always, When used or Off, Extra usage Own chart or In limits, Lines with checkboxes for 5h, 7d, Fable and Extra, checkbox Time used under each bar"> | <img src="screenshots/settings-enterprise.png" width="356" alt="The same settings on a budget account: Usage in menu bar as one row, showing $412, and Bars and graphs in popup with only the checkbox Time used under each bar"> |

**Updates.** With **Check for updates** on, a newer version shows under the popup's title, with
what's new and an **Update** button that installs it the way your copy came. A Homebrew copy
asks the tap's formula, so it only hears about a version `brew upgrade` can already install; a
downloaded copy asks for the latest GitHub release.
- Homebrew: `brew update` and `brew upgrade claude-usage-meter` (it builds from source, about a
  minute), then restarts through `brew services`, or opens the new copy. Updating from 0.1.13
  needs one manual step: that version's restart doesn't work, so run
  `brew services restart claude-usage-meter` after it says it's restarting. If Update fails, the
  row says why, and **Copy command** puts the same steps on the clipboard to run in Terminal
  (`brew update && brew upgrade claude-usage-meter`, plus `&& brew services restart
  claude-usage-meter` under `brew services`).
- Download: fetches the release zip, checks it against the release's `SHA256SUMS.txt`, replaces the
  app and reopens it. A file the app downloads itself isn't quarantined, so there's no warning.

The app asks at most once a day, also across restarts and sleep. **Check now** asks once, right away, also
with the setting off, and says "Up to date" or which
version is out, next to this copy's version in the **⋯** menu and at the bottom of the settings. A dev build hears about releases but doesn't install them. `UsageMeter --check-update`
asks once from the command line.

## How it gets the data

1. **Claude Code login (primary).** Reads Claude Code's OAuth token from the macOS
   Keychain item `Claude Code-credentials` and calls
   `GET https://api.anthropic.com/api/oauth/usage` (the call behind Claude Code's `/status`).
   - The token is read on every fetch, never stored, logged or sent anywhere else.
   - It is **never refreshed** by this app, because that would rotate Claude Code's refresh token
     and could sign Claude Code out. Claude Code in Terminal or an IDE renews it (the desktop app's
     Code tab doesn't seem to), and it lasts about 8 hours. When it has expired, the app runs `claude mcp list`
     once (at most every 30 minutes, in an empty folder) if the Claude Code command is installed.
     Checking the MCP connections makes Claude Code renew its own login; it sends no request to a
     model and costs nothing. (`claude auth status` only reports the expiry.) The command's output
     is discarded; the app logs only whether the login was renewed, in `~/Library/Logs/UsageMeter.log`.
   - If that doesn't bring the login back (Claude Code's longer-lived refresh token has run out too),
     the popup says *Signed out of Claude Code* with a **Sign in…** button and the menu bar item shows
     its numbers are old (below).
     The button opens Terminal running `claude auth login`, Claude Code's own sign-in; the app doesn't
     see it, and fetches again as soon as the new login is in the Keychain.
   - **Notify when signed out** (on by default) also posts a macOS notification then, once per
     sign-out (*The menu bar shows the numbers from 14:32. Sign in again to update them.*), with a
     **Sign in…** button that does the same. macOS asks whether the app may send notifications the
     first time one is due; signing in again takes it out of Notification Centre.
   - **Old numbers in the menu bar**: while signed out, or once no fetch has worked for over 15 minutes
     (offline, rate-limited, …), the item fades and drops its colours: bars, rings and the gauge
     turn grey, Dots gets a small red dot in place of its coloured dots, and Off is just greyed out. Right after the Mac wakes it
     fetches first, so the warning doesn't flash.
   - It reads the item the same way Claude Code does, through Apple's `security` tool, which the
     item already trusts. So there's no Keychain password dialog, not after a rebuild and not after
     Claude Code refreshes its token. (Asking the Keychain directly would prompt each time, because
     every rewrite of the item resets its list of allowed apps.) This doesn't open anything new:
     any program running as you can read the item this way, because that's how Claude Code stores it.
2. **Claude Code status line (fallback).** If the token can't be used, the app reads
   `~/.claude/usage-snapshot.json`, written by [`statusline-snapshot.sh`](../statusline-snapshot.sh)
   from the documented `rate_limits` field Claude Code passes to status-line commands.
   The app also uses this file for the budget's reset date (`rate_limits.spend_limit.resets_at`),
   which the usage endpoint doesn't return; a reset that has already passed is ignored.

The app talks only to `api.anthropic.com`, plus GitHub if you turn on **Check for updates**
(off by default; once a day) or click **Check now**: it asks for the latest version number, sending
nothing about you or your usage. No analytics, no other servers.

## Requirements

- macOS 14 or later
- Xcode command line tools (`swiftc`), except for the download
- Claude Code, signed in with a Pro or Max subscription or an Enterprise/Team seat

## Install with Homebrew

```bash
brew trust gtmn/tap                       # Homebrew 7 asks for this for third-party taps
brew install gtmn/tap/claude-usage-meter
brew services start claude-usage-meter    # opens it now and at every login
```

Homebrew builds the app from source on your Mac (about a minute), so no download
is quarantined and no notarization is needed. It also installs the command-line
reader as `claude-usage` and the status-line script under
`$(brew --prefix)/share/claude-usage-meter/`. Use `brew services` to open it at login:
a Homebrew copy hides the app's **Open at login** switch, which would remember the
versioned Homebrew folder that changes with every upgrade. Under `brew services` the
popup says *Opens at login (brew)* instead.

To update: `brew upgrade claude-usage-meter`. If a new version doesn't show up, run
`brew update` first: Homebrew refreshes its taps by itself at most once a day.

## Download

Each version tag gets a [release](https://github.com/gtmn/claude-usage-meter/releases) with a
pre-built app for Apple silicon and Intel Macs (`UsageMeter-<version>.zip`) and the command-line
reader (`claude-usage-<version>.zip`). They're built by GitHub Actions
([`.github/workflows/release.yml`](../.github/workflows/release.yml)).

The app is ad-hoc signed but not notarized, so macOS blocks it the first time: open it once,
then click **Open Anyway** in System Settings → Privacy & Security. Or remove the quarantine:

```bash
xattr -dr com.apple.quarantine /Applications/UsageMeter.app
```

Homebrew is still the easier way: no warning, and `brew upgrade` updates it. Turn on
**Open at login** in the popup's settings to start it at login.

## Optional: Claude Code status line

[`statusline-snapshot.sh`](../statusline-snapshot.sh) does two things each time Claude Code
redraws its status line: it saves the limits for the app (the snapshot, recommended on
Enterprise/Team seats, where it supplies the budget's real reset date), and it prints a status
line about the session. Copy the script and point Claude Code's status line at it in
`~/.claude/settings.json`:

```bash
cp statusline-snapshot.sh ~/.claude/   # from a checkout; Homebrew puts it in $(brew --prefix)/share/claude-usage-meter/
```

```json
"statusLine": { "type": "command", "command": "~/.claude/statusline-snapshot.sh" }
```

Claude Code runs status lines in the terminal (`claude`), not in the desktop app's Code tab.
Where an organization's managed settings turn on `allowManagedHooksOnly`, Claude Code shows only a status
line set in those managed settings: yours disappears without a warning, also with `claude --settings`
([Claude Code docs](https://code.claude.com/docs/en/statusline)). The script still works when run by hand.
The line looks like this:

```
Opus 5.5  ·  ctx 236k ▓▓▓▓▓▓░░░░ of 400k  ·  $4.12  ·  5h 20%  ·  7d 60%
```

| Part | What it says |
|---|---|
| `Opus 5.5` | The model |
| `ctx 236k` | Tokens in context: what the next request reads again (input plus both cache halves; the reply's output isn't counted until the next turn reads it back). It turns **yellow from 200k** — a good moment for `/compact` or a fresh session at the next natural break — and **red from 90% of the bar**, where auto-compact is close |
| `▓▓▓▓▓▓░░░░ of 400k` | The same against the auto-compact window, where Claude Code compacts on its own: `CLAUDE_CODE_AUTO_COMPACT_WINDOW`, else `autoCompactWindow` from the managed, project or user settings, held to 100k – the model's window as Claude Code does. Without one, or with auto-compact off, the whole context window (`of 1M`) |
| `ctx ~18k` | Right after `/compact` Claude Code passes no size until its next reply, so the line shows the size the compaction left, from the end of the session's transcript (`~`: the count Claude Code recorded at the compaction; its next reply gives the exact size). A resumed session shows its last reply's size. `ctx –`: nothing known yet |
| `$4.12` | This session's cost at list prices (`cost.total_cost_usd`), hidden while it's $0 |
| `cache cold` | The prompt cache has expired: the next request writes the whole context to the cache again, the most expensive kind of request. Only shows when Claude Code redraws the line while you're away, so set `"refreshInterval"` (seconds) in the `statusLine` entry if you want it |
| `5h 20%` `7d 60%` `budget 21%` | The limits used, as in the app's colours: yellow from 80%, orange from 90%, red at 100% (by the number now, not the projection; the app has that) |

Settings, as environment variables in front of the command, e.g.
`"command": "USAGE_METER_CONTEXT_WARN=150k ~/.claude/statusline-snapshot.sh"`:

- `USAGE_METER_CONTEXT_WARN=150k` moves the yellow mark (default `200k`; plain numbers work too).
- `NO_COLOR=1` prints without colours.
- `NEXT_STATUSLINE` keeps a status line you already use: the script still saves the snapshot,
  then passes the same input on to that command and prints what it prints instead of its own line.

## Uninstall

Homebrew:

```bash
brew services stop claude-usage-meter
brew uninstall claude-usage-meter
```

That removes the app, `claude-usage` and the status-line script in Homebrew's folder. A downloaded
copy: turn off **Open at login** in its settings, quit it and move `UsageMeter.app` to the Trash.

Either way, what the app wrote stays behind until you remove it:

```bash
rm -r ~/Library/Application\ Support/UsageMeter   # history.json, accounts.json, marks.json, last-usage.json, sign-in.command
rm ~/Library/Logs/UsageMeter.log
defaults delete local.usagemeter.UsageMeter      # its settings
```

If you set up the [status-line snapshot](#optional-claude-code-status-line), also remove
`~/.claude/statusline-snapshot.sh`, `~/.claude/usage-snapshot.json` and the `statusLine` entry in
`~/.claude/settings.json` (or set it back to your earlier command, if you used `NEXT_STATUSLINE`).
The `UsageMeter-login-check` folder it runs `claude mcp list` in is in the temporary folder, which
macOS clears by itself. The app never changes Claude Code's own files or its Keychain item, so
there's nothing to undo there.

## Command-line reader

Installed as `claude-usage` by Homebrew; from a checkout:

```bash
swiftc -O -o usage UsageReader.swift main.swift
./usage            # Claude Code login, falling back to the status-line file
./usage oauth      # Claude Code login only
./usage snapshot   # status-line file only
./usage raw        # raw JSON from the usage endpoint
```
