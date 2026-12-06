#!/usr/bin/env python3
"""
生成 TriFecta 英文联想词典 data/plum/lua/english_words.txt。

策略：
  1. 以 Google Web Trillion Word Corpus 高频 20,000 词（按词频降序）为基底；
  2. 用 macOS 系统词典 /usr/share/dict/words + 现代科技/开发高频词表交叉过滤，
     剔除网页抓取噪音（如乱码/非词缩写），保留真实英文单词与常见科技词；
  3. 仅保留长度 >= 3 的纯小写英文字母单词（1~2 字母不参与联想，避免干扰中文简拼）；
  4. 按词频降序输出（每行一词），供 data/plum/lua/english_translator.lua 构建前缀桶索引。

用法：
  python3 scripts/gen-english-dict.py <20k.txt路径> <输出路径>
"""

import re
import sys


MODERN_TECH_WORDS = [
    # 常见现代科技 / 开发 / 互联网词汇（/usr/share/dict/words 较老可能未收录）
    "api", "app", "apps", "async", "auth", "avatar", "aws", "azure",
    "backend", "bash", "bilibili", "binary", "bitcoin", "blog", "bluetooth", "bool", "boolean", "bootstrap", "browser",
    "cache", "chatgpt", "chrome", "claude", "cli", "cloud", "cmake", "codec", "commit", "compiler", "config", "container", "cookie", "cookies", "cpu", "cron", "crypto", "css", "curl",
    "daemon", "darkmode", "dashboard", "database", "debug", "debugger", "deepseek", "deploy", "deployment", "devops", "diff", "discord", "django", "dns", "docker", "dockerfile", "dom", "download", "dropdown", "dylib",
    "ebook", "ecosystem", "email", "emails", "emoji", "emojis", "encoder", "endpoint", "enum", "eslint", "ethereum", "excel",
    "facebook", "fastapi", "feedback", "figma", "filename", "firefox", "firmware", "flexbox", "flutter", "font", "frontend", "fullstack", "func",
    "gateway", "gemini", "git", "github", "gitlab", "gmail", "golang", "google", "gpu", "gradle", "graphql", "grep", "gui", "gzip",
    "hackathon", "hardware", "hashtag", "headless", "homebrew", "hostname", "hotkey", "html", "http", "https",
    "icloud", "ide", "ime", "inbox", "inline", "instagram", "installer", "int", "ios", "ipad", "iphone", "ipv4", "ipv6",
    "java", "javascript", "jira", "jpeg", "jpg", "json", "jsx", "jupyter",
    "kafka", "keychain", "keycode", "keymap", "kotlin", "kubernetes",
    "laptop", "latex", "leetcode", "librime", "linux", "llm", "localhost", "login", "logout", "lua",
    "mac", "macbook", "macos", "makefile", "malware", "markdown", "matlab", "mcp", "metadata", "microservice", "middleware", "miniprogram", "mongodb", "monorepo", "mp3", "mp4", "mysql",
    "namespace", "nginx", "nodejs", "nosql", "notarize", "notebook", "notion", "npm", "nullable", "numpy", "nvidia",
    "oauth", "objc", "offline", "ok", "online", "openai", "opencc", "opensource", "openssl", "outlook",
    "package", "pad", "pandas", "param", "params", "parser", "pdf", "perf", "perl", "php", "pixel", "pkg", "plist", "plugin", "plugins", "png", "podcast", "polyfill", "popup", "postgres", "postgresql", "powerpoint", "preedit", "prettier", "prisma", "protobuf", "proxy", "python", "pytorch",
    "qrcode", "query", "quicklook",
    "react", "readme", "redis", "redux", "refactor", "regex", "repo", "repos", "request", "response", "rest", "restful", "rime", "roadmap", "router", "rpc", "rss", "runtime", "rust",
    "safari", "sandbox", "saas", "scala", "schema", "screenshot", "sdk", "seo", "serverless", "setup", "shell", "shortcut", "sidebar", "signup", "slack", "snippet", "software", "sparkle", "spotify", "sql", "sqlite", "squirrel", "ssh", "ssl", "sso", "stack", "startup", "stdout", "stderr", "storage", "struct", "submodule", "sudo", "svg", "swift", "swiftpm", "swiftui", "sync",
    "tailwind", "tarball", "telegram", "tensorflow", "terminal", "terraform", "tiktok", "timeout", "timestamp", "tls", "todo", "token", "tokenizer", "toolbar", "tooltip", "trifecta", "tuple", "twitter", "typecheck", "typescript",
    "ubuntu", "udp", "ui", "uid", "unicode", "unix", "uninstall", "uninstaller", "update", "updater", "upload", "uri", "url", "urls", "usb", "utf8", "uuid", "ux",
    "validator", "vercel", "versioning", "video", "vim", "vite", "vlog", "vm", "vpn", "vscode", "vue",
    "wasm", "webapp", "webhook", "webpack", "websocket", "wechat", "weibo", "whatsapp", "widget", "wifi", "wiki", "wikipedia", "windows", "workflow", "workspace",
    "xcode", "xml", "yaml", "yarn", "youtube", "zhihu", "zip", "zoom", "zsh",
]


def load_system_words(path: str = "/usr/share/dict/words") -> set:
    words = set()
    with open(path, encoding="utf-8", errors="ignore") as f:
        for line in f:
            w = line.strip()
            if w and w.isalpha():
                words.add(w.lower())
    return words


def main() -> None:
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(1)
    freq_path, out_path = sys.argv[1], sys.argv[2]

    sys_words = load_system_words()
    tech_set = set(MODERN_TECH_WORDS)

    # 词形变化后缀（系统词典有时只收词根，放行常见复数/过去式/进行时/比较级）
    def is_valid_english(w: str) -> bool:
        if w in sys_words or w in tech_set:
            return True
        if len(w) >= 4:
            if w.endswith("s") and w[:-1] in sys_words:
                return True
            if w.endswith("es") and w[:-2] in sys_words:
                return True
            if w.endswith("ies") and (w[:-3] + "y") in sys_words:
                return True
            if w.endswith("ed") and (w[:-2] in sys_words or w[:-1] in sys_words):
                return True
            if w.endswith("ied") and (w[:-3] + "y") in sys_words:
                return True
            if w.endswith("ing") and (w[:-3] in sys_words or (w[:-3] + "e") in sys_words):
                return True
            if w.endswith("er") and (w[:-2] in sys_words or w[:-1] in sys_words):
                return True
            if w.endswith("est") and (w[:-3] in sys_words or w[:-2] in sys_words):
                return True
            if w.endswith("ly") and w[:-2] in sys_words:
                return True
        return False

    result = []
    seen = set()
    with open(freq_path, encoding="utf-8", errors="ignore") as f:
        for line in f:
            w = line.strip().lower()
            if len(w) < 3 or not re.fullmatch(r"[a-z]+", w):
                continue
            if w in seen:
                continue
            if is_valid_english(w):
                seen.add(w)
                result.append(w)

    # 追加系统词典里未出现在 20k 中的现代科技高频词
    for w in MODERN_TECH_WORDS:
        if len(w) >= 3 and re.fullmatch(r"[a-z]+", w) and w not in seen:
            seen.add(w)
            result.append(w)

    with open(out_path, "w", encoding="utf-8") as f:
        for w in result:
            f.write(w + "\n")

    print(f"生成英文词条数: {len(result)}")
    print(f"输出路径: {out_path}")


if __name__ == "__main__":
    main()
