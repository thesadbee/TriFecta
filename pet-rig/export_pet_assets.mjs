#!/usr/bin/env node
/**
 * TriFecta Desktop Pet — Deterministic Transparent @2x PNG Asset Exporter
 *
 * Drives the master HTML/SVG+Canvas rig (`trifecta_pet_final_preview.html`)
 * via headless Chromium/Edge CDP and exports pixel-accurate transparent PNG
 * sprite sequences + static keyframes + `manifest.json` for BOTH skins:
 *   - `a1b_smooth` (Smooth-line vector style + pixel MC/Obsidian Prism elements)
 *   - `b3b_pixel`  (Colored-outline pixel art, integer nearest-neighbor upscale)
 *
 * Usage:
 *   node export_pet_assets.mjs [--scale 2] [--html /path/to/trifecta_pet_final_preview.html] [--out /path/to/output] [--only clipA,clipB]
 *
 * Zero npm dependencies (requires Node >= 22 + macOS Edge/Chrome/Chromium).
 */

import { spawn } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));

function parseArgs(argv) {
  const opts = {
    scale: 1,
    html: path.resolve(__dirname, 'trifecta_pet_final_preview.html'),
    out: __dirname,
    only: null,
    onlyB3bWithMasks: false,
  };
  for (let i = 2; i < argv.length; i++) {
    const k = argv[i];
    if (k === '--scale' && argv[i + 1]) opts.scale = Number(argv[++i]);
    else if (k === '--html' && argv[i + 1]) opts.html = path.resolve(argv[++i]);
    else if (k === '--out' && argv[i + 1]) opts.out = path.resolve(argv[++i]);
    else if (k === '--only' && argv[i + 1]) opts.only = new Set(argv[++i].split(',').map(s => s.trim()).filter(Boolean));
    else if (k === '--b3b-modular') opts.onlyB3bWithMasks = true;
  }
  return opts;
}

function findBrowser() {
  if (process.env.BROWSER_BIN && fs.existsSync(process.env.BROWSER_BIN)) return process.env.BROWSER_BIN;
  const candidates = [
    '/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge',
    '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    '/Applications/Chromium.app/Contents/MacOS/Chromium',
  ];
  for (const c of candidates) {
    if (fs.existsSync(c)) return c;
  }
  throw new Error('No headless Chromium/Edge/Chrome found. Set BROWSER_BIN env var.');
}

// =========================================================================
// Canonical 28-Clip Animation Catalog (shared across both skins)
// =========================================================================
const CLIPS = [
  // ---- Core Mouse & Base States ----
  {
    id: 'normal', category: 'core', trigger: 'default / sliderGroup=0 (Red preheat)',
    loop: true, fps: 12, durationSec: 1.0, frameCount: 12, staticIndex: 0,
    sample: (i, n) => ({ state: 'normal', sliderGroup: 0, timeSec: (i / n) * 2.4166, progress: i / n }),
  },
  {
    id: 'normal_yellow', category: 'core', trigger: 'default / sliderGroup=1 (Yellow preheat)',
    loop: true, fps: 12, durationSec: 1.0, frameCount: 12, staticIndex: 0,
    sample: (i, n) => ({ state: 'normal', sliderGroup: 1, timeSec: (i / n) * 2.4166, progress: i / n }),
  },
  {
    id: 'normal_green', category: 'core', trigger: 'default / sliderGroup=2 (Green preheat)',
    loop: true, fps: 12, durationSec: 1.0, frameCount: 12, staticIndex: 0,
    sample: (i, n) => ({ state: 'normal', sliderGroup: 2, timeSec: (i / n) * 2.4166, progress: i / n }),
  },
  {
    id: 'leftDown', category: 'core', trigger: 'mouse.leftDown (quick click slam)',
    loop: false, fps: 15, durationSec: 0.533, frameCount: 8, staticIndex: 2,
    sample: (i, n) => ({ state: 'leftClick', sliderGroup: 0, timeSec: (i / n) * 0.533, progress: i / n }),
  },
  {
    id: 'leftHold', category: 'core', trigger: 'mouse.leftHold >= 0.35s (arched-back stress + bold bubbles)',
    loop: true, fps: 12, durationSec: 1.65, frameCount: 20, staticIndex: 7,
    sample: (i, n) => ({ state: 'leftHold', sliderGroup: 0, timeSec: (i / n) * 1.65, stressElapsed: (i / n) * 1.65, progress: i / n }),
  },
  {
    id: 'rightDown', category: 'core', trigger: 'mouse.rightDown (green lightning heal + deadpan gum chew)',
    loop: true, fps: 12, durationSec: 1.0, frameCount: 12, staticIndex: 4,
    sample: (i, n) => ({ state: 'rightDown', sliderGroup: 2, timeSec: (i / n) * 1.0, progress: i / n }),
  },
  {
    id: 'drag', category: 'core', trigger: 'mouse.leftDragged (dangling paw kick + sweat)',
    loop: true, fps: 12, durationSec: 1.0, frameCount: 12, staticIndex: 3,
    sample: (i, n) => ({ state: 'drag', sliderGroup: 0, timeSec: (i / n) * 1.0, progress: i / n }),
  },

  // ---- TriFecta Keyboard & Slider Linkage (Snappy 24fps fast-typing timing) ----
  {
    id: 'pop_red', category: 'keyboard', trigger: 'ime.candidateSelect(red) — crisp rocket launch + steam',
    loop: false, fps: 24, durationSec: 0.42, frameCount: 10, staticIndex: 3,
    sample: (i, n) => ({ state: 'normal', action: 'red', sliderGroup: 0, progress: i / (n - 1) }),
  },
  {
    id: 'pop_yellow', category: 'keyboard', trigger: 'ime.candidateSelect(yellow) — crisp 360 flip hop',
    loop: false, fps: 24, durationSec: 0.42, frameCount: 10, staticIndex: 3,
    sample: (i, n) => ({ state: 'normal', action: 'yellow', sliderGroup: 1, progress: i / (n - 1) }),
  },
  {
    id: 'pop_green', category: 'keyboard', trigger: 'ime.candidateSelect(green) — crisp boomerang + paw-bat',
    loop: false, fps: 24, durationSec: 0.42, frameCount: 10, staticIndex: 4,
    sample: (i, n) => ({ state: 'normal', action: 'green', sliderGroup: 2, progress: i / (n - 1) }),
  },
  {
    id: 'slider_next', category: 'keyboard', trigger: 'ime.sliderForward (~) — snappy hop + wink',
    loop: false, fps: 24, durationSec: 0.33, frameCount: 8, staticIndex: 3,
    sample: (i, n) => ({ state: 'normal', action: 'sliderNext', sliderGroup: 1, progress: i / (n - 1) }),
  },
  {
    id: 'slider_prev', category: 'keyboard', trigger: 'ime.sliderBackward (Tab) — snappy wheelie + rewind',
    loop: false, fps: 24, durationSec: 0.33, frameCount: 8, staticIndex: 3,
    sample: (i, n) => ({ state: 'normal', action: 'sliderPrev', sliderGroup: 0, progress: i / (n - 1) }),
  },
  // ---- CN/EN Language Switch Clips (v1.2.0) ----
  {
    id: 'switch_transform', category: 'keyboard', trigger: 'ime.langSwitch(differentAppearance) — crouch + axial spin + tapered white/yellow/green lightning + shake',
    loop: false, fps: 24, durationSec: 0.42, frameCount: 10, staticIndex: 4, swapFrameIndex: 4,
    sample: (i, n) => ({ state: 'normal', action: 'switchTransform', sliderGroup: 0, progress: i / (n - 1) }),
  },
  {
    id: 'switch_pulse', category: 'keyboard', trigger: 'ime.langSwitch(sameAppearance) — snappy alert hop + star eyes + cyan/gold sparkle ring',
    loop: false, fps: 24, durationSec: 0.33, frameCount: 8, staticIndex: 2,
    sample: (i, n) => ({ state: 'normal', action: 'switchPulse', sliderGroup: 0, progress: i / (n - 1) }),
  },

  // ---- 5 Basic Idle Routines ----
  { id: 'idle_yawn',   category: 'idle_basic', idle: 'yawn',   trigger: 'idle.random', loop: false, fps: 12, durationSec: 2.3, frameCount: 28, staticIndex: 14 },
  { id: 'idle_groom',  category: 'idle_basic', idle: 'groom',  trigger: 'idle.random', loop: false, fps: 12, durationSec: 2.4, frameCount: 29, staticIndex: 14 },
  { id: 'idle_shake',  category: 'idle_basic', idle: 'shake',  trigger: 'idle.random', loop: false, fps: 12, durationSec: 1.9, frameCount: 23, staticIndex: 15 },
  { id: 'idle_nap',    category: 'idle_basic', idle: 'nap',    trigger: 'idle.random', loop: false, fps: 12, durationSec: 3.1, frameCount: 37, staticIndex: 18 },
  { id: 'idle_mirror', category: 'idle_basic', idle: 'mirror', trigger: 'idle.random', loop: false, fps: 12, durationSec: 4.5, frameCount: 54, staticIndex: 30 },

  // ---- 6 Creative Solo Idle Skits ----
  { id: 'idle_standStretch', category: 'idle_skit', idle: 'standStretch', trigger: 'idle.random', loop: false, fps: 12, durationSec: 3.6, frameCount: 43, staticIndex: 23 },
  { id: 'idle_toastTruck',   category: 'idle_skit', idle: 'toastTruck',   trigger: 'idle.random', loop: false, fps: 12, durationSec: 4.6, frameCount: 55, staticIndex: 28 },
  { id: 'idle_gojoDomain',   category: 'idle_skit', idle: 'gojoDomain',   trigger: 'idle.random', loop: false, fps: 12, durationSec: 4.8, frameCount: 58, staticIndex: 36 },
  { id: 'idle_mcGolem',      category: 'idle_skit', idle: 'mcGolem',      trigger: 'idle.random', loop: false, fps: 12, durationSec: 5.4, frameCount: 65, staticIndex: 46 },
  { id: 'idle_zeldaCup',     category: 'idle_skit', idle: 'zeldaCup',     trigger: 'idle.random', loop: false, fps: 12, durationSec: 5.4, frameCount: 65, staticIndex: 31 },
  { id: 'idle_roleSwap',     category: 'idle_skit', idle: 'roleSwap',     trigger: 'idle.random', loop: false, fps: 12, durationSec: 4.0, frameCount: 48, staticIndex: 24 },

  // ---- 5 Obsidian Prism AI Mascot Collabs (GPL-3.0 Attribution Required!) ----
  { id: 'idle_collabClawd',  category: 'idle_collab', idle: 'collabClawd',  trigger: 'idle.random', loop: false, fps: 12, durationSec: 4.0, frameCount: 48, staticIndex: 26, attribution: 'obsidian-prism:clawd' },
  { id: 'idle_collabGemini', category: 'idle_collab', idle: 'collabGemini', trigger: 'idle.random', loop: false, fps: 12, durationSec: 4.0, frameCount: 48, staticIndex: 26, attribution: 'obsidian-prism:cat' },
  { id: 'idle_collabDragon', category: 'idle_collab', idle: 'collabDragon', trigger: 'idle.random', loop: false, fps: 12, durationSec: 4.2, frameCount: 50, staticIndex: 24, attribution: 'obsidian-prism:dragon' },
  { id: 'idle_collabWhale',  category: 'idle_collab', idle: 'collabWhale',  trigger: 'idle.random', loop: false, fps: 12, durationSec: 4.2, frameCount: 50, staticIndex: 27, attribution: 'obsidian-prism:whale' },
  { id: 'idle_collabMinis',  category: 'idle_collab', idle: 'collabMinis',  trigger: 'idle.random', loop: false, fps: 12, durationSec: 4.4, frameCount: 53, staticIndex: 28, attribution: 'obsidian-prism:minis' },
];

const STATIC_SHORTCUT_CLIPS = ['normal', 'leftDown', 'leftHold', 'rightDown', 'drag'];

async function waitForCDP(port) {
  for (let i = 0; i < 80; i++) {
    try {
      const res = await fetch(`http://127.0.0.1:${port}/json`);
      const list = await res.json();
      const page = list.find(t => t.type === 'page');
      if (page) return page;
    } catch {}
    await new Promise(r => setTimeout(r, 150));
  }
  throw new Error('Headless browser CDP timed out');
}

function createCDP(wsUrl) {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(wsUrl);
    let nextId = 1;
    const pending = new Map();
    ws.addEventListener('open', () => {
      resolve({
        send(method, params = {}) {
          const id = nextId++;
          return new Promise((res, rej) => {
            pending.set(id, { res, rej });
            ws.send(JSON.stringify({ id, method, params }));
          });
        },
        close() { ws.close(); },
      });
    });
    ws.addEventListener('error', reject);
    ws.addEventListener('message', (ev) => {
      const msg = JSON.parse(ev.data);
      if (msg.id && pending.has(msg.id)) {
        const { res, rej } = pending.get(msg.id);
        pending.delete(msg.id);
        if (msg.error) rej(new Error(JSON.stringify(msg.error)));
        else res(msg.result);
      }
    });
  });
}

function pad3(n) { return String(n).padStart(3, '0'); }

async function main() {
  const opts = parseArgs(process.argv);
  const browserBin = findBrowser();
  if (!fs.existsSync(opts.html)) throw new Error('Master HTML rig not found: ' + opts.html);

  const PORT = 9240 + Math.floor(Math.random() * 50);
  const USER_DATA = `/tmp/trifecta_pet_export_${Date.now()}`;
  const t0 = Date.now();

  console.log(`[export] Browser : ${browserBin}`);
  console.log(`[export] Rig HTML: ${opts.html}`);
  console.log(`[export] Output  : ${opts.out}`);
  console.log(`[export] Scale   : ${opts.scale}x (${Math.round(290 * opts.scale)}x${Math.round(215 * opts.scale)} px)`);

  const edge = spawn(browserBin, [
    '--headless=new',
    `--remote-debugging-port=${PORT}`,
    `--user-data-dir=${USER_DATA}`,
    '--no-first-run',
    '--no-default-browser-check',
    '--disable-gpu-sandbox',
    '--window-size=1024,768',
    'about:blank',
  ], { stdio: 'ignore' });

  try {
    const target = await waitForCDP(PORT);
    const cdp = await createCDP(target.webSocketDebuggerUrl);
    await cdp.send('Page.enable');
    await cdp.send('Runtime.enable');
    await cdp.send('Page.navigate', { url: 'file://' + opts.html });
    await new Promise(r => setTimeout(r, 1200));

    const check = await cdp.send('Runtime.evaluate', {
      expression: 'typeof window.__setExportFrame === "function" && typeof window.__captureBothTransparentPNG === "function"',
      returnByValue: true,
    });
    if (!check.result.value) throw new Error('Master HTML is missing __setExportFrame / __captureBothTransparentPNG hooks!');

    const skinsMeta = {
      a1b_smooth: {
        id: 'a1b_smooth',
        displayName: '流畅线条 · 吐司猫 (A1-b)',
        style: 'vector_smooth',
        interpolation: 'linear',
        note: 'Smooth vector tabby cat & toaster; Minecraft & Obsidian Prism crossover elements intentionally retain crisp pixel styling.',
      },
      b3b_pixel: {
        id: 'b3b_pixel',
        displayName: '彩线像素 · 吐司猫 (B3-b)',
        style: 'pixel_colored_outline',
        interpolation: 'nearest',
        note: 'Integer nearest-neighbor upscaled colored-outline pixel art; render with nearest/pixelated filtering in macOS CALayer/NSImageView.',
      },
    };

    const selectedClips = opts.only ? CLIPS.filter(c => opts.only.has(c.id)) : CLIPS;
    let totalFiles = 0;
    let totalBytes = 0;

    for (const clip of selectedClips) {
      const dirA = path.join(opts.out, 'skins', 'a1b_smooth', clip.id);
      const dirB = path.join(opts.out, 'skins', 'b3b_pixel', clip.id);
      const dirBMask = path.join(opts.out, 'skins', 'b3b_pixel', 'masks', clip.id);
      if (!opts.onlyB3bWithMasks) fs.mkdirSync(dirA, { recursive: true });
      fs.mkdirSync(dirB, { recursive: true });
      if (opts.onlyB3bWithMasks) fs.mkdirSync(dirBMask, { recursive: true });

      const sampleFn = clip.sample || ((i, n) => ({
        state: 'normal',
        idle: clip.idle,
        sliderGroup: 0,
        progress: n > 1 ? i / (n - 1) : 0,
      }));

      for (let i = 0; i < clip.frameCount; i++) {
        const frameArg = sampleFn(i, clip.frameCount);
        const fname = `frame_${pad3(i)}.png`;
        if (opts.onlyB3bWithMasks) {
          const evalRes = await cdp.send('Runtime.evaluate', {
            awaitPromise: true,
            returnByValue: true,
            expression: `(() => {
              window.__setExportFrame(${JSON.stringify(frameArg)});
              return window.__captureB3bWithMask(${opts.scale});
            })()`,
          });
          if (evalRes.exceptionDetails) {
            throw new Error(`Export exception on ${clip.id}#${i}: ` + JSON.stringify(evalRes.exceptionDetails));
          }
          const { b3b, mask } = evalRes.result.value;
          const bufB = Buffer.from(b3b, 'base64');
          const bufM = Buffer.from(mask, 'base64');
          fs.writeFileSync(path.join(dirB, fname), bufB);
          fs.writeFileSync(path.join(dirBMask, fname), bufM);
          totalFiles += 2;
          totalBytes += bufB.length + bufM.length;
        } else {
          const evalRes = await cdp.send('Runtime.evaluate', {
            awaitPromise: true,
            returnByValue: true,
            expression: `(async () => {
              window.__setExportFrame(${JSON.stringify(frameArg)});
              return await window.__captureBothTransparentPNG(${opts.scale});
            })()`,
          });
          if (evalRes.exceptionDetails) {
            throw new Error(`Export exception on ${clip.id}#${i}: ` + JSON.stringify(evalRes.exceptionDetails));
          }
          const { a1b, b3b } = evalRes.result.value;
          const bufA = Buffer.from(a1b, 'base64');
          const bufB = Buffer.from(b3b, 'base64');
          fs.writeFileSync(path.join(dirA, fname), bufA);
          fs.writeFileSync(path.join(dirB, fname), bufB);
          totalFiles += 2;
          totalBytes += bufA.length + bufB.length;
        }
      }

      // Copy canonical single-frame shortcut for ultra-low-CPU event-driven static mode
      if (STATIC_SHORTCUT_CLIPS.includes(clip.id)) {
        const staticB = path.join(opts.out, 'skins', 'b3b_pixel', 'static');
        fs.mkdirSync(staticB, { recursive: true });
        const keyFile = `frame_${pad3(clip.staticIndex)}.png`;
        fs.copyFileSync(path.join(dirB, keyFile), path.join(staticB, `${clip.id}.png`));
        totalFiles += 1;
        if (opts.onlyB3bWithMasks) {
          const staticBMask = path.join(opts.out, 'skins', 'b3b_pixel', 'static_masks');
          fs.mkdirSync(staticBMask, { recursive: true });
          fs.copyFileSync(path.join(dirBMask, keyFile), path.join(staticBMask, `${clip.id}.png`));
          totalFiles += 1;
        } else {
          const staticA = path.join(opts.out, 'skins', 'a1b_smooth', 'static');
          fs.mkdirSync(staticA, { recursive: true });
          fs.copyFileSync(path.join(dirA, keyFile), path.join(staticA, `${clip.id}.png`));
          totalFiles += 1;
        }
      }

      process.stdout.write(`  ✓ ${clip.id.padEnd(20)} ${String(clip.frameCount).padStart(2)}f @ ${clip.fps}fps (${clip.durationSec}s)\n`);
    }

    // Build complete manifest.json (always covers full CLIPS catalog)
    const manifest = {
      schemaVersion: '1.0.0',
      project: 'TriFecta Desktop Pet',
      generatedAt: new Date().toISOString(),
      sourceRig: 'trifecta_pet_final_preview.html',
      exporter: 'export_pet_assets.mjs',
      canvas: {
        logicalWidth: 290,
        logicalHeight: 215,
        exportScale: opts.scale,
        pixelWidth: Math.round(290 * opts.scale),
        pixelHeight: Math.round(215 * opts.scale),
        recommendedWindowSizePt: { width: 145, height: 107.5 },
        groundAnchorLogical: { x: 106, y: 192 },
        cursorOffsetRecommendedPt: { x: 18, y: 18 },
        transparentBackground: true,
      },
      brandColors: {
        red: '#F03329',
        yellow: '#F2B800',
        green: '#24BD45',
      },
      idleScheduler: {
        defaultIdleThresholdSec: 5.0,
        preventImmediateRepeat: true,
        pool: CLIPS.filter(c => c.category.startsWith('idle_')).map(c => c.id),
      },
      skins: Object.fromEntries(Object.entries(skinsMeta)
        .filter(([skinId]) => !opts.onlyB3bWithMasks || skinId === 'b3b_pixel')
        .map(([skinId, meta]) => [
        skinId,
        {
          ...meta,
          modularMask: opts.onlyB3bWithMasks && skinId === 'b3b_pixel',
          staticShortcuts: Object.fromEntries(STATIC_SHORTCUT_CLIPS.map(id => [id, `skins/${skinId}/static/${id}.png`])),
          ...(opts.onlyB3bWithMasks && skinId === 'b3b_pixel' ? {
            staticMasks: Object.fromEntries(STATIC_SHORTCUT_CLIPS.map(id => [id, `skins/${skinId}/static_masks/${id}.png`])),
          } : {}),
          clips: Object.fromEntries(CLIPS.map(c => [
            c.id,
            {
              category: c.category,
              trigger: c.trigger,
              loop: c.loop,
              fps: c.fps,
              durationSec: c.durationSec,
              frameCount: c.frameCount,
              fallback: 'normal',
              staticFrame: `skins/${skinId}/${c.id}/frame_${pad3(c.staticIndex)}.png`,
              frames: Array.from({ length: c.frameCount }, (_, i) => `skins/${skinId}/${c.id}/frame_${pad3(i)}.png`),
              ...(opts.onlyB3bWithMasks && skinId === 'b3b_pixel' ? {
                maskFrames: Array.from({ length: c.frameCount }, (_, i) => `skins/${skinId}/masks/${c.id}/frame_${pad3(i)}.png`),
              } : {}),
              ...(typeof c.swapFrameIndex === 'number' ? { swapFrameIndex: c.swapFrameIndex } : {}),
              ...(c.attribution ? { attribution: c.attribution } : {}),
            },
          ])),
        },
      ])),
      unimplementedOptionalSlots: {
        note: 'Per 鼠标跟随小宠物-AGY设计需求.md, missing optional slots MUST gracefully fall back to normal without crashing.',
        screenEdgeDirections: ['top', 'bottom', 'left', 'right', 'leftTop', 'leftBottom', 'rightTop', 'rightBottom'],
        timeOfDaySlots: ['time0601', 'time0901', 'time1201', 'time1401', 'time1901'],
      },
      thirdPartyAttributions: [
        {
          name: 'Obsidian Prism',
          author: 'RMvdesi',
          repository: 'https://github.com/RMvdesi/obsidian-prism',
          license: 'GPL-3.0-only',
          usedFiles: ['dual-mascot-rig.js'],
          usedAssets: [
            'CLAWD_PARTS (Claude Clawd crab)',
            'CAT_PARTS (Gemini lavender cat)',
            'DRAGON_PARTS + dragonFlame1 (GPT silver-white dragon)',
            'WHALE_PARTS + whale_spout (DeepSeek cobalt whale Deepy)',
            'MINI_SPRITES (mini_cowboy, mini_shades, mini_wizard)',
          ],
          usedInClips: ['idle_collabClawd', 'idle_collabGemini', 'idle_collabDragon', 'idle_collabWhale', 'idle_collabMinis'],
          upstreamCreditsToPreserve: [
            { project: 'agy-claude-style', author: '0DNANCY', license: 'MIT', note: 'Pixel mascot rig & animation architecture foundation' },
            { project: 'dsh-TUI', author: 'wp3171216237', license: 'MIT', note: 'Deepy DeepSeek whale silhouette & water-spout reference' },
          ],
        },
      ],
    };

    const manifestPath = path.join(opts.out, 'manifest.json');
    fs.writeFileSync(manifestPath, JSON.stringify(manifest, null, 2) + '\n', 'utf8');

    const elapsed = ((Date.now() - t0) / 1000).toFixed(1);
    const mb = (totalBytes / (1024 * 1024)).toFixed(2);
    console.log(`\n[export] DONE in ${elapsed}s!`);
    console.log(`[export] Clips exported : ${selectedClips.length} x 2 skins`);
    console.log(`[export] PNG files      : ${totalFiles} (~${mb} MB raw PNGs)`);
    console.log(`[export] Manifest       : ${manifestPath}`);
    cdp.close();
  } finally {
    edge.kill('SIGTERM');
    await new Promise(r => setTimeout(r, 300));
    try { fs.rmSync(USER_DATA, { recursive: true, force: true }); } catch {}
  }
}

main().catch(err => {
  console.error('[export] FAILED:', err);
  process.exit(1);
});
