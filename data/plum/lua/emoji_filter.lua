-- emoji_filter.lua
-- 规范 emoji 候选出现时机，防止 emoji 干扰正常中文打字：
--   1. 禁止汉字与 emoji 混拼成一句（如「我常在🩻」「我很😄」「给你👍」）；
--   2. 禁止单字母输入触发 emoji（保障所有单字母声母简拼只出汉字）；
--   3. 纯 emoji 仅在完整匹配当前输入串时展示（输入长句如「kaixinma」「zhongguoren」时，
--      不把前缀对应的 emoji 混进候选列表）。
--
-- 用法（schema）：engine/filters 中加入
--   - lua_filter@*emoji_filter

local function is_emoji_codepoint(cp)
  return (cp >= 0x1F000 and cp <= 0x1FAFF)
    or (cp >= 0x2600 and cp <= 0x27BF)
    or (cp >= 0x2B00 and cp <= 0x2BFF)
    or (cp >= 0x2190 and cp <= 0x21FF)
    or (cp >= 0x2300 and cp <= 0x23FF)
    or cp == 0x00A9 or cp == 0x00AE or cp == 0x2122
    or cp == 0x20E3
    or cp == 0x3030 or cp == 0x303D or cp == 0x3297 or cp == 0x3299
end

local function is_cjk_codepoint(cp)
  return (cp >= 0x3400 and cp <= 0x4DBF)
    or (cp >= 0x4E00 and cp <= 0x9FFF)
    or (cp >= 0xF900 and cp <= 0xFAFF)
    or (cp >= 0x20000 and cp <= 0x323AF)
end

local function should_drop(cand, input_len)
  local text = cand.text
  if not text or text == "" then return false end

  local has_emoji = false
  local has_cjk = false
  for _, cp in utf8.codes(text) do
    if is_emoji_codepoint(cp) then
      has_emoji = true
    elseif is_cjk_codepoint(cp) then
      has_cjk = true
    end
    if has_emoji and has_cjk then
      return true
    end
  end

  if has_emoji then
    local start_pos = cand._start or 0
    local end_pos = cand._end or 0
    local span = end_pos - start_pos
    -- 单字母输入不出 emoji
    if span <= 1 then
      return true
    end
    -- 仅在完整匹配当前整段输入时展示纯 emoji（避免长句前缀带出 emoji）
    if input_len > 0 and (start_pos ~= 0 or end_pos ~= input_len) then
      return true
    end
  end

  return false
end

local PINYIN_SYMBOL_DELAY = 3

local function filter(input, env)
  local ctx_input = ""
  if env and env.engine and env.engine.context and env.engine.context.input then
    ctx_input = env.engine.context.input
  end
  local input_len = #ctx_input

  -- 合法拼音对应的符号（cand.type == "symbol_pinyin"，如 mu→μ、du→°、zhengfu→±）
  -- 延后到前 3 个中文候选之后立即展示，确保既不干扰高频中文，又稳定出现在第一页。
  local deferred_symbols = {}
  local normal_emitted = 0
  local flushed = false

  local function flush_deferred()
    if flushed then return end
    flushed = true
    for i = 1, #deferred_symbols do
      yield(deferred_symbols[i])
    end
  end

  for cand in input:iter() do
    if cand.type == "symbol_pinyin" and not flushed then
      deferred_symbols[#deferred_symbols + 1] = cand
    elseif not should_drop(cand, input_len) then
      yield(cand)
      normal_emitted = normal_emitted + 1
      if normal_emitted >= PINYIN_SYMBOL_DELAY and #deferred_symbols > 0 then
        flush_deferred()
      end
    end
  end
  flush_deferred()
end

return filter
