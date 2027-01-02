# Developing Usage Meter

Building, testing, the README screenshots and releasing. The layout of the repo is in the
[README](../README.md#project-layout); why things are as they are, in [DECISIONS.md](DECISIONS.md).

## Build and run from a checkout

```bash
cd MenuBar
./build.sh            # builds MenuBar/build/UsageMeter.app (ad-hoc signed, this Mac only)
./build.sh --install  # also copies it to ~/Applications and launches it
./dev.sh              # runs a dev build in place of the installed copy, see below
```

Enable **Open at login** in the popup after installing.

To try changes while the Homebrew copy is installed, run `./dev.sh`. It stops the
Homebrew service and quits any other copy, builds the checkout (stamped with `git describe`),
and runs it in the terminal. Quit it from its popup or press Ctrl-C, and the Homebrew copy
is started again. Both use the same history and settings, so your real data carries on.
If another dev build is running, from any checkout, it ends that one first.
Dev builds are unoptimised (about 10 s instead of 30) and skipped when nothing that goes into
the build changed since the last one; `./dev.sh --rebuild` builds anyway.

## Tests

```bash
./test.sh
```

Prints the outlook wording for fixed scenarios (in UTC, so the output is the same
on any machine) and the short message for each kind of error.

`MenuBar/build/UsageMeter.app/Contents/MacOS/UsageMeter --test-notification` posts the signed-out
notification once (asking for permission the first time) and prints whether macOS took it;
`--check-update` asks GitHub once for the latest version.

## Screenshots

The images in [`screenshots/`](screenshots) are rendered from sample numbers (no Keychain access,
no real usage), so they can be regenerated at any time. `TZ=UTC` keeps the times in UTC, so the
images don't show the time zone of the Mac that rendered them. The settings show the version, so build with
the one about to be released (here 0.3.1). From the repo root:

```bash
cd MenuBar && USAGE_METER_VERSION=0.3.1 ./build.sh && cd ..
export TZ=UTC
APP=MenuBar/build/UsageMeter.app/Contents/MacOS/UsageMeter
S=docs/screenshots
$APP --render-preview $S/hero.png scene beside
$APP --render-preview $S/popup-pro-max.png
$APP --render-preview $S/popup-enterprise.png enterprise
$APP --render-preview $S/popup-enterprise-daily.png enterprise daily
$APP --render-preview $S/popup-pro-max-extra.png extra amount
$APP --render-preview $S/popup-accounts.png accounts panel          # two made-up accounts, different kinds
$APP --render-preview $S/popup-accounts-same.png accounts=same      # two of the same kind, sharing the charts
$APP --render-preview $S/popup-accounts-picked.png accounts=same account=2   # one picked: Carry over
$APP --render-preview $S/popup-accounts-carried.png accounts=same carried panel   # Separate in the settings
$APP --render-preview $S/extra-together.png extra charts=together   # extra usage in the 5h/7d chart
$APP --render-preview $S/extra-left.png extra shows=left unit=percent   # its own chart, counting down, in %
$APP --render-preview $S/extra-accounts.png extra accounts back=1   # beside an earlier account's budget
$APP --render-preview $S/popup-pro-max-fable.png fable
$APP --render-preview $S/settings-pro-max.png settings extra fable
$APP --render-preview $S/settings-enterprise.png settings enterprise amount
# The menu bar settings, one sheet each (rows and captions: MenuBar/Sources/MenuBarSheet.swift).
$APP --render-preview $S/menubar-pro-max.png sheet=pro-max
$APP --render-preview $S/menubar-enterprise.png sheet=enterprise
rm -f $S/*.label.png
```

Every render also writes `<name>.label.png`, the menu bar item enlarged 6 times, for checking details.

`marks` renders a sample week held back from, with its marks (add `overview`, `hover=0.95` or `light`);
`markslist` renders only their popover's content, `markedit` its form with one being edited, `markadd` with a new one. `--sample marks`
runs the app with them, changing marks in memory only.

Renders never read or change your own settings: they use the arguments, in a throwaway store.

`scene` draws the whole popup opened under the item on a plain menu bar (the README's first image).
Add `compact` for the Circle menu bar style, `dots` for Dots, `icon` for Gauge, `text` for Indicator off, `beside` for Projection on (`projected`: on, with Number off), `mono` or `alerts` for those palettes, `amount` for the budget's amount, `extra` for Pro/Max with extra usage (and its menu bar item), `only5h` or `only7d` for one limit in the menu bar, `fable` for a Fable weekly limit (and its line in the graph), `update` for a newer release offered (with `updatefailed`, a failed Homebrew update and its Copy command), `signedout` for saved numbers while signed out of Claude Code (the menu bar item faded; with `panel`, the Sign in… row), `panel` for the whole popup or `settings` for its settings alone, `nolabels`, `nopercent`, `nopace` or `noahead` to leave those out, `left` or `early` for the time left or early, `daily` for the per-day bars, `overview` for the Weeks or Months view, `day` for the Day view (Pro/Max, or with `enterprise` or `extra` the budget's), `full` for the session at its limit (with `extra`, the line saying whether extra usage carries on), `extraout` for extra usage used up (`out` in the menu bar; `extrashow=risk` for Show: When at risk), `fableshow=off` (or `always`, `used`) for Settings → Bars and graphs in popup → Fable, `closed=extra,graphs` (any of `menubar`, `extra`, `graphs`) for settings groups folded by hand, `customise=menubar,extra` for their Customise switches (drawn in place: a render can't show the popover), `screen=700` for a screen that tall (the settings scroll with `panel`), `burst` for 58% twenty minutes into a session, `over` for a budget spending faster than it lasts, `runout` for the session projected to run out with the week on track, `stale` for old numbers (faded, grey, a red dot in Dots), `back=2` for two periods (days, or overview pages) back, `hover` to show the graph's tooltip (`hover=1.5` halfway along the projection), `light` for light mode, or `live` to render your
own current numbers and recorded history instead (don't commit those).

With `extra`, the extra usage chart settings (Bars and graphs in popup): `charts=together` (or `separate`) for where it
shows, `shows=left` (or `used`) for counting down from the limit, `unit=percent` (or `money`) for its
amounts. With `accounts` the other account is budget-only, so its budget shares the $ chart with the
extra usage (in last month: `back=1`). `month` shows the limits chart's Month (with `charts=together`).
`assumed` for a budget's reset not known (the \* and its footnote), `used=163800` for a budget's amount
used in cents (long amounts), `notimeused` for Time used under each bar turned off, `extrausedup=zero|dash` for Used up.
The menu bar's extra usage: `extrashow=off|used|always` (default with `extra`: always),
`extracounts=left`, and its own look: `extrastyle=bars|compact|dots|icon|text` (default: the limits'),
`extranumber=percent|amount|off`, `extraprojection=on|off|other|limit` (other: Also show Left, or Used with `extracounts=left`; limit: the fraction), `extralabels=off`, `extraprojon` for its Projection On beside a pair or fraction, `extraahead=off|points|left|early` and
`extrapace=off` (default: as the limits' Number, Projection, When ahead and pace tick).
Renders without `panel`, `settings` or `scene` draw the View menu's label as plain text (ImageRenderer
can't draw an AppKit menu).

## Releasing

1. If the popup, the settings or the menu bar item changed since the last release, re-render the
   screenshots (see [Screenshots](#screenshots)), check that their alt texts still match, and commit
   them before tagging, so the tag contains them. Render on a weekday: the sample data follows the
   day of the render, and on a weekend the week chart is flat.
2. Tag the commit and push the tag: `git tag -a vX.Y.Z -m "Usage Meter X.Y.Z"`, then
   `git push origin vX.Y.Z`. The workflow tests, builds and publishes the GitHub release with
   the zips in a few minutes. (It also builds every push to `main` that changes more than docs, kept as a
   downloadable artifact on the run; `.github/package.sh X.Y.Z` makes the same files locally, in `dist/`.)
3. Take the sha256 of GitHub's tag tarball
   (`https://github.com/gtmn/claude-usage-meter/archive/refs/tags/vX.Y.Z.tar.gz`).
4. Update `url` and `sha256` in `Formula/claude-usage-meter.rb` of the tap
   ([`gtmn/homebrew-tap`](https://github.com/gtmn/homebrew-tap), checked out locally under
   `$(brew --repository)/Library/Taps/gtmn/homebrew-tap`), commit as "claude-usage-meter X.Y.Z"
   and push.
5. `brew upgrade claude-usage-meter`, `brew test claude-usage-meter`,
   `brew services restart claude-usage-meter`.
   The popup's **Update** button can stand in for the upgrade and restart (with **Check for
   updates** on or after **Check now**); from 0.1.13 also run `brew services restart` yourself
   (see Updates in the [guide](GUIDE.md)). `brew test` still runs by hand.
