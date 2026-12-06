-- english_translator.lua
-- 中文模式下的高频英文单词联想补全（例如输入 satis → satisfaction / satisfied / satisfy）。
--
-- 设计原则：
--   1. 受开关 `english_candidates` 控制（默认开启，可在 TriFecta 设置 → 输入页一键关闭）。
--   2. 独立于 luna_pinyin.dict.yaml，完全不触碰 speller/algebra，绝不破坏任何中文单字母/多字母简拼。
--   3. 仅在纯英文字母长度 >= 3 时触发：
--      - 若输入不是完整合法汉语拼音（如 satis / hello / apple / python / function）：
--        返回词频排序的精确+前缀补全候选，权重高于强行拆拼的乱码汉字，直接排在候选前列；
--      - 若输入本身是完整合法汉语拼音（如 man / can / chang / zhongguo）：
--        仅在精确匹配某英文词时以低权重追加 1 条候选，绝不抢占中文主候选，也不刷屏前缀词。
--   4. 自动保留用户输入的大小写风格（Satis → Satisfaction；SATIS → SATISFACTION）。

local pinyin = require("pinyin_syllables")

local MIN_LEN = 3
local MAX_RESULTS = 5

local exact_set = nil
local prefix2_buckets = nil
local loaded = false

local function load_words()
  if loaded then return end
  loaded = true
  exact_set = {}
  prefix2_buckets = {}

  local paths = {}
  if rime_api then
    if rime_api.get_user_data_dir then
      table.insert(paths, rime_api.get_user_data_dir() .. "/lua/english_words.txt")
    end
    if rime_api.get_shared_data_dir then
      table.insert(paths, rime_api.get_shared_data_dir() .. "/lua/english_words.txt")
    end
  end

  local f = nil
  for _, p in ipairs(paths) do
    f = io.open(p, "r")
    if f then break end
  end
  if not f then return end

  for line in f:lines() do
    local w = line:match("^%s*([a-z]+)%s*$")
    if w and #w >= MIN_LEN then
      exact_set[w] = true
      local p2 = w:sub(1, 2)
      local bucket = prefix2_buckets[p2]
      if not bucket then
        bucket = {}
        prefix2_buckets[p2] = bucket
      end
      bucket[#bucket + 1] = w
    end
  end
  f:close()
end

local function apply_case(word, original_input)
  if original_input:match("^[A-Z]+$") then
    return word:upper()
  elseif original_input:match("^[A-Z]") then
    return word:sub(1, 1):upper() .. word:sub(2)
  end
  return word
end

local function translator(input, seg, env)
  if not env or not env.engine or not env.engine.context then return end
  if not env.engine.context:get_option("english_candidates") then return end

  -- 仅处理整段纯 ASCII 字母输入且长度 >= 3（1~2 字母完全留给中文简拼）
  if #input < MIN_LEN then return end
  if not input:match("^[A-Za-z]+$") then return end
  local full_input = env.engine.context.input or ""
  if seg.start ~= 0 or seg._end ~= #full_input then return end

  load_words()
  if not prefix2_buckets then return end

  local lower = input:lower()
  local is_pinyin = pinyin.is_full_pinyin(lower)

  -- 输入是完整合法汉语拼音时：仅精确匹配该英文词且放低权重，绝不打断中文输入
  if is_pinyin then
    if exact_set[lower] then
      local text = apply_case(lower, input)
      local cand = Candidate("english", seg.start, seg._end, text, "〔英〕")
      cand.quality = 0.005
      yield(cand)
    end
    return
  end

  -- 非完整汉语拼音（如 satis / appl / pyth / hell / func）：按词频输出精确匹配 + 前缀补全
  local results = {}
  local seen = {}

  if exact_set[lower] then
    results[#results + 1] = lower
    seen[lower] = true
  end

  local bucket = prefix2_buckets[lower:sub(1, 2)]
  if bucket then
    local len = #lower
    for i = 1, #bucket do
      local w = bucket[i]
      if #w >= len and w:sub(1, len) == lower and not seen[w] then
        results[#results + 1] = w
        seen[w] = true
        if #results >= MAX_RESULTS then break end
      end
    end
  end

  for idx, w in ipairs(results) do
    local text = apply_case(w, input)
    local cand = Candidate("english", seg.start, seg._end, text, "〔英〕")
    -- 高于强行拆拼的乱码汉字，低于数学/希腊符号（若同时命中如 alpha/delta）
    cand.quality = 50.0 - idx * 0.1
    yield(cand)
  end
end

return translator
