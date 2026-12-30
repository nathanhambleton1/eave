# Ledge

The Dynamic Island, for a Mac's notch. Move the mouse to the notch and glass pours out of it with your music,
your Mac's vitals, everything you copied, and a shelf for files. Press the shortcut and it's a launcher.

![Ledge open under the notch](docs/home.png)

## What's in it

| | |
| --- | --- |
| **home** | Music (Spotify or Apple Music): cover, play, skip, shuffle, scrub. Processor, graphics, memory and network at a glance |
| **clipboard** | The last 200 things you copied: text, links, pictures and files. Click one to copy it again, pin it to keep it on top, or drag it out |
| **shelf** | Drag files, pictures, links or text onto the notch, then drag them out wherever they're needed. Files stay where they are |
| **system** | The same readings in detail, and which apps are using the most, with a quit button |
| **search** | Apps, files, System Settings pages, sums (`15% of 240`), conversions (`10 km to miles`), web addresses, `quit spotify`, and commands such as lock, sleep, dark mode and Empty Trash |

While music plays, the closed notch shows the cover on one side and moving bars on the other.

## Install

Needs a Mac on macOS 26 or later with Xcode installed.

```bash
./build.sh
```

That builds the app, puts it in `/Applications`, opens it, and has it open at login from then on
(there's a switch in its settings).

**The search shortcut is ⌘space.** While Raycast or Alfred is running it's ⌥space instead, and it changes over by itself when they quit.

**Music** needs one OK from macOS the first time: open the panel and click *allow*.

## Keys

| Key | Does |
| --- | --- |
| ⌘space | Open or close search |
| ↑ ↓, return | Choose, open. In the clipboard, return copies |
| ⌘return | Show the file in the Finder |
| ⌘1 to ⌘4 | home, clipboard, shelf, system |
| ⌘, | Settings |
| esc | Clear what's typed, then close |

`open ledge://clipboard` (or `home`, `shelf`, `system`, `settings`, `search?q=notes`) opens a tab from anywhere, such as Shortcuts.

Something not working? `/Applications/Ledge.app/Contents/MacOS/Ledge --status` says what macOS is allowing.

## Light on the Mac

Closed, it does next to nothing: the window is only as big as the notch and macOS says when the mouse arrives, players
announce their own song changes, and readings are only taken while they're on screen. The one thing that repeats is
checking whether something was copied, because macOS has no notice for that.

## Privacy

Everything stays on this Mac, in `~/Library/Application Support/Ledge`, readable only by your account. Anything a password
manager marks as private is never kept. The only things fetched from the internet are album covers from Spotify.

## Working on it

```bash
# Throwaway storage, never your real history. Built outside this folder, like build.sh does.
swift test --scratch-path ~/Library/Caches/com.hambleton.ledge.build/tests

# Pictures of every tab, or with --motion only the opening and closing, frame by frame.
/Applications/Ledge.app/Contents/MacOS/Ledge --snapshots ~/Desktop/ledge-pictures
```

The look follows [nathanham.tech](https://nathanham.tech): black, SF Mono, a `>` prompt, character-cell meters and an accent that
changes with the month. `Motion.swift` moves the glass, `NotchController.swift` decides when it opens and closes, and
`Search/` is the launcher.
