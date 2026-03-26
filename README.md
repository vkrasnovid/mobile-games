# 🎮 Mobile Games Collection

10 maximally addictive mobile games built with Flutter. Each game has unique mechanics and visual style — no two games look or feel alike.

## Games

| # | Game | Mechanic | Visual Style | APK |
|---|------|----------|-------------|-----|
| 1 | **Pulse Tap** | Timing/rhythm — tap on the beat | Neon cyberpunk (magenta/cyan) | [Download](apks/pulse_tap.apk) |
| 2 | **Gravity Flip** | Tap to flip gravity, dodge spikes | Neon gradient (purple→orange) | [Download](apks/gravity_flip.apk) |
| 3 | **Chain Blast** | Place bomb, trigger chain reactions | Dark bg, glowing pastel orbs | [Download](apks/chain_blast.apk) |
| 4 | **Slice Stack** | Precision-stack sliding platforms | Isometric sunset palette | [Download](apks/slice_stack.apk) |
| 5 | **Void** | Navigate dot through ink maze | Minimalist black & white | [Download](apks/void_game.apk) |
| 6 | **Merge Nova** | Merge celestial bodies (2048-style) | Deep space, glowing planets | [Download](apks/merge_nova.apk) |
| 7 | **Shadow Match** | Rotate shapes to match shadows | Monochrome paper-craft | [Download](apks/shadow_match.apk) |
| 8 | **Color Surge** | Jump through matching color wheel | 4 vivid colors on black | [Download](apks/color_surge.apk) |
| 9 | **Rebound** | Aim & ricochet ball to collect coins | Synthwave neon trails | [Download](apks/rebound.apk) |
| 10 | **Scrawl** | Draw platforms under falling stick figure | Notebook paper, ballpoint pen | [Download](apks/scrawl.apk) |

## Tech Stack

- **Framework:** Flutter 3.41.5 (Dart 3.11.3)
- **Platform:** Android (APKs included), iOS-ready
- **Dependencies:** `shared_preferences` for high scores
- **Architecture:** Single-file games, no external assets (all procedural)

## Install APKs

1. Download any `.apk` file from the `apks/` directory
2. Transfer to your Android device
3. Enable "Install from unknown sources" in settings
4. Tap the APK to install

## Build from Source

```bash
cd <game_name>
flutter pub get
flutter build apk --release
```

## Game Details

### 1. Pulse Tap 🎵
A circle pulses to a beat. Tap at the exact peak for combos. BPM escalates with your score. Miss and the circle shrinks — game over when it disappears.

### 2. Gravity Flip 🔄
Endless runner where you control gravity, not the character. Tap to flip between ceiling and floor. Dodge geometric spikes as speed increases.

### 3. Chain Blast 💥
Grid of colored orbs. Place a bomb and watch chain reactions cascade. Hunt for the perfect placement that clears the entire board.

### 4. Slice Stack 🏗️
Stack platforms with precision timing. Overhanging parts get sliced off. Consecutive perfect drops make your platform grow. How high can you build?

### 5. Void ⚫
A white dot in an ink maze that draws itself around you. The faster you move, the more points — but also more walls. Pure minimalism.

### 6. Merge Nova 🪐
Merge asteroids into moons, planets, gas giants, stars, and finally — a supernova that clears the board. 2048 meets deep space.

### 7. Shadow Match 🔲
A shape and its shadow. Rotate and flip until they match — before time runs out. Shapes get increasingly complex. Spatial reasoning challenge.

### 8. Color Surge 🌈
Your ball must pass through the matching color on spinning wheels. Ball color changes after each gate. One wrong segment = death.

### 9. Rebound 🏓
Aim a ball to ricochet off walls and collect every coin in one shot. Physics puzzle meets geometry satisfaction. 50 procedural levels.

### 10. Scrawl ✏️
A stick figure falls. Draw platforms with your finger to catch them. Lines fade after 3 seconds. Creative, emergent, and endlessly replayable.

## License

MIT
