# Changelog

Every notable change to ILoveNotch, newest first. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

Each version's section is also its release notes: `make release` puts it on the
GitHub release and in the app's update prompt. Changes go under **Unreleased**
as they land, written for the people who use the app
([CONTRIBUTING.md](CONTRIBUTING.md#versioning-and-releases)).

## [Unreleased]

### Added

- The Agents tab tracks activity from the Antigravity app, IDE, and CLI after you connect it.
- Calendar settings now include a Chinese guide to generating a Feishu CalDAV account and adding it to your Mac to see Feishu events in the notch.
- The Performance tab shows CPU, memory, and GPU usage trends, with a list of the top CPU and memory consumers.

### Fixed

- Connected Codex sessions can appear in Agents while they are already running.
- Antigravity quota refresh tries the remaining sign-in clients when a token belongs to a different client, preventing a valid login from appearing expired.
- The compact player can start on macOS Sonoma with ad-hoc signing. Its update button opens the fork’s GitHub releases.

### Changed

- Each Agents row shows its provider and, when available, the Codex conversation title. Arrows open the exact desktop Codex conversation or the associated app.
- The closed player wraps its black background around the cover and playback control. When the track changes, its title unfolds below at the same width. Hover over the bars to see Pause and move away to bring the bars back. While paused, Play stays visible.

## [2.0.0] - 2026-11-20

ILoveNotch 2.0 redraws every tab and adds ten themes that reach into each one, a teleprompter, and a Home tab you arrange yourself.

### Added

- **A Home tab you arrange.** Music, what's next today, your tasks, your AI plan, a timer, and your script as tiles, each opening its tab, with buttons that work right on the tile. Edit it from the pencil in the corner or a tile's menu: remove tiles, drag one onto another to reorder, and add your latest note, recent copies, favorite shortcuts, or network speed. More tiles than fit go on pages you swipe through. It starts off: turn it on in Settings or the app drawer.
- **A teleprompter in the notch.** The new Prompter tab puts your script just under the camera, with what you've read dimmed and the next word lit. It can follow your voice, recognized on your Mac and never sent anywhere, scroll at a steady 0.5× to 3×, or move on only while you speak. Paste your script, or import a text or Markdown file or a PowerPoint deck's speaker notes. Flip it for teleprompter glass, and pause from any app with Control-Option-P. While a script is up, the notch stays out of screen sharing, and the closed notch shows how long is left. Turn it on in Settings › Prompter. The microphone is asked for the first time you need it.
- **Themes reach every tab.** Each look now draws the icons inside the tabs from its own set, and its own buttons, fields, cards, and selection: ink outlines and an underline in Paper, hard shadows in Brutal, green brackets in Terminal, dark wells and a lit dot in Hi-Fi. Pick one in Settings › Appearance from previews drawn in each theme's own look.
- **Hi-Fi.** A black faceplate with an amber display in VT323: the track, the seek line, and an LED waveform glowing behind glass, silver keys, and two VU meters whose needles swing with the music. Pick amber, green, red, or ice blue in Settings › Appearance.
- **Terminal.** Phosphor green on black in IBM Plex Mono, pixel icons, tabs numbered like a shell's windows, and a text-mode player: the cover drawn in characters, the track as key and value lines, and bracketed buttons over a dashed seek line and an LED waveform.
- **Bento.** Bold Bricolage Grotesque titles over Inter, two-tone Phosphor icons, a tomato accent, and Home's cards in peach, butter, mint, and lilac.
- **Island.** All black like the camera housing, with rounder corners, Apple's own symbols in the tab row, and an orange accent. The player still glows with the album's colors.
- **Glass, refreshed.** Liquid Glass below a black band across the camera, thin line icons, rounder corners, and white for the accent. Tabs show their names when they all fit.
- **Aurora.** A black notch lit from its edges in pink, violet, cyan, and amber, with the same colors running along the seek wave and the waveform, and Geist type. Settings › Appearance sets how strong the glow is.
- **Cozy.** Warm cocoa with cream text in rounded Nunito, soft rounded icons, a coral wave, and a little heart-eyed notch at the head of the tabs.
- **Brutal.** A white sheet of graph paper with heavy black outlines and hard shadows, Archivo Black for titles, bold line icons, a dashed seek line with a yellow head, and square black bars.
- **Matrix.** Dot-matrix type, a faint grid of dots, a seek line and waveform made of dots and lit segments, and one red accent.
- **Paper, a light theme.** Pick it in Settings › Appearance: dark ink on a cream sheet that fills the open notch, track names in the Newsreader serif, and four accents to choose from. The prompter marks the word you're on with a highlighter. Closed, the notch stays black.

### Changed

- **Music** leads with the cover, with Up next, lyrics, and the output a click away, and a live waveform that moves with the sound.
- **Clipboard** is a board of cards that scrolls down, each sized by what it holds: images fill their card, links show their site, colors show a swatch. Give any card a color of its own.
- **Calendar** puts the week across the top with a dot for each busy day. Pick a day to see its events, the next one with its countdown and Join, and your tasks beside them on every day. Click a task to open it in Tasks.
- **Tasks** are three columns, Today, Upcoming, and Done, with the task due now grown, Done and Snooze 10 min on it. Drag a card to finish it, move it to another day, or reorder. Click a card to see all of it: the whole title, its notes, and the full due date.
- **Notes** list beside the open note, which reads as formatted Markdown with checkboxes you tick. On macOS 26 the formatting shows as you type.
- **Timer** is a dial, with the presets around it like the hours on a clock. Pick another to swap a running timer, and ⌘Z brings the old one back.
- **Shelf** shows your files as thumbnail tiles over one bar: pick some to send by AirDrop or Quick Share, copy, or preview with Space.
- **Shortcuts** keeps four favorites as pads beside a log of recent runs, with Stop for a running shortcut, Retry for a failed one, and a click to copy what it returned.
- **Network** keeps a ledger of today, this week, and this month beside a page of bars for any day, week, month, or year, with the live speed in one strip on top.
- **Sound** is a mixer desk: a fader for each app playing sound, beside the master and the outputs, each saying how it connects.
- **Mirror** is a round mirror in a ring light you can brighten and warm, with framing guides. Or show the camera across the whole notch.
- **Agents** is a timeline of what Claude Code and Codex did, newest first, with Open Terminal on an agent that needs you. Project names show in full.
- **Prompter** reads in a band under the camera, the word you're on lit in the theme's own style, and you can click any word to carry on from there.

### Fixed

- **The now-playing tab beside the camera hides after 10 seconds.** A film playing in a browser kept its name over the notch the whole time, even in full screen. It now comes back for 10 seconds when the track, cover, or play/pause changes.

### Removed

- **Tasks' Completed section.** Done now shows what you finished today; your older completed tasks stay in Reminders.

## [1.5.1] - 2026-11-11

ILoveNotch 1.5.1 keeps the Media tab following Chrome and other apps, instead of getting stuck on the last track.

### Fixed

- **The Media tab no longer gets stuck on a browser's track.** If the helper that reads what's playing stopped, the player kept showing the last track from Chrome or another app as playing, with buttons that did nothing, until you relaunched ILoveNotch. Now the helper starts again by itself. If it can't, the stale track clears.

## [1.5.0] - 2026-11-04

ILoveNotch 1.5 comes from your feedback: edit the tab row right in All Apps, put your tasks in your own order, and paste with ⌘V.

### Added

- **Put your tasks in your own order.** Drag a task onto another in the same section to move it there; that section keeps your order, and new tasks join its end, as in Reminders. Sections you never rearrange stay soonest due first.

### Changed

- **Edit the tab row right in All Apps.** Edit no longer opens another screen: the tabs wiggle where they are, each with a minus to keep it in the drawer, the apps off the row get a plus, and Edit turns into Done.

### Fixed

- **⌘V pastes in the notch.** Paste, copy, cut, select all, undo, and redo now work in every text field, in the notch and in Settings.

## [1.4.0] - 2026-10-09

ILoveNotch 1.4 makes the Media tab a fuller player: shuffle and repeat, Music's up next, the cover in the closed notch, and controls that work in the App Store edition too.

### Added

- **Shuffle and repeat in the Media tab**, lit in the cover's color while on: repeat goes from off to all to this track. They work in Music, Spotify, and other players that report them, and podcasts and audiobooks get 15-second skips in place of next and previous.
- **Up next in Music, recently played in Spotify.** The list button shows what Music plays after this track; click one to play it. Spotify keeps its queue to itself, so its list holds the tracks you've played, to play again.
- **Music's lyrics**, when the track has lyrics saved with it.
- **What's playing in the closed notch.** The cover and title stay beside the camera while music plays, and for a minute after it pauses. Turn it off in Settings › Media.
- **Output and volume from the player.** Switch speakers, headphones, or AirPods, and set the Mac's volume and the player's own, without leaving the Media tab (GitHub build, with the Sound tab on).
- **Swipe to skip.** Two fingers sideways across the player go to the next track or the one before.
- **Media controls in the App Store edition.** Play, pause, skip, seek, shuffle, and repeat now work for Music and Spotify, and Music's cover shows.

macOS asks once before ILoveNotch controls Music or Spotify this way (Privacy & Security › Automation), the first time you press one of these buttons.

## [1.3.0] - 2026-10-02

ILoveNotch 1.3 puts the tabs on Liquid Glass with new icons, lets you select and clear clipboard items, and no longer quits as it opens when a reminder is due.

### Added

- **Select and clear in the Clipboard tab.** Select ticks items to delete together, favorites included, with Select All for what the search shows. Clear deletes everything but favorites, after asking once more.

### Changed

- **Tabs in Liquid Glass, with new icons.** The tab row, All Apps, and the pin with Settings sit on glass, the way macOS 26 draws a toolbar. The notch's icons are now from Tabler Icons, drawn on one grid with one stroke, so every tab looks the same size, and the Network tab is a UFO, beaming your data up and down.

### Fixed

- ILoveNotch no longer quits as it opens when a reminder with a time is due within a day.

## [1.2.0] - 2026-09-28

ILoveNotch 1.2 turns each app's volume up or down, shows your network speed, puts the tabs in your order, and lays Settings out like System Settings.

### Added

- **Sound tab.** Every app playing sound gets a fader of its own, with its icon, to turn it down or mute it, beside your output's and microphone's volume. Switch between your speakers, headphones, AirPods, AirPlay, and displays with a click. Hovering the volume in the closed notch opens the tab.
- **Network tab.** Your download and upload speed as it happens, over a graph of the last minute, and how much you've moved by the hour, day, or month. A big download shows its speed beside the notch, then how much it moved. If you used NetSpeed, its history comes along.
- **Tabs in your order.** Drag the tabs into your own order right in the notch, and keep the ones you use less in the app drawer.
- **App drawer.** The grid button after the tabs opens every tab as a grid, like Launchpad, the ones you've turned off included.
- **About and What's New** in the menu bar item.

### Changed

- **Settings, redesigned.** Laid out like System Settings: a sidebar with a page for each part of the app and each tab, marked with colored icons, and each tab's switch at the top of its page. Pick the theme from previews of the notch.
- The menu bar item's menu has symbols, like the system's own menus.
- Reset to Defaults asks before it resets.
- AI Usage reads large session logs with a fraction of the memory: an 80 MB log peaks at 6 MB, not 120 MB.

### Fixed

- On a display without a notch, the notch no longer sits on top of a full-screen app.

## [1.1.0] - 2026-09-27

ILoveNotch 1.1 shares with Android phones, opens in Liquid Glass, remembers what you copy, and puts a notch on every display.

### Added

- **Quick Share with Android.** Send shelf files to an Android phone, and accept files and links from one right in the notch, over your Wi-Fi. Receiving stays off until you turn it on.
- **Liquid Glass.** On macOS 26, the open notch can be glass instead of black: Settings › General › Theme.
- **A notch on every display.** Displays without a notch get one drawn inside the menu bar, or a floating pill.
- **Open it from any app.** Press ⌃⌥O; press it again or Escape to close.
- **Clipboard history.** Search what you've copied (text, links, images, and files) with ⌃⌥V, and keep favorites. It's off until you turn it on, and it skips passwords and anything marked private.
- **Agent status.** The notch tells you when Claude Code or Codex needs your approval or finishes, and the new Agents tab takes you back to its terminal.
- **Join calls.** A Join button for Zoom, Google Meet, Teams, Webex, and FaceTime, with a countdown in the closed notch for the five minutes before a call starts.
- **Keep Awake.** Keep your Mac from sleeping for a while, or until you turn it off, from the Timer tab.
- **Show in Notch.** Put your own message in the notch from a Shortcuts action or an `ilovenotch://show` link.
- **Tasks, Calendar, and Notes, rebuilt.** Add reminders and events in plain words ("Lunch tomorrow 1pm"), group tasks by date or list, see today's tasks next to your events, and edit or delete events in place. Notes are Markdown files named after their first line, and they can live anywhere, iCloud Drive included.

### Changed

- A timer, Keep Awake, or an upcoming call stays in the closed notch until it ends, with its icon and text side by side.
- The open notch can shrink to 414 × 200, and every tab still fits.
- Notes search tucks into its icon, and the color swatches unfold from the color dot.
- AI Usage cards fit any notch size.

### Fixed

- Renaming a task now takes your typing.
- A Quick Share transfer the other side cancels now says "Cancelled", not "Lost the connection".

## [1.0.0] - 2026-09-24

The first release of ILoveNotch: your MacBook's notch, finally useful.

### Added

- **The notch.** Opens when you hover it, click it, or pull down with two fingers, and closes when you move away. Pick how it opens and closes, resize it from its corner, and pin it open.
- **Media.** What's playing in any app, with artwork, controls, a seek bar, and a live waveform.
- **Shelf.** Drop files on the notch, then drag them out, preview them with Quick Look, or AirDrop them.
- **Calendar and Tasks.** Today's events, and your Reminders, synced with your iPhone.
- **Notes, Shortcuts, and Timer.** Quick notes, your shortcuts one click away, and a timer and a stopwatch with laps.
- **Mirror.** Your camera, only while its tab is open.
- **AI Usage.** How much of your Claude, Codex, Cursor, Copilot, and other AI plans you've used, with reset countdowns.
- **System activities.** Volume, charging and battery, and Bluetooth accessory batteries show briefly in the notch.
- Signed and notarized by Apple, with updates through Sparkle, and on Homebrew: `brew install --cask niyamvora/tap/ilovenotch`.

[Unreleased]: https://github.com/niyamvora/ILoveNotch/compare/v2.0.0...HEAD
[2.0.0]: https://github.com/niyamvora/ILoveNotch/compare/v1.5.1...v2.0.0
[1.5.1]: https://github.com/niyamvora/ILoveNotch/compare/v1.5.0...v1.5.1
[1.5.0]: https://github.com/niyamvora/ILoveNotch/compare/v1.4.0...v1.5.0
[1.4.0]: https://github.com/niyamvora/ILoveNotch/compare/v1.3.0...v1.4.0
[1.3.0]: https://github.com/niyamvora/ILoveNotch/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/niyamvora/ILoveNotch/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/niyamvora/ILoveNotch/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/niyamvora/ILoveNotch/releases/tag/v1.0.0
