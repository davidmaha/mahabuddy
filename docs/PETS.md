# Pet format

A pet is one JSON file. Drop it in `~/.claude/buddy/pets/` (or, to ship it with the app, in this repo's `pets/`) and pick it in the gear menu ▸ **Pet**. The file name (without `.json`) is its id; a pet in your folder overrides a bundled one with the same id.

```json
{
  "name": "Slime",
  "author": "you",
  "description": "A calm green blob.",
  "palette": { "o": "#17331f", "g": "#6fcf7a", "s": "#10241a" },
  "grid": [ "................", ".....oooooo.....", "..." ],
  "iconRows": 12,
  "eyes": {
    "idle": [[5,5],[5,6],[10,5],[10,6]],
    "working": [[4,5],[4,6],[9,5],[9,6]],
    "working_alt": [[5,5],[5,6],[10,5],[10,6]],
    "done": [[4,6],[5,5],[6,6]],
    "attention": [[4,5],[5,5]],
    "error": [[4,5],[6,5],[5,6]]
  }
}
```

| Field | Meaning |
| --- | --- |
| `grid` | Required. Rows of characters, one character = one pixel. Up to 40 × 40 (bigger grids are drawn with smaller pixels). Short rows are padded. |
| `palette` | Character → `#rrggbb`. `.` is always transparent; `L` is reserved (see below). |
| `L` in the grid | A "status light": takes the mood colour (grey idle, cyan working, green done, yellow attention, red error) and blinks while working. |
| `eyes` | Optional. Pixels `[x, y]` (column, row) drawn in the mood colour, per mood: `idle`, `working`, `working_alt` (second frame of the working blink), `done`, `attention`, `error`. A missing mood falls back to `idle`. |
| `iconRows` | Optional. How many top rows of the grid make the menu-bar icon (the "face"). Default: all rows. |
| `name`, `author`, `description` | Shown in the menu. |

Invalid files are ignored (see `~/.claude/buddy/buddy.log`). Keep pets original: don't reuse characters you don't own.

## Codex-format pets (spritesheets)

MahaBuddy also reads the **Codex pet package** used by the community gallery at [codex-pets.net](https://codex-pets.net): a folder (or `.zip`) with `pet.json` and `spritesheet.webp`.

```json
{ "id": "my-pet", "displayName": "My Pet", "description": "…", "spritesheetPath": "spritesheet.webp", "spriteVersionNumber": 2, "kind": "object" }
```

- The sheet is `1536 × 1872` (v1, 9 rows) or `1536 × 2288` (v2, 11 rows): 8 columns of `192 × 208` cells.
- Rows used: idle, waving, jumping, failed, running (the look-around rows are ignored). MahaBuddy maps them to its moods: idle → idle, working → running, needs you → waving, done → jumping, error → failed; *Pet* → waving, *Feed* → jumping.
- Drop the `.zip` or folder on the **Pets** tab, or put the folder in `~/.claude/buddy/pets/`. Pets already installed in `~/.codex/pets/` are listed too.
- Atlas pets support size and hue; accessories are for pixel-grid pets.

Community pets are made by third parties and some are fan art of existing characters: use them under the terms of their authors. MahaBuddy does not bundle or redistribute them.
