# Mute Ad Spot

A macOS menu bar app that mutes the Spotify desktop app while an ad plays and restores your volume when the ad ends. Hover over the speaker icon to see what Spotify is doing.

Based on the polling approach of [Spotify-AdBlocker](https://github.com/mahi97/Spotify-AdBlocker): a track whose Spotify URL contains `:ad:` is an ad.

## Build and install

Requires the Xcode command line tools (`swiftc`, `iconutil`, `codesign`).

```bash
./build.sh            # builds "build/Mute Ad Spot.app"
./build.sh --install  # also copies it to ~/Applications
```

## First launch

1. Open the app with Spotify running. It has no window or Dock icon.
2. Click **Allow** when macOS asks to let Mute Ad Spot control Spotify.
3. If the icon does not appear, open System Settings > Menu Bar > Allow in the Menu Bar and turn on Mute Ad Spot.

The menu has help items for both permissions and an **Open Log** item. The log is at `~/Library/Logs/MuteAdSpot.log`.

To reset the Automation permission:

```bash
tccutil reset AppleEvents com.bgoad.MuteAdSpot
```

## Menu bar icon

| Icon | Meaning |
|---|---|
| Disc with a speaker and sound waves | Spotify is playing |
| Disc with a speaker and × | An ad is muted |
| Dimmed | Spotify is paused, stopped or not running, or permission is missing |
