#!/usr/bin/env python3
"""
生成 / 清洗 Rime 表情字典 data/plum/emoji.dict.yaml。

数据来源：
  中文名拼音：gaboolic/rime-shuangpin-fuzhuma 的 emoji.dict.yaml
  （词条 = emoji，编码 = 中文名拼音，用撇号或空格分音节）

只收录合法中文拼音编码：
  - 编码统一小写、撇号转空格、压缩多余空格
  - 权重 -5（负权重让 exp(weight) 很小，emoji 排在中文候选之后）
  - 去重 (emoji, code)
  - 仅保留 emoji 字符开头的条目
  - 禁止单字母编码（如 a/b/e/o/t/x），避免截断单字母声母简拼
  - 每个音节必须在 luna_pinyin.dict.yaml 的合法汉语拼音音节白名单中
    （剔除 tm/cd/wc/ng/x/b/t/bug/love 等非拼音残留，避免破坏中文简拼；仅显式豁免 "ok"）
  - 音节数不超过 4 个（超长会破坏 luna_pinyin 简拼推导，详见 v1.1.6 修复）

用法：
  python3 scripts/gen-emoji-dict.py <输入emoji词典> <输出路径> [luna_pinyin.dict.yaml路径]
"""

import json
import os
import re
import sys


MAX_SYLLABLES = 4
MIN_CODE_LEN = 2
EXPLICIT_ALLOW_CODES = {"ok"}


def is_emoji_char(ch: str) -> bool:
    cp = ord(ch)
    return (
        0x1F000 <= cp <= 0x1FAFF
        or 0x2600 <= cp <= 0x27BF
        or 0x2B00 <= cp <= 0x2BFF
        or 0x2190 <= cp <= 0x21FF
        or 0x2300 <= cp <= 0x23FF
        or cp in (0x2764, 0x2B50, 0x2B55, 0x3030, 0x303D, 0x3297, 0x3299, 0x00A9, 0x00AE, 0x2122)
    )


def normalize_code(code: str) -> str:
    code = code.strip().lower().replace("'", " ").replace("\u2019", " ")
    code = re.sub(r"[^a-z0-9 ]+", " ", code)
    return re.sub(r"\s+", " ", code).strip()


def load_valid_pinyin_syllables(luna_dict_path: str) -> set:
    """从 luna_pinyin.dict.yaml 提取全部合法汉语拼音音节白名单。"""
    syllables = set()
    in_body = False
    with open(luna_dict_path, encoding="utf-8") as f:
        for line in f:
            if line.strip() == "...":
                in_body = True
                continue
            if not in_body or not line.strip() or line.startswith("#") or "\t" not in line:
                continue
            parts = line.rstrip("\n").split("\t")
            if len(parts) < 2:
                continue
            for syl in parts[1].strip().split():
                if syl.isalpha():
                    syllables.add(syl)
    if not syllables:
        raise RuntimeError(f"未能从 {luna_dict_path} 解析出合法拼音音节")
    return syllables


def is_valid_code(code: str, valid_syllables: set) -> bool:
    """编码必须是合法汉语拼音音节（空格分隔），长度 >= 2 且不超过 4 个音节。

    - 长度 < 2（单字母如 x/b/t/a/o/e）会破坏单字母声母简拼并在句尾拼出「我常在🩻」；
    - 非拼音音节（如 tm/cd/wc/ng/bug）会被 librime 视为精确音节匹配，压死同字母简拼；
    - 超过 4 个音节会破坏 luna_pinyin 的简拼（abbreviation）生成。
    """
    if len(code) < MIN_CODE_LEN:
        return False
    if not re.fullmatch(r"[a-z]+( [a-z]+)*", code):
        return False
    syls = code.split(" ")
    if len(syls) > MAX_SYLLABLES:
        return False
    if code in EXPLICIT_ALLOW_CODES:
        return True
    return all(s in valid_syllables for s in syls)


def load_chinese_codes(path: str, valid_syllables: set) -> dict:
    """读取 emoji 词典 → {emoji: set(codes)}"""
    result = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            if not line.strip() or line.startswith("#") or line.startswith(" ") or "\t" not in line:
                continue
            parts = line.rstrip("\n").split("\t")
            if len(parts) < 2:
                continue
            text, code = parts[0], parts[1]
            if not text or not is_emoji_char(text[0]):
                continue
            code = normalize_code(code)
            if code and is_valid_code(code, valid_syllables):
                result.setdefault(text, set()).add(code)
    return result


def emoji_char(unified: str) -> str:
    try:
        return "".join(chr(int(part, 16)) for part in unified.split("-"))
    except ValueError:
        return ""


def load_english_codes(path: str, valid_syllables: set) -> dict:
    """读取 iamcal/emoji-data → {emoji: set(codes)}（保留辅助函数）"""
    data = json.load(open(path, encoding="utf-8"))
    result = {}
    for entry in data:
        ch = emoji_char(entry.get("unified", ""))
        if not ch or not is_emoji_char(ch[0]):
            continue
        codes = set()
        for short in entry.get("short_names", []) or []:
            code = normalize_code(short.replace("_", " "))
            if code and is_valid_code(code, valid_syllables):
                codes.add(code)
        name = entry.get("name")
        if name:
            code = normalize_code(name)
            if code and is_valid_code(code, valid_syllables):
                codes.add(code)
        if codes:
            result.setdefault(ch, set()).update(codes)
    return result


def main() -> None:
    if len(sys.argv) not in (3, 4):
        print(__doc__)
        sys.exit(1)
    zh_path, out_path = sys.argv[1], sys.argv[2]
    if len(sys.argv) == 4:
        luna_dict_path = sys.argv[3]
    else:
        luna_dict_path = os.path.join(os.path.dirname(os.path.abspath(out_path)), "luna_pinyin.dict.yaml")

    valid_syllables = load_valid_pinyin_syllables(luna_dict_path)
    zh = load_chinese_codes(zh_path, valid_syllables)
    all_emoji = set(zh)
    rows = []
    seen = set()
    for emoji in sorted(all_emoji):
        for code in sorted(zh.get(emoji, set())):
            key = (emoji, code)
            if key in seen:
                continue
            seen.add(key)
            rows.append((emoji, code, -5))

    with open(out_path, "w", encoding="utf-8") as f:
        f.write("---\n")
        f.write("name: emoji\n")
        f.write('version: "2026-12-06"\n')
        f.write("sort: by_weight\n")
        f.write("use_preset_vocabulary: false\n")
        f.write("columns:\n")
        f.write("  - text\n")
        f.write("  - code\n")
        f.write("  - weight\n")
        f.write("...\n")
        for emoji, code, weight in rows:
            f.write(f"{emoji}\t{code}\t{weight}\n")

    print(f"合法拼音音节数: {len(valid_syllables)}")
    print(f"emoji 数: {len(all_emoji)}")
    print(f"总编码条数: {len(rows)}")
    print(f"输出: {out_path}")


if __name__ == "__main__":
    main()
