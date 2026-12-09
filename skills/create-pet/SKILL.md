---
name: create-pet
description: Create a new MahaBuddy pet (a small pixel-art companion) and make it available in the app. Use when the user asks to create, design or generate a pet / mascot / character for MahaBuddy, or says "create-pet".
---

# create-pet

MahaBuddy pets are single JSON files. Create one, save it, and MahaBuddy picks it up and selects it on its own.

## Steps

1. Decide the character. If the user gave a theme, use it. Otherwise base it on what you know about them (their work, hobbies, favourite things). Keep it **original**: never copy an existing character, logo or trademark. Do not ask more than one question; if in doubt, just pick something charming.
2. Design a pixel grid of **16 columns × 14 rows** (it can be up to 40×40, but 16×14 is the sweet spot). One character = one pixel.
   - `.` is transparent. `L` is a "status light" that takes the mood colour (use it for an antenna tip, a gem, etc.; optional).
   - Every other character is a colour you define in `palette` (`"x": "#rrggbb"`). Use a dark outline colour, 2–4 body colours, and a very dark "screen"/face area where the eyes go.
   - Every row must have the same length.
3. Define the eyes: pixel coordinates `[x, y]` (column, row; 0-based) drawn in the mood colour on top of the grid, for the moods `idle`, `working`, `working_alt` (second frame of the working blink), `done`, `attention`, `error`. Place them inside the face area.
4. `iconRows`: how many top rows are the "face" used for the tiny menu-bar icon (e.g. 10).
5. Save it to `~/.claude/buddy/pets/<id>.json` (`<id>` = lowercase, letters, digits and dashes). Create the folder if needed.
6. Validate: `python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print(len(d['grid']), {len(r) for r in d['grid']})" <file>` must show one single row length.
7. Tell the user the pet's name in one short sentence. MahaBuddy detects the new file and selects it automatically.

## Format

```json
{
  "name": "Mochi",
  "author": "you",
  "description": "A sleepy pixel cat.",
  "palette": { "o": "#2b1d1a", "f": "#e8c9a0", "s": "#1f1a2a" },
  "grid": [ "..oo........oo..", "...", "(14 rows of 16 characters)" ],
  "iconRows": 10,
  "eyes": {
    "idle": [[4,5],[4,6],[10,5],[10,6]],
    "working": [[4,5],[4,6],[10,5],[10,6]],
    "working_alt": [[5,5],[5,6],[11,5],[11,6]],
    "done": [[3,6],[4,5],[5,6],[9,6],[10,5],[11,6]],
    "attention": [[3,5],[4,5],[3,6],[4,6],[10,5],[11,5],[10,6],[11,6]],
    "error": [[3,5],[5,5],[4,6],[3,7],[5,7],[9,5],[11,5],[10,6],[9,7],[11,7]]
  }
}
```

Full reference: docs/PETS.md in the MahaBuddy repository.
