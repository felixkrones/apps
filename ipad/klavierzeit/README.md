# Klavierzeit

Learn piano on the iPad. You start with real songs from the first lesson, the app listens to your piano and waits for the right key. Native app in SwiftUI, German user interface, no account, no ads, no internet needed. Works in landscape and portrait.

![Sheet music of a Chopin prelude](screenshot.jpg)

## What it does

- **Course:** 23 lessons, from the first notes to longer pieces with both hands and the pedal. Short theory pages in between explain fingering, chord symbols, clefs, scales and more. Start where you stopped, or jump to any step.
- **58 built-in pieces:** Pop, quiet piano music, classical music, songs and exercises. All are in the public domain or were written for the app.
- **Three ways to play:** Listen ("Anhören"), practise at your own speed ("Üben"), or play in tempo with a backing band and earn stars ("Im Tempo"). Drag the notes and tap one to start from there.
- **Pedal:** Shows when to press, change and release the sustain pedal, and checks it if the piano is connected.
- **Reading aloud and voice control:** In a lesson, the app can read the texts to you with the best German voice on the iPad, and you can say "Weiter" instead of tapping the button.
- **Only the notes ("Noten"):** Shows the sheet music page by page. If "Automatisch umblättern" is on, the app follows your playing and turns the pages for you. Wrong or missed notes are fine. "Start" lets the band, the other hand and the metronome play along in tempo.
- **Import:** MIDI and MusicXML files, each also in an easy version.
- **Profiles and statistics:** Separate progress for everyone who plays, minutes per day and most played pieces.

## Connect a piano

- **Bluetooth or USB:** Works with digital pianos that support MIDI.
- **Without a cable:** The app listens through the microphone. This is less precise with chords and background noise, and the pedal is not recognised.

## Build

You need a Mac with Xcode 16 or newer and an iPad with iPadOS 18 or newer.

```bash
cd ipad/klavierzeit
sh tools/hole_klaenge.sh        # downloads the sounds once (32 MB, not in git)
open Klavierzeit.xcodeproj
```

1. Create the file `Config/Signing.local.xcconfig` with the line `DEVELOPMENT_TEAM = ABCDE12345` and your own team ID. It stays out of git. Change the bundle identifier if Xcode asks for it.
2. Connect the iPad by USB-C, allow the connection and turn on the developer mode (Settings, Privacy & Security).
3. Select the iPad at the top and press Run.

## Test

Press Cmd+U in Xcode, or:

```bash
xcodebuild test -project Klavierzeit.xcodeproj -scheme Klavierzeit \
  -destination 'platform=iOS Simulator,name=iPad Air 13-inch (M3)'
```

## Add pieces

Write the piece as text in `tools/songs/*.txt` (the format is explained at the top of `tools/build_songs.py`), then run:

```bash
python3 tools/build_songs.py && python3 tools/kurs.py
```

Please add only music that is in the public domain or your own. Bought pieces can be imported in the app. They must not be committed, `gekauft.json` and `tools/gekauft` are ignored by git for this reason.

## Files

| File | Content |
|---|---|
| `Score.swift` | Data model, German note names, easy version of a piece |
| `Practice.swift` | Practice engine: Clock, waiting, scoring, pedal |
| `Engraving.swift` | Draws the notes with the font Bravura, as a running band or in lines |
| `Follower.swift`, `SheetView.swift` | Finds the position while you play, sheet music with page turning |
| `Backing.swift`, `Sound.swift` | Backing band from chord symbols, sound |
| `MIDIInput.swift`, `MicInput.swift` | Keys from the piano, note detection with the microphone |
| `Import.swift` | MIDI, MusicXML, MXL |
| `PlayerView.swift`, `KeyboardView.swift` | Player |
| `HomeView.swift`, `OverviewView.swift`, `CourseView.swift`, `PiecesView.swift`, `StatsView.swift` | Header and the four main pages |
| `LessonView.swift`, `ProfilesView.swift`, `SettingsView.swift` | Lesson, profiles, settings |
| `Voice.swift` | Reading aloud and voice control |
| `Library.swift` | Pieces, course, progress per profile |

Names in the code and comments are in German.
