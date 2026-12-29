local mod = dofile('data/plum/lua/fuzzy_priority_filter.lua')

local function make_item(idx, text, is_fuzzy, freq, participates)
  return {
    cand = { text = text },
    text = text,
    orig_idx = idx,
    participates = participates == nil and true or participates,
    is_fuzzy = is_fuzzy,
    freq = freq,
  }
end

local function texts(list)
  local out = {}
  for i = 1, #list do out[i] = list[i].text end
  return table.concat(out, ',')
end

-- 1. Fresh 'si': top 3 exact protected in Group 1; high-freq fuzzy '是'/'时' fall into Group 2 (4~6)
local si_items = {
  make_item(1, '是', true, 0.0059),
  make_item(2, '时', true, 0.0006),
  make_item(3, '死', false, 0.0004),
  make_item(4, '事', true, 0.0002),
  make_item(5, '四', false, 0.0002),
  make_item(6, '思', false, 0.0001),
  make_item(7, '斯', false, 0.00004),
}
local r1 = mod.reorder_window(si_items, 'si', function() return 0 end)
assert(texts(r1) == '死,四,思,是,时,事,斯', 'unexpected fresh si order: ' .. texts(r1))

-- 2. 'si' after selecting '是' once (warm, ec=1.0): rises to #2 without displacing common exact #1 '死'
local r2 = mod.reorder_window(si_items, 'si', function(_, t) return t == '是' and 1.0 or 0 end)
assert(texts(r2) == '死,是,四,思,时,事,斯', 'unexpected warm si order: ' .. texts(r2))

-- 3. 'si' after selecting '是' twice (graduated, ec=2.0): promotes to #1
local r3 = mod.reorder_window(si_items, 'si', function(_, t) return t == '是' and 2.0 or 0 end)
assert(texts(r3) == '是,死,四,思,时,事,斯', 'unexpected graduated si order: ' .. texts(r3))

-- 4. 'si' after exact '四' gains user_phrase weight (0.0075 > 0.0065): '四' reclaims #1 cleanly
local si_reclaim = {
  make_item(1, '是', true, 0.0059),
  make_item(2, '四', false, 0.0075),
  make_item(3, '死', false, 0.0004),
  make_item(4, '思', false, 0.0001),
}
local r4 = mod.reorder_window(si_reclaim, 'si', function(_, t) return t == '是' and 2.0 or 0 end)
assert(texts(r4) == '四,是,死,思', 'unexpected reclaim order: ' .. texts(r4))

-- 5. Rare exact 'zongguo' ('宗国' freq=0) + fuzzy '中国': fresh has 宗国#1 中国#2; 1 pick promotes 中国 to #1
local zg = {
  make_item(1, '中国', true, 0.00083),
  make_item(2, '种过', true, 0.00001),
  make_item(3, '宗国', false, 0.0),
}
local r5a = mod.reorder_window(zg, 'zongguo', function() return 0 end)
assert(texts(r5a) == '宗国,中国,种过', 'unexpected fresh zongguo: ' .. texts(r5a))
local r5b = mod.reorder_window(zg, 'zongguo', function(_, t) return t == '中国' and 1.0 or 0 end)
assert(texts(r5b) == '中国,宗国,种过', 'unexpected warm zongguo: ' .. texts(r5b))

-- 6. Zero exact candidates ('senme' -> '什么'): completely untouched
local sm = {
  make_item(1, '什么', true, 0.0015),
  make_item(2, '甚么', true, 0.0001),
}
local r6 = mod.reorder_window(sm, 'senme', function() return 0 end)
assert(texts(r6) == '什么,甚么', 'unexpected senme: ' .. texts(r6))

-- 7. Non-script candidates (e.g. english/symbol) stay anchored in place
local mixed = {
  make_item(1, '是', true, 0.0059),
  make_item(2, '死', false, 0.0004),
  make_item(3, 'si_eng', false, 0.005, false),
  make_item(4, '四', false, 0.0002),
  make_item(5, '思', false, 0.0001),
}
local r7 = mod.reorder_window(mixed, 'si', function() return 0 end)
assert(texts(r7) == '死,四,si_eng,思,是', 'unexpected mixed anchor: ' .. texts(r7))

print('fuzzy priority: 7 checks passed')
