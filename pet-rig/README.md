# TriFecta 桌面小宠物（吐司猫）动画母版与导出流水线

本目录存放 TriFecta 桌宠（吐司猫）的**唯一动画母版**与**确定性导出 / 瘦身打包脚本**，用于后续新增待机动作、修改画风或重新生成生产素材 `data/pet/`。

## 目录内容

- `trifecta_pet_final_preview.html`：统一运动学母版（`computeMotion()` + A 组流畅线条 SVG + B 组彩线像素 Canvas + 浏览器实时预览页）。
- `export_pet_assets.mjs`：零第三方依赖的 Node（≥ 22）无头采样脚本，调用本机 Chrome/Edge/Chromium 将 28 组动作 × 双皮肤导出为透明 PNG 序列帧与原始 `manifest.json`。
- `pack_pet_assets.swift`：基于 macOS 原生 `ImageIO` 的生产素材瘦身打包脚本，将原始 `@2x` 散装 PNG（~51 MB / 1,858 文件）压缩为 `data/pet/`（~11 MB / 67 文件）：
  - **B 组（`b3b_pixel` 彩线像素，默认）**：`290×215` 100% 无损 APNG（单切片单文件）+ `static/` PNG；
  - **A 组（`a1b_smooth` 流畅线条）**：`290×216` 原生带 Alpha `HEICS`（质量 0.90，渲染裁回 `290×215`）+ `static/` PNG。

## 后续新增动画流程

```bash
# 1. 在浏览器打开 pet-rig/trifecta_pet_final_preview.html 预览调试新动作
# 2. 导出原始序列帧到临时目录（可加 --only <clipId> 增量导出）
node pet-rig/export_pet_assets.mjs --scale 2 --out /tmp/pet_assets_export

# 3. 压缩打包至仓库 data/pet/
swift pet-rig/pack_pet_assets.swift /tmp/pet_assets_export data/pet
```

## 第三方开源致谢

本目录母版中的 5 组 AI 联动像素待机动作（`idle_collabClawd`、`idle_collabGemini`、`idle_collabDragon`、`idle_collabWhale`、`idle_collabMinis`）引用了开源项目 **Obsidian Prism**（Copyright © 2026 [RMvdesi](https://github.com/RMvdesi/obsidian-prism)，GPL-3.0-only）的像素造型数据，并保留其上游 MIT 致谢（`0DNANCY/agy-claude-style`、`wp3171216237/dsh-TUI`）。完整声明见仓库根目录 [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md)。
