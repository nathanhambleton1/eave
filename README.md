<div align="center">

<img src="docs/icon.png" width="112" alt="">

# Eave

**Your Mac's notch, put to work.**

Glass pours out of it with your music, your clipboard, a shelf for files, your Mac's vitals and a launcher.<br>
Then it's a notch again.

[![Release](https://img.shields.io/github/v/release/nathanhambleton1/eave?style=flat-square&color=ff7b72&labelColor=0b0b0f&label=release&cacheSeconds=3600)](https://github.com/nathanhambleton1/eave/releases/latest)
[![macOS 26 or later](https://img.shields.io/badge/macOS-26_or_later-5b3a9e?style=flat-square&labelColor=0b0b0f)](#install)
[![Swift](https://img.shields.io/badge/Swift-SwiftUI_%2B_AppKit-ff9d5c?style=flat-square&labelColor=0b0b0f)](#build-it-yourself)
[![MIT license](https://img.shields.io/badge/license-MIT-d9568c?style=flat-square&labelColor=0b0b0f)](LICENSE)

[**Install**](#install) &nbsp;·&nbsp; [Watch](#see-it-in-49-seconds) &nbsp;·&nbsp; [What it does](#what-it-does) &nbsp;·&nbsp; [Keys](#keys) &nbsp;·&nbsp; [Privacy](#privacy) &nbsp;·&nbsp; [Build it](#build-it-yourself)

<img src="docs/tour.webp" width="100%" alt="The notch leans towards the mouse, and when they touch a glass panel pours out of it, then moves through home, clipboard, shelf and system before going back in.">

</div>

## See it in 49 seconds

*What's the notch even for?*

<div align="center">

https://github.com/user-attachments/assets/a6f88d82-64d0-46c9-8740-561ee170e281

<sub>[Full quality, 1080 × 1920](https://github.com/nathanhambleton1/eave/releases/download/v1.1.2/Eave-launch-video.mp4) &nbsp;·&nbsp; Music: "Let's Move" by Michael Ramir C., from [Mixkit](https://mixkit.co/free-stock-music/)</sub>

</div>

## Install

Paste this into Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/nathanhambleton1/eave/main/install.sh | bash
```

It downloads the [latest release](https://github.com/nathanhambleton1/eave/releases/latest), checks it, puts it in Applications and opens it.
Run it again whenever you want to update. Eave opens at login from then on, and there's a switch for that in its settings.

It needs **macOS 26 or later**. A Mac without a notch works too: the panel comes down from the top of the screen instead.

<details>
<summary><b>Rather not use Terminal?</b></summary>
<br>

1. Download **Eave.zip** from the [latest release](https://github.com/nathanhambleton1/eave/releases/latest) and open it.
2. Drag **Eave** into **Applications**, then open it.
3. macOS will say it can't check the app, because Eave isn't registered with Apple. Close that message, go to
   **System Settings › Privacy & Security**, scroll down and click **Open Anyway**. It only asks once per download.

</details>

**To search with ⌘space,** turn off Spotlight's shortcut in **System Settings › Keyboard › Keyboard Shortcuts › Spotlight**.
Until then it's **⌥space**, so the two never open together. The same goes for Raycast and Alfred: Eave takes over ⌘space by itself when they quit.

## What it does

### A notch that notices you

Bring the mouse close and the notch leans out to meet it, like slime, and follows it around. It opens when you touch it, not before.

<div align="center"><img src="docs/reach.webp" width="520" alt="The mouse circles the closed notch, and the nearest part of the notch's edge stretches towards it and follows along."></div>

### Search, from anywhere

Press **⌘space** (or ⌥space, [while something else has it](#install)). Apps, files, System Settings pages, sums, conversions, web addresses, and commands such as *lock*, *sleep*, *dark mode* and *quit safari*.

<img src="docs/search.webp" width="100%" alt="Command-space opens search. Typing finds apps and files, works out 15% of 240, converts 10 km to miles, and offers to switch dark mode.">

### A shelf in the notch

Drag files, pictures, links or text onto the notch to put them down for a moment. Drag them out wherever they're needed. The files themselves never move.

<img src="docs/shelf.webp" width="100%" alt="A picture is dragged from the desktop to the notch. The panel opens to catch it, and it joins the shelf.">

### And everything else

<table>
<tr>
<td width="50%" valign="top"><img src="docs/home.webp" alt="Home: album cover, song, playback buttons and small meters"><br>
<b>Home.</b> Play, skip, shuffle and scrub in Spotify or Apple Music, with processor, graphics, memory and network at a glance.</td>
<td width="50%" valign="top"><img src="docs/system.webp" alt="System: detailed meters and the busiest apps"><br>
<b>System.</b> The same readings in detail, and which apps are using the most, with a button to quit them.</td>
</tr>
<tr>
<td valign="top"><img src="docs/clipboard.webp" alt="Clipboard: a list of recent copies, one of them pinned"><br>
<b>Clipboard.</b> The last 200 things you copied, or as many as you like: text, links, pictures and files. Click to copy one again, pin the ones you keep needing, or drag them out.</td>
<td valign="top"><img src="docs/settings.webp" alt="Settings: the accent color, with a dot for each month, and how dark the glass is"><br>
<b>Settings.</b> Your own colors, how much is remembered and for how long, how it opens, and how fast it moves. [All of them](#make-it-yours).</td>
</tr>
</table>

While something plays, the closed notch shows its cover on one side and dancing bars on the other.

<div align="center"><img src="docs/music.webp" width="520" alt="The closed notch with an album cover on the left and dancing bars on the right"></div>

**Music needs one OK from you.** The first time, open the panel and click *allow*, then agree when macOS asks. It asks again after an update.

## Make it yours

Everything is in the settings, under the gear or <kbd>⌘</kbd> <kbd>,</kbd>. Leave them alone and Eave stays just as it comes.

| Page | What you can change |
| --- | --- |
| **general** | Opening at login, the tab it opens to, which tabs there are, the tap you feel on a trackpad |
| **look** | The accent: by month, by season (north or south), from macOS, or your own, from sliders, a copied code or anything on the screen. How dark the glass is |
| **notch** | Whether it opens by itself, how long it waits before opening and closing, leaning, music beside it |
| **clipboard** | How many copies are kept, for how long, how much room pictures get, and apps to leave out |
| **shelf** | How many things it holds, for how long, and how much room copies get |
| **search** | The shortcut, finding files, the web search, forgetting what it has learned |
| **speed** | How fast it moves, how often it measures and checks, and doing less in Low Power Mode |

Anything that would throw something away says how much first, and waits for a second click. Pinned copies are never forgotten by themselves.

## Keys

| Key | Does |
| --- | --- |
| <kbd>⌘</kbd> <kbd>space</kbd> | Open or close search |
| <kbd>↑</kbd> <kbd>↓</kbd> then <kbd>return</kbd> | Choose, then open. In the clipboard, return copies |
| <kbd>⌘</kbd> <kbd>return</kbd> | Show the file in the Finder |
| <kbd>⌘</kbd> <kbd>1</kbd> to <kbd>4</kbd> | Home, clipboard, shelf, system, or whichever tabs you've kept |
| <kbd>⌘</kbd> <kbd>,</kbd> | Settings |
| <kbd>esc</kbd> | Clear what's typed, then close |

Links work too, from Shortcuts or anywhere else: `eave://clipboard`, or `home`, `shelf`, `system`, `settings` and `search?q=notes`.

## Light on your Mac

Closed, Eave does next to nothing, music or no music: about 0.05% of one processor core on an M2 MacBook Air. macOS says when
the mouse comes near, players announce their own song changes, the bars are run by the system's own animation engine, and
readings are only taken while they're on screen. The one thing that repeats is checking whether something was copied, because
macOS has no notice for that, and even that slows down while you're away.

Opening and closing are drawn by the graphics chip, and anything slow is asked for in the background, so nothing holds up the
animation. You can measure it on your own Mac:

```bash
/Applications/Eave.app/Contents/MacOS/Eave --benchmark
```

It opens and closes the panel by itself for a minute, with made-up contents, then prints how many frames came late.

## Privacy

- Everything stays on your Mac, in `~/Library/Application Support/Eave`, readable only by your account.
- Anything a password manager marks as private is never kept. You can name other apps to leave out, have copies forgotten after a day, a week or a month, or turn the history off.
- There's no account and no tracking. The only things Eave fetches from the internet by itself are album covers, from Spotify.

**To remove it,** quit Eave from its settings and put it in the Trash. Delete the folder above as well to clear your history.

## Twelve colors a year

The accent changes with the month. It can also follow the seasons, or macOS, or be [any color you like](#make-it-yours).

<div align="center"><img src="docs/accents.svg" width="840" alt="The accent color for each month, from January's ice blue to December's coral"></div>

## Build it yourself

With Xcode installed:

```bash
git clone https://github.com/nathanhambleton1/eave.git
cd eave
./build.sh
```

That builds the app, puts it in Applications and opens it. If you have an Apple Development certificate it's used, which lets
macOS remember your permissions between builds.

```bash
# The tests. They use throwaway storage, never your real history.
swift test --scratch-path ~/Library/Caches/com.hambleton.eave.build/tests

# Film every picture on this page again, from the real app.
docs/film.sh
```

| Where | What |
| --- | --- |
| [`Motion.swift`](Sources/Eave/Motion.swift) | The springs that make the glass pour |
| [`NotchShape.swift`](Sources/Eave/NotchShape.swift) | The outline, the drop hanging from it, and how it leans towards the mouse |
| [`NotchController.swift`](Sources/Eave/NotchController.swift) | When it opens and closes |
| [`Search/`](Sources/Eave/Search) | The launcher |
| [`TypingField.swift`](Sources/Eave/TypingField.swift) | The text field, which keeps still while the glass moves |
| [`Showcase.swift`](Sources/Eave/Showcase.swift) | The film crew |
| [`Benchmark.swift`](Sources/Eave/Benchmark.swift) | The stopwatch |

Something not working? `/Applications/Eave.app/Contents/MacOS/Eave --status` says what macOS is allowing, and
[issues](https://github.com/nathanhambleton1/eave/issues) are open.

## License

[MIT](LICENSE). Use it, change it and share it, as long as the copyright notice stays with it.
The music in the launch video isn't part of that: it's under [Mixkit's own license](https://mixkit.co/license/#musicFree).

---

<div align="center">
<sub>The look comes from <a href="https://nathanham.tech">nathanham.tech</a>: black, monospaced, and a <code>></code> prompt. Every song, file and copy pictured here is made up.<br>
Eave isn't affiliated with Apple, Spotify, Raycast or Alfred.</sub>
</div>
