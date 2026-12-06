#include "YamlLineEditor.h"

#include <Windows.h>
#include <algorithm>
#include <sstream>

namespace trifecta {

namespace {

std::vector<std::string> SplitLines(const std::string& text) {
  std::vector<std::string> lines;
  std::string cur;
  for (size_t i = 0; i < text.size(); ++i) {
    char c = text[i];
    if (c == '\r') {
      if (i + 1 < text.size() && text[i + 1] == '\n')
        ++i;
      lines.push_back(cur);
      cur.clear();
    } else if (c == '\n') {
      lines.push_back(cur);
      cur.clear();
    } else {
      cur.push_back(c);
    }
  }
  if (!cur.empty() || (!text.empty() && text.back() != '\n'))
    lines.push_back(cur);
  return lines;
}

std::string JoinLines(const std::vector<std::string>& lines) {
  std::string out;
  for (size_t i = 0; i < lines.size(); ++i) {
    out += lines[i];
    out += "\n";
  }
  return out;
}

std::vector<std::string> SplitPath(const std::string& path) {
  std::vector<std::string> parts;
  size_t start = 0;
  while (start < path.size()) {
    size_t pos = path.find('/', start);
    if (pos == std::string::npos) {
      parts.push_back(path.substr(start));
      break;
    }
    if (pos > start)
      parts.push_back(path.substr(start, pos - start));
    start = pos + 1;
  }
  return parts;
}

int CountIndent(const std::string& line) {
  int n = 0;
  for (char c : line) {
    if (c == ' ')
      ++n;
    else if (c == '\t')
      n += 2;
    else
      break;
  }
  return n;
}

std::string Trim(const std::string& s) {
  size_t a = 0;
  while (a < s.size() && (s[a] == ' ' || s[a] == '\t' || s[a] == '\r' || s[a] == '\n'))
    ++a;
  size_t b = s.size();
  while (b > a && (s[b - 1] == ' ' || s[b - 1] == '\t' || s[b - 1] == '\r' || s[b - 1] == '\n'))
    --b;
  return s.substr(a, b - a);
}

bool IsCommentOrEmpty(const std::string& line) {
  std::string t = Trim(line);
  return t.empty() || t[0] == '#';
}

// Parse "key: value # comment" at the trimmed start of a line.
bool ParseKeyValueLine(const std::string& line,
                       int& indent,
                       std::string& key,
                       std::string& valPart,
                       std::string& trailingComment) {
  if (IsCommentOrEmpty(line))
    return false;
  indent = CountIndent(line);
  std::string t = line.substr(indent);
  if (t.empty() || t[0] == '-')
    return false;
  size_t colon = std::string::npos;
  bool inSingle = false;
  bool inDouble = false;
  for (size_t i = 0; i < t.size(); ++i) {
    char c = t[i];
    if (c == '\'' && !inDouble)
      inSingle = !inSingle;
    else if (c == '"' && !inSingle)
      inDouble = !inDouble;
    else if (c == ':' && !inSingle && !inDouble) {
      if (i + 1 == t.size() || t[i + 1] == ' ' || t[i + 1] == '\t') {
        colon = i;
        break;
      }
    }
  }
  if (colon == std::string::npos)
    return false;
  key = Trim(t.substr(0, colon));
  if (key.size() >= 2 &&
      ((key.front() == '"' && key.back() == '"') ||
       (key.front() == '\'' && key.back() == '\''))) {
    key = key.substr(1, key.size() - 2);
  }
  std::string rest = (colon + 1 < t.size()) ? t.substr(colon + 1) : "";
  // Split trailing comment outside quotes
  inSingle = false;
  inDouble = false;
  size_t hashPos = std::string::npos;
  for (size_t i = 0; i < rest.size(); ++i) {
    char c = rest[i];
    if (c == '\'' && !inDouble)
      inSingle = !inSingle;
    else if (c == '"' && !inSingle)
      inDouble = !inDouble;
    else if (c == '#' && !inSingle && !inDouble) {
      if (i == 0 || rest[i - 1] == ' ' || rest[i - 1] == '\t') {
        hashPos = i;
        break;
      }
    }
  }
  if (hashPos != std::string::npos) {
    valPart = Trim(rest.substr(0, hashPos));
    trailingComment = rest.substr(hashPos);
  } else {
    valPart = Trim(rest);
    trailingComment.clear();
  }
  return !key.empty();
}

// Find the line range [sectionStart, sectionEnd) of a key inside parent range [rangeStart, rangeEnd)
// with expected indent >= minIndent (and matching the first sibling's indent).
int FindKeyInRange(const std::vector<std::string>& lines,
                   int rangeStart,
                   int rangeEnd,
                   int expectedIndent,
                   const std::string& targetKey,
                   int& outBlockEnd,
                   int& outKeyIndent) {
  int siblingIndent = expectedIndent;
  for (int i = rangeStart; i < rangeEnd; ++i) {
    if (IsCommentOrEmpty(lines[i]))
      continue;
    int ind = CountIndent(lines[i]);
    if (expectedIndent >= 0 && ind < expectedIndent)
      break;
    if (siblingIndent < 0)
      siblingIndent = ind;
    if (ind != siblingIndent)
      continue;
    int parsedInd = 0;
    std::string k, v, cm;
    if (ParseKeyValueLine(lines[i], parsedInd, k, v, cm) && k == targetKey) {
      outKeyIndent = parsedInd;
      int end = i + 1;
      while (end < rangeEnd) {
        if (!IsCommentOrEmpty(lines[end]) && CountIndent(lines[end]) <= parsedInd)
          break;
        ++end;
      }
      // Trim trailing blank lines from block end so insertions stay tidy
      while (end > i + 1 && Trim(lines[end - 1]).empty())
        --end;
      outBlockEnd = end;
      return i;
    }
  }
  return -1;
}

void EnsureParentDirectories(const std::wstring& filePath) {
  size_t pos = filePath.find_last_of(L"\\/");
  if (pos == std::wstring::npos)
    return;
  std::wstring dir = filePath.substr(0, pos);
  std::wstring cur;
  for (size_t i = 0; i < dir.size(); ++i) {
    cur.push_back(dir[i]);
    if ((dir[i] == L'\\' || dir[i] == L'/') && cur.size() > 3) {
      CreateDirectoryW(cur.c_str(), nullptr);
    }
  }
  CreateDirectoryW(dir.c_str(), nullptr);
}

}  // namespace

bool YamlLineEditor::ReadUtf8File(const std::wstring& filePath, std::string& out) {
  out.clear();
  HANDLE h = CreateFileW(filePath.c_str(), GENERIC_READ,
                         FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr,
                         OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (h == INVALID_HANDLE_VALUE)
    return false;
  LARGE_INTEGER sz{};
  if (!GetFileSizeEx(h, &sz) || sz.QuadPart > 16 * 1024 * 1024) {
    CloseHandle(h);
    return false;
  }
  out.resize(static_cast<size_t>(sz.QuadPart));
  DWORD readBytes = 0;
  BOOL ok = TRUE;
  if (sz.QuadPart > 0) {
    ok = ReadFile(h, &out[0], static_cast<DWORD>(sz.QuadPart), &readBytes, nullptr);
    out.resize(readBytes);
  }
  CloseHandle(h);
  // Strip UTF-8 BOM if present
  if (out.size() >= 3 && static_cast<unsigned char>(out[0]) == 0xEF &&
      static_cast<unsigned char>(out[1]) == 0xBB &&
      static_cast<unsigned char>(out[2]) == 0xBF) {
    out.erase(0, 3);
  }
  return ok != FALSE;
}

bool YamlLineEditor::WriteUtf8FileAtomic(const std::wstring& filePath,
                                         const std::string& content,
                                         bool createBackup) {
  EnsureParentDirectories(filePath);
  if (createBackup && GetFileAttributesW(filePath.c_str()) != INVALID_FILE_ATTRIBUTES) {
    std::wstring bakPath = filePath + L".bak";
    CopyFileW(filePath.c_str(), bakPath.c_str(), FALSE);
  }
  std::wstring tmpPath = filePath + L".tmp";
  HANDLE h = CreateFileW(tmpPath.c_str(), GENERIC_WRITE, 0, nullptr,
                         CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (h == INVALID_HANDLE_VALUE)
    return false;
  DWORD written = 0;
  BOOL ok = TRUE;
  if (!content.empty()) {
    ok = WriteFile(h, content.data(), static_cast<DWORD>(content.size()), &written, nullptr);
  }
  FlushFileBuffers(h);
  CloseHandle(h);
  if (!ok || written != content.size()) {
    DeleteFileW(tmpPath.c_str());
    return false;
  }
  if (!MoveFileExW(tmpPath.c_str(), filePath.c_str(),
                   MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) {
    DeleteFileW(tmpPath.c_str());
    return false;
  }
  return true;
}

std::string YamlLineEditor::QuoteYamlString(const std::string& s) {
  std::string out = "\"";
  for (char c : s) {
    if (c == '\\' || c == '"')
      out.push_back('\\');
    out.push_back(c);
  }
  out.push_back('"');
  return out;
}

std::string YamlLineEditor::UnquoteYamlScalar(const std::string& raw) {
  std::string s = Trim(raw);
  if (s.size() >= 2 && s.front() == '"' && s.back() == '"') {
    std::string out;
    for (size_t i = 1; i + 1 < s.size(); ++i) {
      if (s[i] == '\\' && i + 2 < s.size()) {
        ++i;
        if (s[i] == 'n') out.push_back('\n');
        else if (s[i] == 't') out.push_back('\t');
        else out.push_back(s[i]);
      } else {
        out.push_back(s[i]);
      }
    }
    return out;
  }
  if (s.size() >= 2 && s.front() == '\'' && s.back() == '\'') {
    return s.substr(1, s.size() - 2);
  }
  return s;
}

bool YamlLineEditor::GetScalar(const std::wstring& filePath,
                               const std::string& slashPath,
                               std::string& outValue) {
  std::string content;
  if (!ReadUtf8File(filePath, content))
    return false;
  auto lines = SplitLines(content);
  auto parts = SplitPath(slashPath);
  if (parts.empty())
    return false;

  // Also check flattened Rime patch key form e.g. under "patch:" -> "style/font_point: 15"
  int rangeStart = 0;
  int rangeEnd = static_cast<int>(lines.size());
  int expectedIndent = 0;

  for (size_t idx = 0; idx < parts.size(); ++idx) {
    int blockEnd = rangeEnd;
    int keyIndent = 0;
    int found = FindKeyInRange(lines, rangeStart, rangeEnd, expectedIndent,
                               parts[idx], blockEnd, keyIndent);
    if (found < 0 && idx > 0) {
      // Try remaining joined slash key (Rime patch syntax like `ascii_composer/switch_key/Shift_L: ...`)
      std::string joined;
      for (size_t j = idx; j < parts.size(); ++j) {
        if (j > idx) joined += "/";
        joined += parts[j];
      }
      found = FindKeyInRange(lines, rangeStart, rangeEnd, expectedIndent,
                             joined, blockEnd, keyIndent);
      if (found >= 0) {
        int pi = 0;
        std::string k, v, cm;
        if (ParseKeyValueLine(lines[found], pi, k, v, cm)) {
          outValue = UnquoteYamlScalar(v);
          return true;
        }
      }
      return false;
    }
    if (found < 0)
      return false;

    if (idx + 1 == parts.size()) {
      int pi = 0;
      std::string k, v, cm;
      if (ParseKeyValueLine(lines[found], pi, k, v, cm)) {
        outValue = UnquoteYamlScalar(v);
        return true;
      }
      return false;
    }
    rangeStart = found + 1;
    rangeEnd = blockEnd;
    expectedIndent = -1;  // auto-detect child indent
  }
  return false;
}

bool YamlLineEditor::SetScalar(const std::wstring& filePath,
                               const std::string& slashPath,
                               const std::string& rawYamlValue) {
  std::string content;
  ReadUtf8File(filePath, content);
  auto lines = content.empty() ? std::vector<std::string>{} : SplitLines(content);
  auto parts = SplitPath(slashPath);
  if (parts.empty())
    return false;

  int rangeStart = 0;
  int rangeEnd = static_cast<int>(lines.size());
  int parentIndent = -2;
  int expectedIndent = 0;

  for (size_t idx = 0; idx < parts.size(); ++idx) {
    int blockEnd = rangeEnd;
    int keyIndent = 0;
    int found = FindKeyInRange(lines, rangeStart, rangeEnd, expectedIndent,
                               parts[idx], blockEnd, keyIndent);

    // For Rime patch files, also check if flattened slash key already exists inside `patch:`
    if (found < 0 && idx == 1 && parts[0] == "patch" && parts.size() > 2) {
      std::string joined;
      for (size_t j = 1; j < parts.size(); ++j) {
        if (j > 1) joined += "/";
        joined += parts[j];
      }
      int flatEnd = rangeEnd;
      int flatIndent = 0;
      int flatFound = FindKeyInRange(lines, rangeStart, rangeEnd, expectedIndent,
                                     joined, flatEnd, flatIndent);
      if (flatFound >= 0) {
        int pi = 0;
        std::string k, v, cm;
        ParseKeyValueLine(lines[flatFound], pi, k, v, cm);
        std::string newLine = std::string(flatIndent, ' ') + joined + ": " + rawYamlValue;
        if (!cm.empty()) newLine += "  " + cm;
        lines[flatFound] = newLine;
        return WriteUtf8FileAtomic(filePath, JoinLines(lines));
      }
    }

    if (found >= 0) {
      if (idx + 1 == parts.size()) {
        int pi = 0;
        std::string k, v, cm;
        ParseKeyValueLine(lines[found], pi, k, v, cm);
        std::string newLine = std::string(keyIndent, ' ') + parts[idx] + ": " + rawYamlValue;
        if (!cm.empty()) newLine += "  " + cm;
        lines[found] = newLine;
        return WriteUtf8FileAtomic(filePath, JoinLines(lines));
      }
      parentIndent = keyIndent;
      rangeStart = found + 1;
      rangeEnd = blockEnd;
      expectedIndent = -1;
    } else {
      // Insert missing ancestor sections + leaf at rangeEnd
      int insertIndent = (expectedIndent >= 0) ? expectedIndent : (parentIndent + 2);
      // Detect sibling indent if range already has children
      if (expectedIndent < 0) {
        for (int i = rangeStart; i < rangeEnd; ++i) {
          if (!IsCommentOrEmpty(lines[i])) {
            insertIndent = CountIndent(lines[i]);
            break;
          }
        }
      }
      std::vector<std::string> toInsert;
      for (size_t j = idx; j < parts.size(); ++j) {
        int ind = insertIndent + static_cast<int>(j - idx) * 2;
        if (j + 1 == parts.size()) {
          toInsert.push_back(std::string(ind, ' ') + parts[j] + ": " + rawYamlValue);
        } else {
          toInsert.push_back(std::string(ind, ' ') + parts[j] + ":");
        }
      }
      lines.insert(lines.begin() + rangeEnd, toInsert.begin(), toInsert.end());
      return WriteUtf8FileAtomic(filePath, JoinLines(lines));
    }
  }
  return false;
}

bool YamlLineEditor::RemoveKey(const std::wstring& filePath,
                               const std::string& slashPath) {
  std::string content;
  if (!ReadUtf8File(filePath, content))
    return true;
  auto lines = SplitLines(content);
  auto parts = SplitPath(slashPath);
  if (parts.empty())
    return false;

  int rangeStart = 0;
  int rangeEnd = static_cast<int>(lines.size());
  int expectedIndent = 0;

  for (size_t idx = 0; idx < parts.size(); ++idx) {
    int blockEnd = rangeEnd;
    int keyIndent = 0;
    int found = FindKeyInRange(lines, rangeStart, rangeEnd, expectedIndent,
                               parts[idx], blockEnd, keyIndent);
    if (found < 0)
      return true;
    if (idx + 1 == parts.size()) {
      lines.erase(lines.begin() + found, lines.begin() + blockEnd);
      return WriteUtf8FileAtomic(filePath, JoinLines(lines));
    }
    rangeStart = found + 1;
    rangeEnd = blockEnd;
    expectedIndent = -1;
  }
  return true;
}

std::vector<std::string> YamlLineEditor::GetSchemaList(const std::wstring& filePath) {
  std::vector<std::string> result;
  std::string content;
  if (!ReadUtf8File(filePath, content))
    return result;
  auto lines = SplitLines(content);
  int patchEnd = static_cast<int>(lines.size());
  int patchIndent = 0;
  int patchLine = FindKeyInRange(lines, 0, static_cast<int>(lines.size()), 0,
                                 "patch", patchEnd, patchIndent);
  if (patchLine < 0)
    return result;

  int listEnd = patchEnd;
  int listIndent = 0;
  int listLine = FindKeyInRange(lines, patchLine + 1, patchEnd, -1,
                                "schema_list", listEnd, listIndent);
  if (listLine < 0)
    return result;

  for (int i = listLine + 1; i < listEnd; ++i) {
    std::string t = Trim(lines[i]);
    if (t.empty() || t[0] == '#')
      continue;
    size_t pos = t.find("schema:");
    if (pos != std::string::npos) {
      std::string val = Trim(t.substr(pos + 7));
      // strip trailing } or comment
      size_t brace = val.find('}');
      if (brace != std::string::npos)
        val = Trim(val.substr(0, brace));
      size_t hash = val.find('#');
      if (hash != std::string::npos)
        val = Trim(val.substr(0, hash));
      val = UnquoteYamlScalar(val);
      if (!val.empty())
        result.push_back(val);
    }
  }
  return result;
}

bool YamlLineEditor::SetSchemaList(const std::wstring& filePath,
                                   const std::vector<std::string>& schemas) {
  std::string content;
  ReadUtf8File(filePath, content);
  auto lines = content.empty() ? std::vector<std::string>{"patch:"} : SplitLines(content);
  int patchEnd = static_cast<int>(lines.size());
  int patchIndent = 0;
  int patchLine = FindKeyInRange(lines, 0, static_cast<int>(lines.size()), 0,
                                 "patch", patchEnd, patchIndent);
  if (patchLine < 0) {
    lines.push_back("patch:");
    patchLine = static_cast<int>(lines.size()) - 1;
    patchEnd = static_cast<int>(lines.size());
    patchIndent = 0;
  }

  int listEnd = patchEnd;
  int listIndent = patchIndent + 2;
  int listLine = FindKeyInRange(lines, patchLine + 1, patchEnd, -1,
                                "schema_list", listEnd, listIndent);
  std::vector<std::string> block;
  block.push_back(std::string(listIndent, ' ') + "schema_list:");
  for (const auto& id : schemas) {
    block.push_back(std::string(listIndent + 2, ' ') + "- schema: " + id);
  }
  if (listLine >= 0) {
    lines.erase(lines.begin() + listLine, lines.begin() + listEnd);
    lines.insert(lines.begin() + listLine, block.begin(), block.end());
  } else {
    lines.insert(lines.begin() + patchEnd, block.begin(), block.end());
  }
  return WriteUtf8FileAtomic(filePath, JoinLines(lines));
}

bool YamlLineEditor::GetSwitchReset(const std::wstring& filePath,
                                    const std::string& switchName,
                                    int& outReset) {
  std::string content;
  if (!ReadUtf8File(filePath, content))
    return false;
  auto lines = SplitLines(content);
  // Check both `switches/@name/reset` and block form under `patch:` -> `switches:`
  std::string flatKey = "patch/switches/@" + switchName + "/reset";
  std::string val;
  if (GetScalar(filePath, flatKey, val)) {
    try {
      outReset = std::stoi(val);
      return true;
    } catch (...) {}
  }
  for (size_t i = 0; i < lines.size(); ++i) {
    std::string t = Trim(lines[i]);
    if (t.find("name:") != std::string::npos &&
        t.find(switchName) != std::string::npos) {
      int baseInd = CountIndent(lines[i]);
      for (size_t j = i + 1; j < lines.size(); ++j) {
        if (IsCommentOrEmpty(lines[j])) continue;
        int ind = CountIndent(lines[j]);
        if (ind < baseInd || Trim(lines[j])[0] == '-') break;
        std::string tj = Trim(lines[j]);
        if (tj.rfind("reset:", 0) == 0) {
          try {
            outReset = std::stoi(Trim(tj.substr(6)));
            return true;
          } catch (...) {}
        }
      }
    }
  }
  return false;
}

bool YamlLineEditor::SetSwitchReset(const std::wstring& filePath,
                                    const std::string& switchName,
                                    int resetValue) {
  // Rime supports `"switches/@<name>/reset": 0|1` directly under `patch:` (matching macOS TriFectaSettings)
  std::string content;
  ReadUtf8File(filePath, content);
  auto lines = content.empty() ? std::vector<std::string>{"patch:"} : SplitLines(content);
  int patchEnd = static_cast<int>(lines.size());
  int patchIndent = 0;
  int patchLine = FindKeyInRange(lines, 0, static_cast<int>(lines.size()), 0,
                                 "patch", patchEnd, patchIndent);
  if (patchLine < 0) {
    lines.push_back("patch:");
    patchLine = static_cast<int>(lines.size()) - 1;
    patchEnd = static_cast<int>(lines.size());
    patchIndent = 0;
  }

  std::string targetKey = "switches/@" + switchName + "/reset";
  int keyEnd = patchEnd;
  int keyIndent = patchIndent + 2;
  int found = FindKeyInRange(lines, patchLine + 1, patchEnd, -1,
                             targetKey, keyEnd, keyIndent);
  std::string lineStr = std::string(keyIndent, ' ') + "\"" + targetKey + "\": " + std::to_string(resetValue);
  if (found >= 0) {
    lines[found] = lineStr;
  } else {
    lines.insert(lines.begin() + patchEnd, lineStr);
  }
  return WriteUtf8FileAtomic(filePath, JoinLines(lines));
}

}  // namespace trifecta
