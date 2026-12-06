-- symbol_translator.lua
-- 数学、希腊字母、角度与常用单位符号直接输入（如 alpha / delta / mu / omega / jiaodu / sheshidu / deg）。
--
-- 设计原则：
--   1. 受开关 `symbol_candidates` 控制（默认开启，可在 TriFecta 设置 → 输入页一键关闭）。
--   2. 独立于 luna_pinyin.dict.yaml，绝不污染拼音音节表与中文简拼。
--   3. 对非完整拼音的英文符号名（如 alpha / delta / omega / theta / sigma / lambda / deg / sqrt）：
--      支持精确匹配及 >= 4 字母前缀补全（如 alph / delt / omeg），权重置顶直接排在前面；
--   4. 对合法汉语拼音（如 mu / pi / du / jiaodu / sheshidu / zhengfu / wuqiong / genhao）：
--      仅精确匹配，以适中权重紧随常用汉字之后出现，不抢占中文首选项。

local pinyin = require("pinyin_syllables")

-- 映射表：{ key = { {symbol, comment}, ... } }
local SYMBOLS = {
  -- 希腊字母（全 24 个，英文名 + 常用中文读音）
  alpha    = { {"α", "希腊"}, {"Α", "希腊"} },
  aerfa    = { {"α", "希腊"}, {"Α", "希腊"} },
  beta     = { {"β", "希腊"}, {"Β", "希腊"} },
  beita    = { {"β", "希腊"}, {"Β", "希腊"} },
  gamma    = { {"γ", "希腊"}, {"Γ", "希腊"} },
  gama     = { {"γ", "希腊"}, {"Γ", "希腊"} },
  jiama    = { {"γ", "希腊"}, {"Γ", "希腊"} },
  delta    = { {"Δ", "希腊"}, {"δ", "希腊"} },
  deerta   = { {"Δ", "希腊"}, {"δ", "希腊"} },
  epsilon  = { {"ε", "希腊"}, {"ϵ", "希腊"}, {"Ε", "希腊"} },
  zeta     = { {"ζ", "希腊"}, {"Ζ", "希腊"} },
  eta      = { {"η", "希腊"}, {"Η", "希腊"} },
  theta    = { {"θ", "希腊"}, {"Θ", "希腊"} },
  xita     = { {"θ", "希腊"}, {"Θ", "希腊"} },
  iota     = { {"ι", "希腊"}, {"Ι", "希腊"} },
  kappa    = { {"κ", "希腊"}, {"Κ", "希腊"} },
  lambda   = { {"λ", "希腊"}, {"Λ", "希腊"} },
  lamuda   = { {"λ", "希腊"}, {"Λ", "希腊"} },
  lanmuda  = { {"λ", "希腊"}, {"Λ", "希腊"} },
  mu       = { {"μ", "希腊"}, {"Μ", "希腊"} },
  miu      = { {"μ", "希腊"}, {"Μ", "希腊"} },
  nu       = { {"ν", "希腊"}, {"Ν", "希腊"} },
  xi       = { {"ξ", "希腊"}, {"Ξ", "希腊"} },
  omicron  = { {"ο", "希腊"}, {"Ο", "希腊"} },
  pi       = { {"π", "希腊"}, {"Π", "希腊"} },
  pai      = { {"π", "希腊"}, {"Π", "希腊"} },
  rho      = { {"ρ", "希腊"}, {"Ρ", "希腊"} },
  sigma    = { {"Σ", "希腊"}, {"σ", "希腊"} },
  xigema   = { {"Σ", "希腊"}, {"σ", "希腊"} },
  tau      = { {"τ", "希腊"}, {"Τ", "希腊"} },
  upsilon  = { {"υ", "希腊"}, {"Υ", "希腊"} },
  phi      = { {"φ", "希腊"}, {"Φ", "希腊"}, {"ϕ", "希腊"} },
  fai      = { {"φ", "希腊"}, {"Φ", "希腊"} },
  chi      = { {"χ", "希腊"}, {"Χ", "希腊"} },
  psi      = { {"ψ", "希腊"}, {"Ψ", "希腊"} },
  omega    = { {"Ω", "希腊"}, {"ω", "希腊"} },
  oumiga   = { {"Ω", "希腊"}, {"ω", "希腊"} },
  oumiqie  = { {"Ω", "希腊"}, {"ω", "希腊"} },
  oumu     = { {"Ω", "单位"} },
  ohm      = { {"Ω", "单位"} },

  -- 角度、温度与常用单位
  du         = { {"°", "角度"} },
  jiaodu     = { {"°", "角度"}, {"∠", "角度"} },
  deg        = { {"°", "角度"} },
  degree     = { {"°", "角度"} },
  sheshidu   = { {"℃", "温度"} },
  celsius    = { {"℃", "温度"} },
  huashidu   = { {"℉", "温度"} },
  fahrenheit = { {"℉", "温度"} },
  jiao       = { {"∠", "角度"} },
  angle      = { {"∠", "角度"} },
  qianfenhao = { {"‰", "单位"} },
  permille   = { {"‰", "单位"} },
  weimi      = { {"μm", "单位"} },
  pingfang   = { {"²", "上标"} },
  lifang     = { {"³", "上标"} },

  -- 数学与逻辑符号
  zhengfu      = { {"±", "数学"} },
  pm           = { {"±", "数学"} },
  chenghao     = { {"×", "数学"} },
  times        = { {"×", "数学"} },
  chuhao       = { {"÷", "数学"} },
  div          = { {"÷", "数学"} },
  budeng       = { {"≠", "数学"} },
  budengyu     = { {"≠", "数学"} },
  neq          = { {"≠", "数学"} },
  yuedeng      = { {"≈", "数学"} },
  yuedengyu    = { {"≈", "数学"} },
  approx       = { {"≈", "数学"} },
  xiaoyudengyu = { {"≤", "数学"} },
  leq          = { {"≤", "数学"} },
  dayudengyu   = { {"≥", "数学"} },
  geq          = { {"≥", "数学"} },
  hengdeng     = { {"≡", "数学"} },
  equiv        = { {"≡", "数学"} },
  zhengbi      = { {"∝", "数学"} },
  propto       = { {"∝", "数学"} },
  wuqiong      = { {"∞", "数学"} },
  wuxian       = { {"∞", "数学"} },
  inf          = { {"∞", "数学"} },
  infinity     = { {"∞", "数学"} },
  genhao       = { {"√", "数学"} },
  kaifang      = { {"√", "数学"} },
  sqrt         = { {"√", "数学"} },
  jifen        = { {"∫", "数学"}, {"∮", "数学"} },
  integral     = { {"∫", "数学"}, {"∮", "数学"} },
  piandao      = { {"∂", "数学"} },
  partial      = { {"∂", "数学"} },
  tidu         = { {"∇", "数学"} },
  nabla        = { {"∇", "数学"} },
  qiuhe        = { {"∑", "数学"} },
  sum          = { {"∑", "数学"} },
  liancheng    = { {"∏", "数学"} },
  prod         = { {"∏", "数学"} },
  chuizhi      = { {"⊥", "几何"} },
  perp         = { {"⊥", "几何"} },
  pingxing     = { {"∥", "几何"} },
  parallel     = { {"∥", "几何"} },
  yinwei       = { {"∵", "逻辑"} },
  because      = { {"∵", "逻辑"} },
  suoyi        = { {"∴", "逻辑"} },
  therefore    = { {"∴", "逻辑"} },
  shuyu        = { {"∈", "集合"} },
  bushuyu      = { {"∉", "集合"} },
  baohan       = { {"⊂", "集合"}, {"⊆", "集合"} },
  jiaoji       = { {"∩", "集合"} },
  bingji       = { {"∪", "集合"} },
  kongji       = { {"∅", "集合"} },
  renyi        = { {"∀", "逻辑"} },
  forall       = { {"∀", "逻辑"} },
  cunzai       = { {"∃", "逻辑"} },
  exists       = { {"∃", "逻辑"} },
  sanjiao      = { {"△", "几何"}, {"▲", "几何"} },
  triangle     = { {"△", "几何"}, {"▲", "几何"} },

  -- 箭头与常用标记
  jiantou      = { {"→", "箭头"}, {"←", "箭头"}, {"↑", "箭头"}, {"↓", "箭头"}, {"↔", "箭头"}, {"⇒", "箭头"}, {"⇔", "箭头"} },
  arrow        = { {"→", "箭头"}, {"←", "箭头"}, {"↑", "箭头"}, {"↓", "箭头"}, {"↔", "箭头"} },
  youjiantou   = { {"→", "箭头"}, {"⇒", "箭头"} },
  zuojiantou   = { {"←", "箭头"}, {"⇐", "箭头"} },
  shangjiantou = { {"↑", "箭头"} },
  xiajiantou   = { {"↓", "箭头"} },
  duihao       = { {"✓", "符号"}, {"✔", "符号"} },
  cuohao       = { {"✗", "符号"}, {"✘", "符号"} },
  banquan      = { {"©", "符号"} },
  shangbiao    = { {"™", "符号"} },
  zhuce        = { {"®", "符号"} },
}

-- 即使碰巧能被拆成生僻多音节拼音（如 omega=o+me+ga、zeta=ze+ta、eta=e+ta），
-- 也明显属于英文符号名，应直接置顶展示符号。
local FORCE_TOP_KEYS = {
  omega = true,
  zeta = true,
  eta = true,
  aerfa = true,
  beita = true,
  deerta = true,
  xigema = true,
  oumiga = true,
  oumiqie = true,
  lamuda = true,
  lanmuda = true,
}

-- 预构建非拼音英文符号名前缀索引（支持 alph / delt / omeg / sigm / lamb / thet / degr 等前缀联想）
local NON_PINYIN_KEYS = {}
for k, _ in pairs(SYMBOLS) do
  if #k >= 4 and (FORCE_TOP_KEYS[k] or not pinyin.is_full_pinyin(k)) then
    NON_PINYIN_KEYS[#NON_PINYIN_KEYS + 1] = k
  end
end
table.sort(NON_PINYIN_KEYS)

local function translator(input, seg, env)
  if not env or not env.engine or not env.engine.context then return end
  if not env.engine.context:get_option("symbol_candidates") then return end

  if #input < 2 then return end
  if not input:match("^[A-Za-z]+$") then return end
  local full_input = env.engine.context.input or ""
  if seg.start ~= 0 or seg._end ~= #full_input then return end

  local lower = input:lower()
  local is_pinyin = (not FORCE_TOP_KEYS[lower]) and pinyin.is_full_pinyin(lower)

  local list = SYMBOLS[lower]
  if list then
    -- 合法拼音（如 mu/du/pi/jiaodu/zhengfu）标记为 symbol_pinyin，
    -- 由过滤层精准排在首屏第 4 位（前 3 个高频汉字之后），既不抢占常用字，又无需翻页即可选用；
    -- 非拼音英文符号名（如 alpha/delta/omega/deg/sqrt）直接置顶显示。
    local cand_type = is_pinyin and "symbol_pinyin" or "symbol"
    for idx, entry in ipairs(list) do
      local cand = Candidate(cand_type, seg.start, seg._end, entry[1], "〔" .. entry[2] .. "〕")
      cand.quality = 100.0 - idx * 0.01
      yield(cand)
    end
    return
  end

  -- 非拼音英文符号名前缀补全（长度 >= 4，如 alph / delt / omeg / lamb / sigm / degr）
  if #lower >= 4 and not is_pinyin then
    local yielded = {}
    local rank = 0
    for i = 1, #NON_PINYIN_KEYS do
      local k = NON_PINYIN_KEYS[i]
      if #k > #lower and k:sub(1, #lower) == lower then
        for _, entry in ipairs(SYMBOLS[k]) do
          if not yielded[entry[1]] then
            yielded[entry[1]] = true
            rank = rank + 1
            local cand = Candidate("symbol", seg.start, seg._end, entry[1], "〔" .. k .. "〕")
            cand.quality = 80.0 - rank * 0.01
            yield(cand)
            if rank >= 4 then return end
          end
        end
      end
    end
  end
end

return translator
