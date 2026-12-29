<p align="center"><img src="docs/icon.png" width="128" alt="LoLClip icon"></p>

# LoLClip

Automatic League of Legends highlight clips on macOS.

Leave LoLClip open, play, and when the match ends your kills, deaths, multikills and objective fights are waiting as short video files. It is a small native app for the Mac, where the usual Windows clipping tools do not run.

<p align="center">
  <img src="docs/main-window.png" width="520" alt="LoLClip main window showing a recording in progress">
</p>

> **Status:** new project, working in real matches on an Apple silicon MacBook Air. Bug reports are welcome in the issues.

## How it works

- **Events** come from Riot's official [Live Client Data API](https://developer.riotgames.com/docs/lol#game-client-api), which the game serves on `127.0.0.1:2999` during a match.
- **Video and game audio** are captured with Apple's ScreenCaptureKit and encoded in hardware.
- The whole match is recorded to a temporary file. When the match ends, LoLClip cuts a clip around each event and deletes the full recording.

LoLClip does not inject into the game, read its memory, or draw an overlay.

## Features

- Clips for kills, deaths, assists, double to penta kills, first blood, aces, dragon / baron / herald (steals are labelled), and optionally turrets and inhibitors
- Events close together are merged into one clip, named after the best one: `2026-01-05_213045_Ahri_12m34s_TripleKill.mp4`
- A global hotkey (default `ctrl+opt+c`) saves the last 30 seconds, for plays the game does not report
- Records only League's windows and audio by default, so notifications and voice chat stay out of your clips; whole-screen capture is one setting away
- Dock badge while recording, live event log, settings window
- English and Traditional Chinese interface, following the system language
- Also runs as a command-line tool

## Requirements

- macOS 15 or later
- Swift toolchain to build: Xcode, or the Command Line Tools (`xcode-select --install`)
- Optional: [ffmpeg](https://ffmpeg.org) (`brew install ffmpeg`) for control over clip bitrate. Without it LoLClip cuts clips with the system's own exporter.

## Install

There is no prebuilt download yet; build it from source:

```sh
git clone https://github.com/Benleung0523/LoLClip.git
cd LoLClip
./build-app.sh --install     # builds LoLClip.app and copies it to /Applications
```

Open LoLClip. The first time, macOS asks for the **Screen & System Audio Recording** permission: turn LoLClip on in System Settings → Privacy & Security, then quit and reopen it. When the window says "Waiting for a game", you are set.

The app is signed ad hoc, and macOS ties the permission to that signature, so you grant the permission again after each rebuild.

## Using it

Open LoLClip before you play and leave it running. It starts recording when a match starts, cuts the clips when the match ends, then waits for the next one. Clips land in `~/Movies/LoLClips/<date>/`.

Quitting during a match is safe: LoLClip finishes the recording and cuts the clips first.

<p align="center">
  <img src="docs/settings.png" width="460" alt="LoLClip settings window">
</p>

| Setting | Default | Notes |
| --- | --- | --- |
| Quality | 1080p, 60 fps | 720p, 1440p and native resolution are available |
| Capture | League only | Switch to whole screen if your clips come out black or silent |
| Clip length | 15 s before, 8 s after | Per event |
| Events | All except turrets / inhibitors | |
| Manual clip | `ctrl+opt+c`, last 30 s | Modifiers `ctrl`, `opt`, `shift`, `cmd` plus a letter or digit, or a bare `f1`–`f12` |
| Keep the full match | Off | |

Settings apply from the next match. They are stored in `~/Library/Application Support/LoLClip/config.json`.

## Command line

The same binary works without the app bundle:

```sh
swift build -c release
.build/release/lolclip              # wait for matches, record, cut
.build/release/lolclip test         # record 10 s and cut one clip: checks permission and audio
.build/release/lolclip --help
```

It reads the same settings file; flags such as `--fps 30`, `--whole-screen` or `--events kill,multikill` override it for that run. The Screen Recording permission belongs to the terminal app you run it from.

## Limitations

- Only events the game reports can be clipped automatically: a dodge or an escape with no kill needs the manual hotkey.
- The full match is recorded while you play and removed afterwards, so you need free disk space for one match: about 6 GB for a 35-minute match at 1080p60.
- Only one LoLClip can run at a time (the app or the command-line tool, not both).
- If LoLClip is force-killed mid-match, that match's recording may be unreadable.
- Spectating and replays have no active player, so nothing is clipped automatically there.

## Development

```sh
swift build
swift test          # with only the Command Line Tools installed, add:
                    #   -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
```

To exercise the whole pipeline without playing a match, run a fake one:

```sh
python3 Scripts/mock-game.py &
LOLCLIP_API=http://127.0.0.1:2998 .build/release/lolclip --pre 4 --post 3
```

| File | What it does |
| --- | --- |
| `Sources/lolclip/LiveClient.swift` | Polls the Live Client Data API |
| `Sources/lolclip/Events.swift` | Decides which events matter and merges them into clips |
| `Sources/lolclip/Recorder.swift` | ScreenCaptureKit recording |
| `Sources/lolclip/Session.swift` | One recorded match, cutting, and the wait-record-cut loop |
| `Sources/lolclip/Hotkey.swift` | Global hotkey |
| `Sources/lolclip/App.swift` | Main window and settings window |
| `Sources/lolclip/main.swift` | Entry point and command-line flags |

## Legal

LoLClip isn't endorsed by Riot Games and doesn't reflect the views or opinions of Riot Games or anyone officially involved in producing or managing Riot Games properties. Riot Games and all associated properties are trademarks or registered trademarks of Riot Games, Inc.

LoLClip is an independent project and is not affiliated with any other clipping product.

## License

[MIT](LICENSE)
