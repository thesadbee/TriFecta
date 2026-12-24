# Third-Party Notices & Open Source Acknowledgments

TriFecta is licensed under the **GNU General Public License v3.0 (GPL-3.0)**.
This document lists third-party open-source projects, libraries, and visual assets incorporated into or referenced by TriFecta.

---

## 1. Core Input Method Engine & Frameworks

- **Rime / librime** — Copyright © Rime Developers ([github.com/rime/librime](https://github.com/rime/librime)), BSD-3-Clause License.
- **Squirrel (鼠鬚管)** — Copyright © Rime Developers & Leo Liu ([github.com/rime/squirrel](https://github.com/rime/squirrel)), GPL-3.0 License.
- **Plum (東風破)** & Rime schema/dictionary data (`rime-prelude`, `rime-luna-pinyin`, `rime-essay`, `rime-bopomofo`, `rime-cangjie`, `rime-stroke`, `rime-terra-pinyin`, `rime-quick`, `rime-double-pinyin`, etc.) — ([github.com/rime/plum](https://github.com/rime/plum)).
- **Sparkle** — Copyright © Sparkle Project ([github.com/sparkle-project/Sparkle](https://github.com/sparkle-project/Sparkle)), MIT License.
- **Yams** — Copyright © JP Simard ([github.com/jpsim/Yams](https://github.com/jpsim/Yams)), MIT License.

---

## 2. Desktop Pet (吐司猫) AI Crossover Pixel Art — Obsidian Prism (GPL-3.0)

The following five idle crossover animation clips in TriFecta Desktop Pet (`idle_collabClawd`, `idle_collabGemini`, `idle_collabDragon`, `idle_collabWhale`, `idle_collabMinis`, built into both `b3b_pixel` and `a1b_smooth` skins and authored in `pet-rig/trifecta_pet_final_preview.html`) incorporate pixel-art mascot sprite definitions from **Obsidian Prism**:

- **Obsidian Prism（黑曜棱镜）**
  - Copyright © 2026 [RMvdesi](https://github.com/RMvdesi/obsidian-prism)
  - License: **GPL-3.0-only** (compatible with TriFecta's GPL-3.0 license)
  - Source file referenced: `dual-mascot-rig.js`
  - Pixel sprite data reused:
    1. `CLAWD_PARTS` (Claude Clawd crab) → `idle_collabClawd`
    2. `CAT_PARTS` (Gemini lavender cat) → `idle_collabGemini`
    3. `DRAGON_PARTS` & `dragonFlame1` (GPT silver-white dragon) → `idle_collabDragon`
    4. `WHALE_PARTS` & `whale_spout` (DeepSeek cobalt whale Deepy) → `idle_collabWhale`
    5. `MINI_SPRITES` (`mini_cowboy`, `mini_shades`, `mini_wizard`) → `idle_collabMinis`

### Preserved Upstream Credits from Obsidian Prism (MIT License)

- **agy-claude-style** — Copyright © [0DNANCY](https://github.com/0DNANCY/agy-claude-style), **MIT License**
  - Pixel mascot rig and animation architecture foundation.
- **dsh-TUI** — Copyright © [wp3171216237](https://github.com/wp3171216237/dsh-TUI), **MIT License**
  - DeepSeek blue whale (`Deepy`) silhouette and water-spout reference.
