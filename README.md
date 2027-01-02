# Doca

An open-source dock for the Mac. Group your apps into folders, turn apps into
widgets, and choose how the dock looks and where it sits.

Doca is a fork of [Docky](https://github.com/josejuanqm/docky) by Jose Quintero.
Docky provides the engine: tiles, app folders, window previews, Launchpad, themes
and profiles. Doca adds a glass look, more layouts, more widgets and a widget
gallery. If you find it useful, please consider
[supporting Docky's author](https://github.com/sponsors/josejuanqm).

> [!NOTE]
> Doca is at an early stage. There is no download yet, so you build it yourself.

![A dock with apps, two folders and six widgets](docs/images/doca-dock.png)

![The widget gallery](docs/images/doca-gallery.jpg)

<details>
<summary>More pictures</summary>

Glass dark, glass light, solid, no background, monochrome, and no background behind
the widgets:

![Six dock styles](docs/images/doca-styles.jpg)

The layout settings:

![Layout settings](docs/images/doca-layouts.png)

</details>

The app drew these pictures itself with sample data. A flat color stands in for the
glass, which needs a real desktop behind it.

## What Doca adds

**Look**
- Glass, solid or no dock background, in an automatic, clear, light or dark tone
- Colorful or monochrome widgets, with or without a background behind each one

**Layouts**
- Bottom, top, left or right, aligned to the start, center or end of the edge
- Adjustable distance from the edge
- A floating dock you drag anywhere and lock in place
- One dock on every display

**Widgets**
- Clocks: digital, analog, world
- Productivity: timer, stopwatch, Pomodoro, year progress, clipboard
- System: CPU, memory, network
- Lifestyle: water

None of these needs an account or an extra permission. The clipboard widget keeps
its history in memory only, and skips what password managers mark as private.

**Gallery**
- Categories, search, and live previews at real size
- Click to add, drag to place

## What comes from Docky

App folders, apps shown as widgets, Smart Stacks, calendar, reminders, weather,
batteries and now-playing widgets, the window switcher, window previews, Launchpad,
custom icons, themes, profiles, and community
[widget bundles](docs/external-widgets.md).

## Build it

You need macOS 14 or later and Xcode 26 or later.

```sh
git clone https://github.com/marioaulima/doca.git
cd doca
xcodebuild -project Docky.xcodeproj -scheme Docky -configuration Release \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
scripts/sign_local.sh build/Build/Products/Release/Doca.app
rm -rf /Applications/Doca.app   # copying over an older build breaks its signature
cp -R build/Build/Products/Release/Doca.app /Applications/
```

`sign_local.sh` signs the app with a certificate that exists only on your Mac.
Without it, macOS would forget the permissions you granted each time you build.

Doca asks for **Accessibility** and **Screen Recording** to manage windows and show
previews. You can skip both and grant them later.

Doca can hide the macOS Dock while it runs. It puts your Dock back when it quits, and
a small helper does the same if Doca crashes.

## Work on it

The Xcode project, target and scheme are still called `Docky`, which keeps merging
from Docky simple. Doca's own code is in [`Docky/Doca`](Docky/Doca).

```sh
swift test   # the pure logic: timers, placement, clipboard rules, search
```

Debug builds can draw the widgets, or a whole sample dock, to images without starting
the dock:

```sh
Doca.app/Contents/MacOS/Doca --render-widgets ./shots
scripts/render_dock.sh Doca.app ./shots
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for the rest.

## Good to know

- Doca never contacts Docky's update server. In-app updates are off until Doca has
  its own releases.
- Docky's widget store (getdocky.com) is still there, in Settings. Doca connects to it
  only when you ask to see its widgets.
- Like Docky, it uses private macOS APIs, so it cannot be on the Mac App Store.

## License

[GNU General Public License v3.0](LICENSE). Docky is copyright (C) 2026 Jose
Quintero. Changes made in this fork are copyright (C) 2027 their authors.
