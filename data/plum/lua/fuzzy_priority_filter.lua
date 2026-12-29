-- fuzzy_priority_filter.lua
-- 智能模糊拼音权重与动态调频过滤器：
--   配合 speller/algebra 中的 `fuzz/` 规则使用：
--   1. `fuzz/` 让 librime 原生在每个候选的 genuine.quality 中标记精确度：
--      - 完整精确匹配：quality >= 1.0
--      - 含模糊音匹配：quality < 1.0（精确字母占比 + 降权后的词频分）
--   2. 当精确拼音候选与模糊音候选同时存在时：
--      - 未学习过的模糊音候选不会抢占第 1 组（1~3 位）精确候选位，初始按降权系数
--        自然落入第 2 组（4~6 位）或第 3 组（7~9 位），既不干扰准确打字，又无需翻页即可选用；
--      - 若该输入没有精确候选（如 senme→什么、wozidao→我知道、简拼、长句），完全不降权。
--   3. 与正常词频一致的按输入动态学习（持久化至用户目录 trifecta_fuzzy_freq.tsv）：
--      - 仅当用户在某个模糊拼音输入下实际选用了某个模糊候选（如输入 si 选「是」），
--        才记录 (input, text) 的频次并随时间自然衰减（输入 shi 选「是」绝不污染 si）；
--      - 选用 1 次后温和上浮（对无高频精确词的词组如 zongguo→中国、zidao→知道 直接升至第 1）；
--      - 选用 2 次及以上后解除模糊惩罚，与精确候选按同一套词频权重竞争排位。
--
-- 用法（schema）：置于 engine/filters 末尾（simplifier / emoji_filter / rare_char_filter / uniquifier 之后）：
--   - lua_filter@*fuzzy_priority_filter

local M = {}

local WINDOW_SIZE = 36
local EXACT_THRESHOLD = 0.9999
local PROTECTED_EXACT_SLOTS = 3
local FUZZY_INIT_MULT = 0.25
local FUZZY_WARM_MULT = 0.55
local FUZZY_BASE_FREQ_CAP = 0.0015
local USER_COMMIT_STEP = 0.0025
local COMMON_EXACT_FREQ_THRESHOLD = 0.00005
local DECAY_TICKS = 500.0
local MAX_ENTRIES = 2000
local FREQ_FILENAME = "trifecta_fuzzy_freq.tsv"

-- 共享持久化状态（同进程内多个 schema 实例共用，避免相互覆盖）
local store = {
  loaded = false,
  path = nil,
  tick = 0,
  entries = {}, -- entries[input][text] = { count = number, tick = integer }
}

local function get_store_path()
  if store.path then return store.path end
  if rime_api and rime_api.get_user_data_dir then
    local dir = rime_api.get_user_data_dir()
    if dir and #dir > 0 then
      store.path = dir .. "/" .. FREQ_FILENAME
      return store.path
    end
  end
  return nil
end

local function load_store()
  if store.loaded then return end
  store.loaded = true
  local path = get_store_path()
  if not path then return end
  local f = io.open(path, "r")
  if not f then return end
  for line in f:lines() do
    local tick_val = line:match("^#tick=(%d+)%s*$")
    if tick_val then
      store.tick = tonumber(tick_val) or 0
    elseif not line:match("^#") and #line > 0 then
      local inp, text, cnt, tk = line:match("^([^\t]+)\t([^\t]+)\t([%d%.eE%+%-]+)\t(%d+)%s*$")
      if inp and text and cnt and tk then
        local c = tonumber(cnt)
        local t = tonumber(tk)
        if c and c > 0 and t then
          local bucket = store.entries[inp]
          if not bucket then
            bucket = {}
            store.entries[inp] = bucket
          end
          bucket[text] = { count = c, tick = t }
        end
      end
    end
  end
  f:close()
end

local function effective_count(entry, now_tick)
  if not entry or not entry.count or entry.count <= 0 then return 0 end
  local age = now_tick - (entry.tick or 0)
  if age <= 0 then return entry.count end
  return entry.count * math.exp(-age / DECAY_TICKS)
end

local function prune_and_save_store()
  local path = get_store_path()
  if not path then return end

  local flat = {}
  local now_tick = store.tick
  for inp, bucket in pairs(store.entries) do
    for text, entry in pairs(bucket) do
      local ec = effective_count(entry, now_tick)
      if ec >= 0.05 then
        flat[#flat + 1] = { inp = inp, text = text, entry = entry, ec = ec }
      else
        bucket[text] = nil
      end
    end
    if next(bucket) == nil then
      store.entries[inp] = nil
    end
  end

  if #flat > MAX_ENTRIES then
    table.sort(flat, function(a, b) return a.ec > b.ec end)
    for i = MAX_ENTRIES + 1, #flat do
      local item = flat[i]
      if store.entries[item.inp] then
        store.entries[item.inp][item.text] = nil
        if next(store.entries[item.inp]) == nil then
          store.entries[item.inp] = nil
        end
      end
      flat[i] = nil
    end
  end

  local tmp = path .. ".tmp"
  local f = io.open(tmp, "w")
  if not f then return end
  f:write(string.format("#tick=%d\n", store.tick))
  for i = 1, #flat do
    local item = flat[i]
    f:write(string.format("%s\t%s\t%.4f\t%d\n",
      item.inp, item.text, item.entry.count, item.entry.tick))
  end
  f:close()
  os.remove(path)
  os.rename(tmp, path)
end

local function get_learned_count(inp, text)
  local bucket = store.entries[inp]
  if not bucket then return 0 end
  return effective_count(bucket[text], store.tick)
end

local function record_fuzzy_commit(inp, text)
  store.tick = store.tick + 1
  local bucket = store.entries[inp]
  if not bucket then
    bucket = {}
    store.entries[inp] = bucket
  end
  local prev = bucket[text]
  local base = prev and effective_count(prev, store.tick) or 0
  bucket[text] = { count = base + 1.0, tick = store.tick }
  prune_and_save_store()
end

local function record_exact_commit_if_tracked(inp)
  -- 仅当该输入下存在历史模糊偏好时才推进 tick（让久未选用的模糊偏好自然衰减），
  -- 普通精确打字零磁盘 I/O。
  if store.entries[inp] then
    store.tick = store.tick + 1
    prune_and_save_store()
  end
end

-- 从 librime script_translator 的 quality 中剥离精确字母占比 (k / input_len)，
-- 还原纯词频分数（便于跨精确/模糊候选在同一量纲上比较）。
local function extract_freq(raw_q, input_len)
  if raw_q <= 0 or input_len <= 0 then return 0 end
  local k = math.floor(raw_q * input_len + 1e-6)
  if k > input_len then k = input_len end
  if k < 0 then k = 0 end
  local freq = raw_q - (k / input_len)
  if freq < 0 then return 0 end
  return freq
end

local function is_script_phrase_type(t)
  return t == "phrase" or t == "user_phrase"
end

function M.init(env)
  load_store()
  env.last_input = nil
  env.last_fuzzy_map = nil
  env.commit_conn = env.engine.context.commit_notifier:connect(function(ctx)
    local raw_input = ctx.input
    local text = ctx:get_commit_text()
    if not raw_input or #raw_input < 2 or not text or #text == 0 then return end
    if not raw_input:match("^[a-z]+$") then return end
    if env.last_input == raw_input and env.last_fuzzy_map then
      local state = env.last_fuzzy_map[text]
      if state == "fuzzy" then
        record_fuzzy_commit(raw_input, text)
      elseif state == "exact" then
        record_exact_commit_if_tracked(raw_input)
      end
    end
  end)
end

function M.fini(env)
  if env.commit_conn then
    env.commit_conn:disconnect()
    env.commit_conn = nil
  end
end

-- 对单个窗口内的候选列表执行智能重排（同时供单元测试直接调用）
function M.reorder_window(items, raw_input, lookup_ec)
  local input_len = #raw_input
  local exact_items = {}
  local fuzzy_items = {}
  local slot_positions = {} -- 参与重排的槽位索引（保持非 script_translator 候选如英文/符号原位不动）

  for idx = 1, #items do
    local it = items[idx]
    if it.participates then
      slot_positions[#slot_positions + 1] = idx
      if it.is_fuzzy then
        fuzzy_items[#fuzzy_items + 1] = it
      else
        exact_items[#exact_items + 1] = it
      end
    end
  end

  -- 若无「精确 vs 模糊」并存冲突，完全保持原序（保护简拼、纯模糊词、纯精确词、长句）
  if #exact_items == 0 or #fuzzy_items == 0 then
    return items
  end

  local top_exact_is_common = (exact_items[1].freq or 0) >= COMMON_EXACT_FREQ_THRESHOLD

  -- 1. 按学习次数拆分模糊候选：
  --    - graduated (ec >= 1.5)：已毕业，解除模糊惩罚，与精确候选同台竞争全部位置（含第 1 位）
  --    - warm (0.5 <= ec < 1.5)：预热中，允许进入第 1 组；若首位精确词为常见词则最多排到第 2 位，
  --      若首位精确词为生僻词（如 zongguo→宗国、zidao→自导）可直接升至第 1 位
  --    - cold (ec < 0.5)：未学习，绝不抢占前 3 位精确保护槽，在之后按 FUZZY_INIT_MULT 降权交错
  local graduated = {}
  local warm = {}
  local cold = {}

  for i = 1, #fuzzy_items do
    local it = fuzzy_items[i]
    local ec = lookup_ec(raw_input, it.text)
    it.ec = ec
    if ec >= 1.5 then
      -- 毕业：解除模糊惩罚，截断来自精确拼音 userdb 的跨拼污染残留，
      -- 使用与 Rime 原生 user_dictionary 一致的按次增益斜率（USER_COMMIT_STEP * ec）与精确候选同台竞争
      it.eff_score = math.min(it.freq, FUZZY_BASE_FREQ_CAP) + (USER_COMMIT_STEP * ec)
      graduated[#graduated + 1] = it
    elseif ec >= 0.5 then
      it.eff_score = math.min(it.freq, FUZZY_BASE_FREQ_CAP) * FUZZY_WARM_MULT + (0.0006 * ec)
      warm[#warm + 1] = it
    else
      it.eff_score = it.freq * FUZZY_INIT_MULT
      cold[#cold + 1] = it
    end
  end

  for i = 1, #exact_items do
    exact_items[i].eff_score = exact_items[i].freq
  end

  local function cmp_score(a, b)
    if math.abs(a.eff_score - b.eff_score) > 1e-9 then
      return a.eff_score > b.eff_score
    end
    return a.orig_idx < b.orig_idx
  end

  -- 头部竞争池：保护的前 3 个精确候选 + 已毕业模糊候选 + 预热模糊候选
  local protected_n = math.min(#exact_items, PROTECTED_EXACT_SLOTS)
  local head_exact = {}
  for i = 1, protected_n do
    head_exact[#head_exact + 1] = exact_items[i]
  end

  local tail_exact = {}
  for i = protected_n + 1, #exact_items do
    tail_exact[#tail_exact + 1] = exact_items[i]
  end

  -- 构造第 1 组头部序列：
  -- 先合并 head_exact 与 graduated + warm；再执行「warm 在常见精确首位下不抢占 #1」的约束
  local front_pool = {}
  for i = 1, #head_exact do front_pool[#front_pool + 1] = head_exact[i] end
  for i = 1, #graduated do front_pool[#front_pool + 1] = graduated[i] end
  for i = 1, #warm do front_pool[#front_pool + 1] = warm[i] end
  table.sort(front_pool, cmp_score)

  if top_exact_is_common and #graduated == 0 and #front_pool >= 2 and front_pool[1].is_fuzzy then
    -- warm 候选不因一次误点就顶掉高频精确首位，先放到第 2 位（连选第 2 次毕业后再登顶 #1）
    local first_exact_pos = nil
    for i = 2, #front_pool do
      if not front_pool[i].is_fuzzy then
        first_exact_pos = i
        break
      end
    end
    if first_exact_pos then
      local exact_top = table.remove(front_pool, first_exact_pos)
      table.insert(front_pool, 1, exact_top)
    end
  end

  -- 尾部竞争池：剩余精确候选（第 4 个起）与未学习模糊候选（cold）按降权词频自然交错
  local tail_pool = {}
  for i = 1, #tail_exact do tail_pool[#tail_pool + 1] = tail_exact[i] end
  for i = 1, #cold do tail_pool[#tail_pool + 1] = cold[i] end
  table.sort(tail_pool, cmp_score)

  local merged = {}
  for i = 1, #front_pool do merged[#merged + 1] = front_pool[i] end
  for i = 1, #tail_pool do merged[#merged + 1] = tail_pool[i] end

  local out = {}
  for i = 1, #items do out[i] = items[i] end
  for i = 1, #slot_positions do
    out[slot_positions[i]] = merged[i]
  end
  return out
end

function M.func(input, env)
  local ctx_input = ""
  if env and env.engine and env.engine.context and env.engine.context.input then
    ctx_input = env.engine.context.input
  end

  -- 快速直通：空串、单字母简拼、或含非小写字母输入（如符号 /sx、反查 `、大写英文）
  if #ctx_input < 2 or not ctx_input:match("^[a-z]+$") then
    for cand in input:iter() do
      yield(cand)
    end
    return
  end

  local input_len = #ctx_input
  local window = {}
  local fuzzy_map = {}
  local count = 0
  local flushed = false

  local function flush_window()
    if flushed then return end
    flushed = true
    if env then
      env.last_input = ctx_input
      env.last_fuzzy_map = fuzzy_map
    end
    local ordered = M.reorder_window(window, ctx_input, get_learned_count)
    for i = 1, #ordered do
      yield(ordered[i].cand)
    end
  end

  -- 仅缓冲前 WINDOW_SIZE 个候选，达到上限后立刻输出重排结果，后续候选直接流式透传
  for cand in input:iter() do
    if flushed then
      yield(cand)
    else
      count = count + 1
      local g = cand:get_genuine()
      local gt = g and g.type or cand.type
      local gq = tonumber(g and g.quality) or tonumber(cand.quality) or 0
      local full_span = ((cand._start or 0) == 0) and ((cand._end or 0) == input_len)
      local participates = full_span and is_script_phrase_type(gt)
      local is_fuzzy = participates and (gq < EXACT_THRESHOLD)
      local freq = participates and extract_freq(gq, input_len) or 0

      if participates and cand.text and not fuzzy_map[cand.text] then
        fuzzy_map[cand.text] = is_fuzzy and "fuzzy" or "exact"
      end

      window[count] = {
        cand = cand,
        text = cand.text or "",
        orig_idx = count,
        participates = participates,
        is_fuzzy = is_fuzzy,
        freq = freq,
      }
      if count >= WINDOW_SIZE then
        flush_window()
      end
    end
  end

  flush_window()
end

return M
