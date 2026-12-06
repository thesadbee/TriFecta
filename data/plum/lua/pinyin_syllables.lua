-- Auto-extracted valid Mandarin pinyin syllables from luna_pinyin.dict.yaml
local M = {}

local SYLLABLES = {
  ["a"]=true, ["ai"]=true, ["an"]=true, ["ang"]=true, ["ao"]=true, ["ba"]=true, ["bai"]=true, ["ban"]=true, ["bang"]=true, ["bao"]=true, ["bei"]=true, ["ben"]=true,
  ["beng"]=true, ["bi"]=true, ["bian"]=true, ["biang"]=true, ["biao"]=true, ["bie"]=true, ["bin"]=true, ["bing"]=true, ["bo"]=true, ["bu"]=true, ["ca"]=true, ["cai"]=true,
  ["can"]=true, ["cang"]=true, ["cao"]=true, ["ce"]=true, ["cei"]=true, ["cen"]=true, ["ceng"]=true, ["cha"]=true, ["chai"]=true, ["chan"]=true, ["chang"]=true, ["chao"]=true,
  ["che"]=true, ["chen"]=true, ["cheng"]=true, ["chi"]=true, ["chong"]=true, ["chou"]=true, ["chu"]=true, ["chua"]=true, ["chuai"]=true, ["chuan"]=true, ["chuang"]=true, ["chui"]=true,
  ["chun"]=true, ["chuo"]=true, ["ci"]=true, ["cong"]=true, ["cou"]=true, ["cu"]=true, ["cuan"]=true, ["cui"]=true, ["cun"]=true, ["cuo"]=true, ["da"]=true, ["dai"]=true,
  ["dan"]=true, ["dang"]=true, ["dao"]=true, ["de"]=true, ["dei"]=true, ["den"]=true, ["deng"]=true, ["di"]=true, ["dia"]=true, ["dian"]=true, ["diao"]=true, ["die"]=true,
  ["din"]=true, ["ding"]=true, ["diu"]=true, ["dong"]=true, ["dou"]=true, ["du"]=true, ["duan"]=true, ["dui"]=true, ["dun"]=true, ["duo"]=true, ["e"]=true, ["eh"]=true,
  ["ei"]=true, ["en"]=true, ["eng"]=true, ["er"]=true, ["fa"]=true, ["fan"]=true, ["fang"]=true, ["fei"]=true, ["fen"]=true, ["feng"]=true, ["fiao"]=true, ["fo"]=true,
  ["fong"]=true, ["fou"]=true, ["fu"]=true, ["ga"]=true, ["gai"]=true, ["gan"]=true, ["gang"]=true, ["gao"]=true, ["ge"]=true, ["gei"]=true, ["gen"]=true, ["geng"]=true,
  ["gong"]=true, ["gou"]=true, ["gu"]=true, ["gua"]=true, ["guai"]=true, ["guan"]=true, ["guang"]=true, ["gui"]=true, ["gun"]=true, ["guo"]=true, ["ha"]=true, ["hai"]=true,
  ["han"]=true, ["hang"]=true, ["hao"]=true, ["he"]=true, ["hei"]=true, ["hen"]=true, ["heng"]=true, ["hong"]=true, ["hou"]=true, ["hu"]=true, ["hua"]=true, ["huai"]=true,
  ["huan"]=true, ["huang"]=true, ["hui"]=true, ["hun"]=true, ["huo"]=true, ["ji"]=true, ["jia"]=true, ["jian"]=true, ["jiang"]=true, ["jiao"]=true, ["jie"]=true, ["jin"]=true,
  ["jing"]=true, ["jiong"]=true, ["jiu"]=true, ["ju"]=true, ["juan"]=true, ["jue"]=true, ["jun"]=true, ["ka"]=true, ["kai"]=true, ["kan"]=true, ["kang"]=true, ["kao"]=true,
  ["ke"]=true, ["kei"]=true, ["ken"]=true, ["keng"]=true, ["kong"]=true, ["kou"]=true, ["ku"]=true, ["kua"]=true, ["kuai"]=true, ["kuan"]=true, ["kuang"]=true, ["kui"]=true,
  ["kun"]=true, ["kuo"]=true, ["la"]=true, ["lai"]=true, ["lan"]=true, ["lang"]=true, ["lao"]=true, ["le"]=true, ["lei"]=true, ["leng"]=true, ["li"]=true, ["lia"]=true,
  ["lian"]=true, ["liang"]=true, ["liao"]=true, ["lie"]=true, ["lin"]=true, ["ling"]=true, ["liu"]=true, ["lo"]=true, ["long"]=true, ["lou"]=true, ["lu"]=true, ["luan"]=true,
  ["lun"]=true, ["luo"]=true, ["lv"]=true, ["lvan"]=true, ["lve"]=true, ["ma"]=true, ["mai"]=true, ["man"]=true, ["mang"]=true, ["mao"]=true, ["me"]=true, ["mei"]=true,
  ["men"]=true, ["meng"]=true, ["mi"]=true, ["mian"]=true, ["miao"]=true, ["mie"]=true, ["min"]=true, ["ming"]=true, ["miu"]=true, ["mo"]=true, ["mou"]=true, ["mu"]=true,
  ["na"]=true, ["nai"]=true, ["nan"]=true, ["nang"]=true, ["nao"]=true, ["ne"]=true, ["nei"]=true, ["nen"]=true, ["neng"]=true, ["ni"]=true, ["nia"]=true, ["nian"]=true,
  ["niang"]=true, ["niao"]=true, ["nie"]=true, ["nin"]=true, ["ning"]=true, ["niu"]=true, ["nong"]=true, ["nou"]=true, ["nu"]=true, ["nuan"]=true, ["nun"]=true, ["nuo"]=true,
  ["nv"]=true, ["nve"]=true, ["o"]=true, ["ou"]=true, ["pa"]=true, ["pai"]=true, ["pan"]=true, ["pang"]=true, ["pao"]=true, ["pei"]=true, ["pen"]=true, ["peng"]=true,
  ["pi"]=true, ["pia"]=true, ["pian"]=true, ["piao"]=true, ["pie"]=true, ["pin"]=true, ["ping"]=true, ["po"]=true, ["pou"]=true, ["pu"]=true, ["qi"]=true, ["qia"]=true,
  ["qian"]=true, ["qiang"]=true, ["qiao"]=true, ["qie"]=true, ["qin"]=true, ["qing"]=true, ["qiong"]=true, ["qiu"]=true, ["qu"]=true, ["quan"]=true, ["que"]=true, ["qun"]=true,
  ["ran"]=true, ["rang"]=true, ["rao"]=true, ["re"]=true, ["ren"]=true, ["reng"]=true, ["ri"]=true, ["rong"]=true, ["rou"]=true, ["ru"]=true, ["rua"]=true, ["ruan"]=true,
  ["rui"]=true, ["run"]=true, ["ruo"]=true, ["sa"]=true, ["sai"]=true, ["san"]=true, ["sang"]=true, ["sao"]=true, ["se"]=true, ["sei"]=true, ["sen"]=true, ["seng"]=true,
  ["sha"]=true, ["shai"]=true, ["shan"]=true, ["shang"]=true, ["shao"]=true, ["she"]=true, ["shei"]=true, ["shen"]=true, ["sheng"]=true, ["shi"]=true, ["shou"]=true, ["shu"]=true,
  ["shua"]=true, ["shuai"]=true, ["shuan"]=true, ["shuang"]=true, ["shui"]=true, ["shun"]=true, ["shuo"]=true, ["si"]=true, ["song"]=true, ["sou"]=true, ["su"]=true, ["suan"]=true,
  ["sui"]=true, ["sun"]=true, ["suo"]=true, ["ta"]=true, ["tai"]=true, ["tan"]=true, ["tang"]=true, ["tao"]=true, ["te"]=true, ["tei"]=true, ["teng"]=true, ["ti"]=true,
  ["tian"]=true, ["tiao"]=true, ["tie"]=true, ["ting"]=true, ["tong"]=true, ["tou"]=true, ["tu"]=true, ["tuan"]=true, ["tui"]=true, ["tun"]=true, ["tuo"]=true, ["wa"]=true,
  ["wai"]=true, ["wan"]=true, ["wang"]=true, ["wei"]=true, ["wen"]=true, ["weng"]=true, ["wo"]=true, ["wong"]=true, ["wu"]=true, ["xi"]=true, ["xia"]=true, ["xian"]=true,
  ["xiang"]=true, ["xiao"]=true, ["xie"]=true, ["xin"]=true, ["xing"]=true, ["xiong"]=true, ["xiu"]=true, ["xu"]=true, ["xuan"]=true, ["xue"]=true, ["xun"]=true, ["ya"]=true,
  ["yai"]=true, ["yan"]=true, ["yang"]=true, ["yao"]=true, ["ye"]=true, ["yi"]=true, ["yin"]=true, ["ying"]=true, ["yo"]=true, ["yong"]=true, ["you"]=true, ["yu"]=true,
  ["yuan"]=true, ["yue"]=true, ["yun"]=true, ["za"]=true, ["zai"]=true, ["zan"]=true, ["zang"]=true, ["zao"]=true, ["ze"]=true, ["zei"]=true, ["zen"]=true, ["zeng"]=true,
  ["zha"]=true, ["zhai"]=true, ["zhan"]=true, ["zhang"]=true, ["zhao"]=true, ["zhe"]=true, ["zhei"]=true, ["zhen"]=true, ["zheng"]=true, ["zhi"]=true, ["zhong"]=true, ["zhou"]=true,
  ["zhu"]=true, ["zhua"]=true, ["zhuai"]=true, ["zhuan"]=true, ["zhuang"]=true, ["zhui"]=true, ["zhun"]=true, ["zhuo"]=true, ["zi"]=true, ["zong"]=true, ["zou"]=true, ["zu"]=true,
  ["zuan"]=true, ["zui"]=true, ["zun"]=true, ["zuo"]=true,
}

M.set = SYLLABLES

-- 判断纯小写字母串是否能完整切分为合法汉语拼音音节序列（DP）
function M.is_full_pinyin(s)
  local n = #s
  if n == 0 then return false end
  local dp = {}
  dp[0] = true
  for i = 1, n do
    local max_len = i < 6 and i or 6
    for l = 1, max_len do
      if dp[i - l] and SYLLABLES[s:sub(i - l + 1, i)] then
        dp[i] = true
        break
      end
    end
  end
  return dp[n] == true
end

return M
