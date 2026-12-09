# Music & focus

Open it with the ♪ button on the mini bar (compact card) or the **Music** tab.

## How it connects

| Source | Control | Now playing |
| --- | --- | --- |
| **Spotify** (desktop app) | AppleScript: play/pause/next/previous, volume, play a playlist URI | Track and artist |
| **YouTube Music** | Opens the style in your browser; pause/skip use the system media keys | — (macOS no longer lets apps read other apps' Now Playing) |

No accounts, tokens or API keys: MahaBuddy only drives the apps you already have. Spotify asks for the macOS **Automation** permission the first time you use the panel (System Settings ▸ Privacy ▸ Automation). Until you open the music UI, MahaBuddy never talks to Spotify.

## Styles

Lo-fi, Study, Jazz, Background jazz, Piano, Deep focus, Chill, Ambient, Synthwave. Spotify styles are public playlists; YouTube styles are live radios or YouTube Music searches. Edit `musicPresets` in `Sources/Music.swift` to add yours.

## Pet

- The pet nods and floats ♪ while music plays, and its affection slowly rises.
- Ask it: "toca lofi", "pausa", "próxima", "o que está tocando?".

## Focus timer (Pomodoro)

15/25/45/60 minutes, then a 5-minute break. The pet works with you (working mood); a finished session gives +15 XP, +3 coins and a happy pet.

## Optional: automatic music

*Play music automatically while Claude is working*: after Claude has been working for 20 s the chosen style starts; one minute after it stops, the music pauses — only if MahaBuddy was the one that started it. Off by default.
