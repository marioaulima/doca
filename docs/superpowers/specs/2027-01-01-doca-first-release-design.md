# Doca: first release design

## Intent

Doca is an open-source Mac dock that groups apps into folders and turns apps into
widgets. Docky already does both, so Doca is a fork of it. The fork exists to take the
look, the widget gallery and the layout choices to the level CoolDock offers.

## Goals of this release

1. An identity of its own. Doca must not update itself from Docky's server, share
   Docky's settings, or send feedback to Docky's author.
2. A glass look: frosted tiles on a glass, solid or transparent dock, with colorful or
   monochrome widgets.
3. Layouts: bottom, left, right and **top**; start, center or end alignment; distance
   from the edge; **floating** (drag anywhere, lock in place); **every display**.
4. Twelve everyday widgets that need no account and no permission.
5. A gallery with categories, search and live previews.

## Not in this release

- File shelf, quick toggles, audio controls, notes, custom-data widget (second release).
- Widgets that need a login, such as GitHub, Linear and Stripe (third release).
- A notarized download. That needs a paid Apple developer account.

## Constraints

- GPL-3.0, with visible credit to Docky and its author.
- No CoolDock name, icon, image or text. Behavior is recreated with our own code.
- macOS 14 or later. Liquid Glass only where macOS 26 has it, with a material fallback.
- Merging from upstream must stay practical: new code lives in `Docky/Doca/`, and the
  Xcode target, module and scheme keep the name `Docky`.

## Approaches considered

| Approach | Trade-off |
|---|---|
| **Fork and change from the inside (picked)** | Folders, app widgets, previews and permissions already work. We inherit a large codebase. |
| Theme on top of Docky | Cheapest. Themes cannot add layouts, widgets or a gallery. |
| Write a new app | Full control. Months of work to get back to what Docky does today. |

## Design

### Identity
Bundle ID `io.github.marioaulima.doca`, product `Doca.app`, URL scheme `doca://`,
settings folder `~/Library/Application Support/Doca`. Sparkle stays linked, but the
updater never starts while no feed is configured. Visible text says Doca.

### Look
`DocaPreferences` (separate from the large `DockyPreferences`) holds the new settings.
`WidgetSurface` is the one place that draws a tile's background, and both old and new
widgets use it. `MainWindowView.chromeBackground()` reads the dock style.

### Widgets
`WidgetKind` gets one new case, `.native(NativeWidget)`. `NativeWidget` carries its own
title, subtitle, icon, category and sizes, so a new widget does not touch the app's
many switches. The twelve are: digital clock, analog clock, world clock, timer,
stopwatch, Pomodoro, CPU, memory, network, water, clipboard, and year progress.

Time-based state is stored as dates, not as ticking counters. A timer stays right
after the Mac sleeps or Doca restarts.

Clipboard history stays in memory, is never written to disk, and skips items that
password managers mark as concealed or transient.

### Layouts
Frame math moves to a pure `DockPlacement` type so it can be tested. The dock at the top
sits below the menu bar. Floating stores one position per display, clamped so the dock
can always be reached. "Every display" shows a mirrored dock per screen, each with its
own layout state.

### Gallery
The edit-mode panel gets a category sidebar, a search field and live previews at real
size. Click adds to the end of the dock, drag places it.

## Left to the builder
Exact spacing, colors and animation, and the order of widgets within a category.
