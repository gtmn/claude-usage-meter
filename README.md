# Usage Meter

A small macOS menu bar app that shows your Claude subscription usage and tells you in plain words
whether you'll run out before the reset: the 5-hour session and weekly limits on Pro/Max, the $ budget
on Enterprise/Team seats. No browser cookie to paste: it reuses the login that
[Claude Code](https://claude.com/claude-code) already keeps on your Mac.

> [!WARNING]
> **Unofficial, and mostly written with AI.** Not affiliated with or endorsed by Anthropic. Built
> largely with AI coding tools and reviewed lightly, with no security audit. It reads the login
> Claude Code keeps in your Keychain and calls an undocumented endpoint that may change or stop
> working at any time. Read the code before you trust it with your account.

<img src="docs/screenshots/hero.png" width="412" alt="The popup opened under the menu bar item: the item shows 5h 20% →35% and 7d 60% →105%; the popup has Session 5 h at 20%, on track for about 35%, Week all models at 60% in orange, runs out 8 h before the weekly reset, a line graph of the week with a dashed projection to 100%, and the settings below: Usage in menu bar with Customise…, and Bars and graphs in popup with Lines 5h and 7d and Time used under each bar, and the version beside Quit at the bottom">

*Sample numbers and a made-up history, rendered by the app itself.*

## What it does

- **Menu bar item** with your limits at a glance: bars, rings, dots, a gauge or just the
  numbers, coloured by where each limit is heading at its reset (yellow from 80%, orange from 90%,
  red once reached).
- **Plain-language outlook** for each limit, with its reset: *On track for about 35% · resets 20:09*, or
  *Runs out Friday morning, 8 h before Friday's reset*.
- **Projection** in the menu bar if you like: `60% →105%` says the week runs out first.
- **History graph** of this week or budget month, with the projection to the reset. Hover for any
  point, step back through earlier periods, or look at it per day, week or month.
- **Enterprise/Team budgets** in % or dollars, and Pro/Max **extra usage** as its own item.
- **One-click updates** (opt-in), and a **command-line reader**, `claude-usage`.
- **Claude Code status line** (optional): tokens in context with a bar up to auto-compact, yellow
  from 200k and red near the compaction, the session's cost, a cold prompt cache and your limits
  ([details](docs/GUIDE.md#optional-claude-code-status-line)).

Everything in detail, including all settings: the [guide](docs/GUIDE.md).

| Pro / Max | Enterprise / Team |
|---|---|
| <img src="docs/screenshots/popup-pro-max.png" width="356" alt="Popup: Session 5 h at 20%; Week all models at 60% in orange, runs out 8 h before the weekly reset; below, a line graph of both this week with a dashed projection of the week to 100%"> | <img src="docs/screenshots/popup-enterprise.png" width="356" alt="Popup: Monthly budget at 21%, $413 used of $2,000, $1,587 left, on track to stay well below the budget at the reset; below, a line graph of money spent this month with a dashed projection, the unrecorded part drawn in grey as estimated"> |
| <img src="docs/screenshots/popup-pro-max-extra.png" width="356" alt="Popup: Session and Week rows, then Extra usage at 25%, $12.40 used of $50.00, with its projection to the reset and a Manage on web… link; the 5h/7d graph, and below it a graph of extra usage this month with a dashed projection"> | <img src="docs/screenshots/popup-enterprise-daily.png" width="356" alt="The same popup with the graph switched to Per day: a bar per local day, the unrecorded days' bars grey as estimated"> |
| <img src="docs/screenshots/popup-pro-max-fable.png" width="356" alt="Popup: Session, Week all models and Week Fable at 35%; the week graph with a third, ochre line for Fable ending at Fable 35%"> | |

### In the menu bar

Each row is a setting in the popup, shown at real size from sample numbers.

<img src="docs/screenshots/menubar-pro-max.png" width="476" alt="Menu bar item settings on Pro/Max: Indicator Bar, Circle, Dot, Gauge or Off; Labels off, with Bar and with Dot; Colours Alerts (colour only for the 7d limit, heading for 80% or more) and Mono; Projection on (20% →35%, 60% →105%), also with Number off; Limits 5h only; the extra usage item as an amount ($12), counting what's left, and as a bar beside Dots; Dot with Alerts and Projection on, where only 7d gets a dot, and again with the session projected to run out and the week on track, where only 5h gets one; a reached limit (the session at 100%, a red bar); and old numbers (offline, rate-limited or signed out): faded and grey, or in Dot one red dot">

<img src="docs/screenshots/menubar-enterprise.png" width="446" alt="Menu bar item settings on an Enterprise/Team budget: Bar with 21%, with the amount $412, and with its projection; Dot with Colour (a green dot); Dot with Alerts (no dot, since the budget heads for less than 80%); the same while spending faster ($1900, heading for 90% or more: an orange dot); and old numbers: faded and grey, or in Dot a red dot">

## Install

```bash
brew trust gtmn/tap                       # Homebrew 7 asks for this for third-party taps
brew install gtmn/tap/claude-usage-meter
brew services start claude-usage-meter    # opens it now and at every login
```

Or download the app from the [releases](https://github.com/gtmn/claude-usage-meter/releases). It isn't
notarized, so macOS asks once ([details](docs/GUIDE.md#download)). Needs macOS 14 or later and
Claude Code signed in. To remove it and everything it stored: [Uninstall](docs/GUIDE.md#uninstall).

## How it works

On every fetch (every 5 minutes, on wake and when you open the popup) it reads Claude Code's login from
the macOS Keychain, never storing, logging or refreshing it, and asks Claude's usage endpoint, the one
behind Claude Code's `/status`. If that fails, it falls back to what Claude Code's status line wrote.
Besides `api.anthropic.com` it talks only to GitHub, and only when you turn on update checks.
[More](docs/GUIDE.md#how-it-gets-the-data).

## Project layout

| Path | What |
|---|---|
| `UsageReader.swift` | Reads both sources, projections, plain-language wording |
| `History.swift` | Records and stores usage over time for the graph; fills gaps, daily totals |
| `Accounts.swift` | Which Claude account was signed in when, so each account's history stays its own; the signed-in account's numbers made ready to show |
| `Marks.swift` | Marks set by hand for holding back before the weekly limit, and the stretches they make |
| `ClaudeCodeLogs.swift` | Reads request times and token counts from Claude Code's logs, for the estimates |
| `LoginNudge.swift` | Runs `claude mcp list` when Claude Code's login has expired, so Claude Code renews it |
| `UpdateCheck.swift` | The opt-in update check's plain parts: versions, release files, checksums |
| `MenuBar/` | The SwiftUI menu bar app |
| `main.swift` | Command-line reader |
| `statusline-snapshot.sh` | Claude Code status line: saves the limits for the fallback, shows context, cost and limits |
| `tests/` | Scenario checks |
| `docs/GUIDE.md` | Everything the app shows, its settings, how it gets the data, installing |
| `docs/DEVELOPMENT.md` | Building, testing, screenshots, releasing |
| `docs/DECISIONS.md` | Why things work the way they do, and what was ruled out |
| `docs/BACKLOG.md` | What's next and open ideas |
| `docs/screenshots/` | README images, rendered from sample data |
| `.github/` | Release workflow and `package.sh`, which builds the release files |

## Development

```bash
./test.sh            # scenario checks: wording, projections, error messages
MenuBar/build.sh     # builds MenuBar/build/UsageMeter.app
MenuBar/dev.sh       # runs the checkout build in place of the Homebrew copy
```

Building, screenshots and releasing: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md). Why things are the way
they are: [docs/DECISIONS.md](docs/DECISIONS.md).

## License

MIT, see [LICENSE](LICENSE).
