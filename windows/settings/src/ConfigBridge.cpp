#include "ConfigBridge.h"
#include "YamlLineEditor.h"

#include <ShlObj.h>
#include <commdlg.h>
#include <shellapi.h>
#include <winhttp.h>

#include <algorithm>
#include <cstdio>
#include <filesystem>
#include <map>
#include <set>
#include <sstream>
#include <vector>

#pragma comment(lib, "winhttp.lib")
#pragma comment(lib, "shell32.lib")
#pragma comment(lib, "comdlg32.lib")
#pragma comment(lib, "gdi32.lib")

namespace fs = std::filesystem;

namespace trifecta {

namespace {

constexpr const char* kAppVersion = "1.1.7";

std::string WideToUtf8(const std::wstring& ws) {
  if (ws.empty())
    return {};
  int n = WideCharToMultiByte(CP_UTF8, 0, ws.data(), static_cast<int>(ws.size()),
                              nullptr, 0, nullptr, nullptr);
  std::string out(n, '\0');
  WideCharToMultiByte(CP_UTF8, 0, ws.data(), static_cast<int>(ws.size()),
                      &out[0], n, nullptr, nullptr);
  return out;
}

std::wstring Utf8ToWide(const std::string& s) {
  if (s.empty())
    return {};
  int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()),
                              nullptr, 0);
  std::wstring out(n, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()),
                      &out[0], n);
  return out;
}

std::string JsonEscape(const std::string& s) {
  std::string out;
  out.reserve(s.size() + 8);
  for (unsigned char c : s) {
    switch (c) {
      case '"':  out += "\\\""; break;
      case '\\': out += "\\\\"; break;
      case '\b': out += "\\b"; break;
      case '\f': out += "\\f"; break;
      case '\n': out += "\\n"; break;
      case '\r': out += "\\r"; break;
      case '\t': out += "\\t"; break;
      default:
        if (c < 0x20) {
          char buf[8];
          snprintf(buf, sizeof(buf), "\\u%04x", c);
          out += buf;
        } else {
          out.push_back(static_cast<char>(c));
        }
    }
  }
  return out;
}

// Lightweight recursive-descent JSON value for config bridge payloads.
struct JsonVal {
  enum Type { JNull, JBool, JNum, JStr, JArr, JObj } type = JNull;
  bool b = false;
  double num = 0.0;
  std::string str;
  std::vector<JsonVal> arr;
  std::map<std::string, JsonVal> obj;

  bool Has(const std::string& k) const {
    return type == JObj && obj.find(k) != obj.end();
  }
  const JsonVal& Get(const std::string& k) const {
    static const JsonVal kNull;
    if (type != JObj) return kNull;
    auto it = obj.find(k);
    return it == obj.end() ? kNull : it->second;
  }
  std::string AsStr(const std::string& def = "") const {
    return type == JStr ? str : def;
  }
  int AsInt(int def = 0) const {
    return type == JNum ? static_cast<int>(num) : def;
  }
  bool AsBool(bool def = false) const {
    return type == JBool ? b : def;
  }
};

class JsonParser {
 public:
  explicit JsonParser(const std::string& s) : s_(s), i_(0) {}
  bool Parse(JsonVal& out) {
    SkipWs();
    if (!ParseValue(out)) return false;
    SkipWs();
    return true;
  }

 private:
  const std::string& s_;
  size_t i_;

  void SkipWs() {
    while (i_ < s_.size() && (s_[i_] == ' ' || s_[i_] == '\t' || s_[i_] == '\r' || s_[i_] == '\n'))
      ++i_;
  }
  bool ParseValue(JsonVal& out) {
    SkipWs();
    if (i_ >= s_.size()) return false;
    char c = s_[i_];
    if (c == '"') { out.type = JsonVal::JStr; return ParseString(out.str); }
    if (c == '{') return ParseObject(out);
    if (c == '[') return ParseArray(out);
    if (c == 't' && s_.compare(i_, 4, "true") == 0) {
      i_ += 4; out.type = JsonVal::JBool; out.b = true; return true;
    }
    if (c == 'f' && s_.compare(i_, 5, "false") == 0) {
      i_ += 5; out.type = JsonVal::JBool; out.b = false; return true;
    }
    if (c == 'n' && s_.compare(i_, 4, "null") == 0) {
      i_ += 4; out.type = JsonVal::JNull; return true;
    }
    if (c == '-' || (c >= '0' && c <= '9')) return ParseNumber(out);
    return false;
  }
  bool ParseString(std::string& out) {
    if (i_ >= s_.size() || s_[i_] != '"') return false;
    ++i_;
    out.clear();
    while (i_ < s_.size()) {
      char c = s_[i_++];
      if (c == '"') return true;
      if (c == '\\') {
        if (i_ >= s_.size()) return false;
        char e = s_[i_++];
        switch (e) {
          case '"': out.push_back('"'); break;
          case '\\': out.push_back('\\'); break;
          case '/': out.push_back('/'); break;
          case 'b': out.push_back('\b'); break;
          case 'f': out.push_back('\f'); break;
          case 'n': out.push_back('\n'); break;
          case 'r': out.push_back('\r'); break;
          case 't': out.push_back('\t'); break;
          case 'u': {
            if (i_ + 4 > s_.size()) return false;
            unsigned int cp = 0;
            for (int k = 0; k < 4; ++k) {
              char h = s_[i_++];
              cp <<= 4;
              if (h >= '0' && h <= '9') cp |= (h - '0');
              else if (h >= 'a' && h <= 'f') cp |= (h - 'a' + 10);
              else if (h >= 'A' && h <= 'F') cp |= (h - 'A' + 10);
              else return false;
            }
            // Handle surrogate pairs
            if (cp >= 0xD800 && cp <= 0xDBFF && i_ + 6 <= s_.size() &&
                s_[i_] == '\\' && s_[i_ + 1] == 'u') {
              unsigned int low = 0;
              bool okLow = true;
              for (int k = 0; k < 4; ++k) {
                char h = s_[i_ + 2 + k];
                low <<= 4;
                if (h >= '0' && h <= '9') low |= (h - '0');
                else if (h >= 'a' && h <= 'f') low |= (h - 'a' + 10);
                else if (h >= 'A' && h <= 'F') low |= (h - 'A' + 10);
                else okLow = false;
              }
              if (okLow && low >= 0xDC00 && low <= 0xDFFF) {
                i_ += 6;
                cp = 0x10000 + (((cp - 0xD800) << 10) | (low - 0xDC00));
              }
            }
            if (cp < 0x80) {
              out.push_back(static_cast<char>(cp));
            } else if (cp < 0x800) {
              out.push_back(static_cast<char>(0xC0 | (cp >> 6)));
              out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
            } else if (cp < 0x10000) {
              out.push_back(static_cast<char>(0xE0 | (cp >> 12)));
              out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
              out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
            } else {
              out.push_back(static_cast<char>(0xF0 | (cp >> 18)));
              out.push_back(static_cast<char>(0x80 | ((cp >> 12) & 0x3F)));
              out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
              out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
            }
            break;
          }
          default: out.push_back(e); break;
        }
      } else {
        out.push_back(c);
      }
    }
    return false;
  }
  bool ParseNumber(JsonVal& out) {
    size_t start = i_;
    if (s_[i_] == '-') ++i_;
    while (i_ < s_.size() && s_[i_] >= '0' && s_[i_] <= '9') ++i_;
    if (i_ < s_.size() && s_[i_] == '.') {
      ++i_;
      while (i_ < s_.size() && s_[i_] >= '0' && s_[i_] <= '9') ++i_;
    }
    if (i_ < s_.size() && (s_[i_] == 'e' || s_[i_] == 'E')) {
      ++i_;
      if (i_ < s_.size() && (s_[i_] == '+' || s_[i_] == '-')) ++i_;
      while (i_ < s_.size() && s_[i_] >= '0' && s_[i_] <= '9') ++i_;
    }
    try {
      out.num = std::stod(s_.substr(start, i_ - start));
      out.type = JsonVal::JNum;
      return true;
    } catch (...) {
      return false;
    }
  }
  bool ParseArray(JsonVal& out) {
    out.type = JsonVal::JArr;
    ++i_;
    SkipWs();
    if (i_ < s_.size() && s_[i_] == ']') { ++i_; return true; }
    while (i_ < s_.size()) {
      JsonVal v;
      if (!ParseValue(v)) return false;
      out.arr.push_back(std::move(v));
      SkipWs();
      if (i_ < s_.size() && s_[i_] == ',') { ++i_; continue; }
      if (i_ < s_.size() && s_[i_] == ']') { ++i_; return true; }
      return false;
    }
    return false;
  }
  bool ParseObject(JsonVal& out) {
    out.type = JsonVal::JObj;
    ++i_;
    SkipWs();
    if (i_ < s_.size() && s_[i_] == '}') { ++i_; return true; }
    while (i_ < s_.size()) {
      SkipWs();
      std::string k;
      if (!ParseString(k)) return false;
      SkipWs();
      if (i_ >= s_.size() || s_[i_] != ':') return false;
      ++i_;
      JsonVal v;
      if (!ParseValue(v)) return false;
      out.obj[k] = std::move(v);
      SkipWs();
      if (i_ < s_.size() && s_[i_] == ',') { ++i_; continue; }
      if (i_ < s_.size() && s_[i_] == '}') { ++i_; return true; }
      return false;
    }
    return false;
  }
};

// Convert 0xAABBGGRR <-> #RRGGBB for HTML color picker
std::string AbgrHexToCssRgb(const std::string& raw, const std::string& fallback) {
  if (raw.empty()) return fallback;
  std::string s = raw;
  if (s.rfind("0x", 0) == 0 || s.rfind("0X", 0) == 0) s = s.substr(2);
  if (s.rfind("#", 0) == 0) return raw;
  try {
    unsigned long v = std::stoul(s, nullptr, 16);
    unsigned int r = v & 0xFF;
    unsigned int g = (v >> 8) & 0xFF;
    unsigned int b = (v >> 16) & 0xFF;
    char buf[16];
    snprintf(buf, sizeof(buf), "#%02X%02X%02X", r, g, b);
    return buf;
  } catch (...) {
    return fallback;
  }
}

std::string CssRgbToAbgrHex(const std::string& css, unsigned int alpha = 0xAD) {
  std::string s = css;
  if (!s.empty() && s[0] == '#') s = s.substr(1);
  if (s.size() != 6) return "0xAD2933F0";
  try {
    unsigned int rgb = static_cast<unsigned int>(std::stoul(s, nullptr, 16));
    unsigned int r = (rgb >> 16) & 0xFF;
    unsigned int g = (rgb >> 8) & 0xFF;
    unsigned int b = rgb & 0xFF;
    char buf[16];
    snprintf(buf, sizeof(buf), "0x%02X%02X%02X%02X", alpha & 0xFF, b, g, r);
    return buf;
  } catch (...) {
    return "0xAD2933F0";
  }
}

int CALLBACK EnumFontProc(const LOGFONTW* lf,
                          const TEXTMETRICW*,
                          DWORD,
                          LPARAM lParam) {
  auto* fonts = reinterpret_cast<std::set<std::wstring>*>(lParam);
  if (lf && lf->lfFaceName[0] != L'\0' && lf->lfFaceName[0] != L'@') {
    fonts->insert(lf->lfFaceName);
  }
  return 1;
}

std::vector<std::string> EnumerateSystemFonts() {
  std::set<std::wstring> fontSet;
  HDC hdc = GetDC(nullptr);
  if (hdc) {
    LOGFONTW lf{};
    lf.lfCharSet = DEFAULT_CHARSET;
    EnumFontFamiliesExW(hdc, &lf, EnumFontProc, reinterpret_cast<LPARAM>(&fontSet), 0);
    ReleaseDC(nullptr, hdc);
  }
  std::vector<std::string> result;
  result.reserve(fontSet.size());
  for (const auto& f : fontSet) {
    result.push_back(WideToUtf8(f));
  }
  return result;
}

std::wstring GetWeaselYamlPath(bool preferUser) {
  std::wstring userPath = ConfigBridge::GetUserDataDir() + L"\\weasel.custom.yaml";
  std::wstring userBase = ConfigBridge::GetUserDataDir() + L"\\weasel.yaml";
  if (preferUser) {
    if (GetFileAttributesW(userPath.c_str()) != INVALID_FILE_ATTRIBUTES)
      return userPath;
    if (GetFileAttributesW(userBase.c_str()) != INVALID_FILE_ATTRIBUTES)
      return userBase;
  }
  std::wstring sharedPath = ConfigBridge::GetSharedDataDir() + L"\\weasel.yaml";
  if (GetFileAttributesW(sharedPath.c_str()) != INVALID_FILE_ATTRIBUTES)
    return sharedPath;
  return userPath;
}

// Read scalar from user weasel.custom.yaml (under patch/), then user weasel.yaml, then shared weasel.yaml.
bool ReadWeaselSetting(const std::string& key, std::string& out) {
  std::wstring userCustom = ConfigBridge::GetUserDataDir() + L"\\weasel.custom.yaml";
  if (YamlLineEditor::GetScalar(userCustom, "patch/" + key, out))
    return true;
  std::wstring userYaml = ConfigBridge::GetUserDataDir() + L"\\weasel.yaml";
  if (YamlLineEditor::GetScalar(userYaml, key, out))
    return true;
  std::wstring sharedYaml = ConfigBridge::GetSharedDataDir() + L"\\weasel.yaml";
  if (YamlLineEditor::GetScalar(sharedYaml, key, out))
    return true;
  return false;
}

bool WriteWeaselSetting(const std::string& key, const std::string& rawYamlVal) {
  // Write to user weasel.custom.yaml under `patch:` so upgrades never clobber user tweaks!
  std::wstring userCustom = ConfigBridge::GetUserDataDir() + L"\\weasel.custom.yaml";
  return YamlLineEditor::SetScalar(userCustom, "patch/" + key, rawYamlVal);
}

struct SchemaMeta {
  std::string id;
  std::string name;
};

std::vector<SchemaMeta> DiscoverAvailableSchemas() {
  std::vector<SchemaMeta> list;
  std::set<std::string> seen;
  auto scanDir = [&](const std::wstring& dir) {
    std::error_code ec;
    if (!fs::exists(dir, ec)) return;
    for (const auto& entry : fs::directory_iterator(dir, ec)) {
      if (!entry.is_regular_file()) continue;
      std::wstring fname = entry.path().filename().wstring();
      const std::wstring suffix = L".schema.yaml";
      if (fname.size() <= suffix.size()) continue;
      if (fname.compare(fname.size() - suffix.size(), suffix.size(), suffix) != 0)
        continue;
      std::string id = WideToUtf8(fname.substr(0, fname.size() - suffix.size()));
      if (seen.count(id)) continue;
      seen.insert(id);
      std::string name;
      if (!YamlLineEditor::GetScalar(entry.path().wstring(), "schema/name", name) ||
          name.empty()) {
        name = id;
      }
      list.push_back({id, name});
    }
  };
  scanDir(ConfigBridge::GetUserDataDir());
  scanDir(ConfigBridge::GetSharedDataDir());
  std::sort(list.begin(), list.end(),
            [](const SchemaMeta& a, const SchemaMeta& b) { return a.id < b.id; });
  return list;
}

std::string MakeReply(const std::string& reqId, bool ok, const std::string& dataJson,
                      const std::string& err = "") {
  std::ostringstream oss;
  oss << "{\"id\":\"" << JsonEscape(reqId) << "\",\"ok\":" << (ok ? "true" : "false");
  if (!dataJson.empty()) oss << ",\"data\":" << dataJson;
  if (!err.empty()) oss << ",\"error\":\"" << JsonEscape(err) << "\"";
  oss << "}";
  return oss.str();
}

int CompareSemver(const std::string& a, const std::string& b) {
  auto parse = [](std::string s) {
    if (!s.empty() && (s[0] == 'v' || s[0] == 'V')) s = s.substr(1);
    std::vector<int> nums(3, 0);
    size_t pos = 0;
    for (int k = 0; k < 3 && pos < s.size(); ++k) {
      size_t dot = s.find('.', pos);
      std::string part = (dot == std::string::npos) ? s.substr(pos) : s.substr(pos, dot - pos);
      try { nums[k] = std::stoi(part); } catch (...) {}
      if (dot == std::string::npos) break;
      pos = dot + 1;
    }
    return nums;
  };
  auto va = parse(a);
  auto vb = parse(b);
  for (int k = 0; k < 3; ++k) {
    if (va[k] != vb[k]) return va[k] < vb[k] ? -1 : 1;
  }
  return 0;
}

}  // namespace

ConfigBridge::ConfigBridge(HWND ownerHwnd) : m_ownerHwnd(ownerHwnd) {}

std::wstring ConfigBridge::GetInstallDir() {
  wchar_t buf[MAX_PATH] = {0};
  // Check both 64-bit and WOW64 32-bit registry views (WeaselSetup writes WOW6432Node)
  const REGSAM views[2] = {KEY_READ | KEY_WOW64_32KEY, KEY_READ | KEY_WOW64_64KEY};
  for (REGSAM view : views) {
    HKEY hKey = nullptr;
    if (RegOpenKeyExW(HKEY_LOCAL_MACHINE, L"Software\\TriFecta", 0, view, &hKey) ==
        ERROR_SUCCESS) {
      DWORD sz = sizeof(buf);
      if (RegQueryValueExW(hKey, L"WeaselRoot", nullptr, nullptr,
                           reinterpret_cast<LPBYTE>(buf), &sz) == ERROR_SUCCESS &&
          buf[0] != L'\0') {
        RegCloseKey(hKey);
        return buf;
      }
      RegCloseKey(hKey);
    }
  }
  // Fallback to current executable directory
  GetModuleFileNameW(nullptr, buf, MAX_PATH);
  std::wstring p(buf);
  size_t pos = p.find_last_of(L"\\/");
  return (pos == std::wstring::npos) ? L"." : p.substr(0, pos);
}

std::wstring ConfigBridge::GetSharedDataDir() {
  return GetInstallDir() + L"\\data";
}

std::wstring ConfigBridge::GetUserDataDir() {
  wchar_t buf[MAX_PATH] = {0};
  HKEY hKey = nullptr;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, L"Software\\TriFecta", 0, KEY_READ, &hKey) ==
      ERROR_SUCCESS) {
    DWORD sz = sizeof(buf);
    if (RegQueryValueExW(hKey, L"RimeUserDir", nullptr, nullptr,
                         reinterpret_cast<LPBYTE>(buf), &sz) == ERROR_SUCCESS &&
        buf[0] != L'\0') {
      RegCloseKey(hKey);
      return buf;
    }
    RegCloseKey(hKey);
  }
  if (SUCCEEDED(SHGetFolderPathW(nullptr, CSIDL_APPDATA, nullptr, 0, buf))) {
    return std::wstring(buf) + L"\\TriFecta";
  }
  return GetInstallDir() + L"\\user_data";
}

bool ConfigBridge::RunSilentProcess(const std::wstring& exePath,
                                    const std::wstring& args,
                                    DWORD timeoutMs) {
  if (GetFileAttributesW(exePath.c_str()) == INVALID_FILE_ATTRIBUTES)
    return false;
  std::wstring cmd = L"\"" + exePath + L"\"";
  if (!args.empty()) cmd += L" " + args;
  STARTUPINFOW si{};
  si.cb = sizeof(si);
  si.dwFlags = STARTF_USESHOWWINDOW;
  si.wShowWindow = SW_HIDE;
  PROCESS_INFORMATION pi{};
  std::vector<wchar_t> cmdBuf(cmd.begin(), cmd.end());
  cmdBuf.push_back(L'\0');
  if (!CreateProcessW(exePath.c_str(), cmdBuf.data(), nullptr, nullptr, FALSE,
                      CREATE_NO_WINDOW, nullptr, GetInstallDir().c_str(), &si, &pi)) {
    return false;
  }
  DWORD waitRes = WaitForSingleObject(pi.hProcess, timeoutMs);
  DWORD exitCode = 1;
  if (waitRes == WAIT_OBJECT_0) {
    GetExitCodeProcess(pi.hProcess, &exitCode);
  }
  CloseHandle(pi.hThread);
  CloseHandle(pi.hProcess);
  return waitRes == WAIT_OBJECT_0 && exitCode == 0;
}

void ConfigBridge::StopServer() {
  std::wstring svr = GetInstallDir() + L"\\WeaselServer.exe";
  RunSilentProcess(svr, L"/quit", 5000);
  Sleep(250);
}

void ConfigBridge::StartServer() {
  std::wstring svr = GetInstallDir() + L"\\WeaselServer.exe";
  if (GetFileAttributesW(svr.c_str()) == INVALID_FILE_ATTRIBUTES) return;
  STARTUPINFOW si{};
  si.cb = sizeof(si);
  PROCESS_INFORMATION pi{};
  std::wstring cmd = L"\"" + svr + L"\"";
  std::vector<wchar_t> buf(cmd.begin(), cmd.end());
  buf.push_back(L'\0');
  if (CreateProcessW(svr.c_str(), buf.data(), nullptr, nullptr, FALSE,
                     DETACHED_PROCESS, nullptr, GetInstallDir().c_str(), &si, &pi)) {
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
  }
}

std::string ConfigBridge::HandleMessage(const std::string& requestJson) {
  JsonVal req;
  JsonParser parser(requestJson);
  if (!parser.Parse(req) || req.type != JsonVal::JObj) {
    return MakeReply("", false, "", "Invalid JSON request");
  }
  std::string id = req.Get("id").AsStr();
  std::string action = req.Get("action").AsStr();
  // Re-serialize payload substring cleanly or pass full requestJson
  if (action == "getState") return MakeReply(id, true, HandleGetState());
  if (action == "saveConfig") return HandleSaveConfig(requestJson);
  if (action == "saveUiPrefs") return HandleSaveUiPrefs(requestJson);
  if (action == "saveCustomPhrases") return HandleSaveCustomPhrases(requestJson);
  if (action == "openFolder") return HandleOpenFolder(requestJson);
  if (action == "syncRime") return MakeReply(id, true, HandleSyncRime());
  if (action == "deployRime") return MakeReply(id, true, HandleDeployRime());
  if (action == "exportBackup") return MakeReply(id, true, HandleExportBackup());
  if (action == "importBackup") return MakeReply(id, true, HandleImportBackup());
  if (action == "checkUpdate") return MakeReply(id, true, HandleCheckUpdate());
  if (action == "openUrl") return HandleOpenUrl(requestJson);
  if (action == "uninstall") return MakeReply(id, true, HandleUninstall());
  return MakeReply(id, false, "", "Unknown action: " + action);
}

std::string ConfigBridge::HandleGetState() {
  std::wstring userDir = GetUserDataDir();
  std::wstring defaultCustom = userDir + L"\\default.custom.yaml";
  std::wstring sharedDefault = GetSharedDataDir() + L"\\default.yaml";

  // 1. Schemas
  auto available = DiscoverAvailableSchemas();
  auto enabledSchemas = YamlLineEditor::GetSchemaList(defaultCustom);
  if (enabledSchemas.empty()) {
    // Fall back to default.yaml schema_list
    std::string content;
    if (YamlLineEditor::ReadUtf8File(sharedDefault, content)) {
      std::istringstream iss(content);
      std::string line;
      while (std::getline(iss, line)) {
        size_t pos = line.find("schema:");
        if (pos != std::string::npos) {
          std::string s = line.substr(pos + 7);
          size_t end = s.find_first_of("}#\r\n");
          if (end != std::string::npos) s = s.substr(0, end);
          while (!s.empty() && (s.front() == ' ' || s.front() == '\t')) s.erase(s.begin());
          while (!s.empty() && (s.back() == ' ' || s.back() == '\t')) s.pop_back();
          if (!s.empty()) enabledSchemas.push_back(s);
        }
      }
    }
  }
  if (enabledSchemas.empty()) {
    enabledSchemas = {"luna_pinyin_simp", "luna_pinyin", "bopomofo", "cangjie5",
                      "stroke", "terra_pinyin"};
  }

  std::string primarySchema = enabledSchemas.front();
  std::wstring primaryCustom = userDir + L"\\" + Utf8ToWide(primarySchema) + L".custom.yaml";

  // Match TriFecta luna_pinyin.schema.yaml switch definitions:
  // @2 = zh_hant/zh_hans (0=繁体, 1=简体); luna_pinyin_simp defaults to 1 (简体)
  int swZhReset = (primarySchema == "luna_pinyin_simp") ? 1 : 0;
  std::string zhResetStr;
  if (YamlLineEditor::GetScalar(primaryCustom, "patch/switches/@2/reset", zhResetStr)) {
    try { swZhReset = std::stoi(zhResetStr); } catch (...) {}
  }
  int swTraditional = (swZhReset == 0) ? 1 : 0;
  int swFullShape = 0;
  int swEnglish = 1;
  int swSymbol = 1;
  YamlLineEditor::GetSwitchReset(primaryCustom, "full_shape", swFullShape);
  YamlLineEditor::GetSwitchReset(primaryCustom, "english_candidates", swEnglish);
  YamlLineEditor::GetSwitchReset(primaryCustom, "symbol_candidates", swSymbol);

  int pageSize = 9;
  std::string pageSizeStr;
  if (YamlLineEditor::GetScalar(defaultCustom, "patch/menu/page_size", pageSizeStr)) {
    try { pageSize = std::stoi(pageSizeStr); } catch (...) {}
  }

  // 2. Appearance (weasel.custom.yaml / weasel.yaml)
  std::string colorScheme = "trifecta_light";
  ReadWeaselSetting("style/color_scheme", colorScheme);
  std::string horizontalStr = "true";
  ReadWeaselSetting("style/horizontal", horizontalStr);
  bool horizontal = (horizontalStr != "false" && horizontalStr != "0");
  std::string inlinePreeditStr = "true";
  ReadWeaselSetting("style/inline_preedit", inlinePreeditStr);
  bool inlinePreedit = (inlinePreeditStr != "false" && inlinePreeditStr != "0");
  std::string fontFace = "Microsoft YaHei UI";
  ReadWeaselSetting("style/font_face", fontFace);
  std::string fontPointStr = "15";
  ReadWeaselSetting("style/font_point", fontPointStr);
  int fontPoint = 15;
  try { fontPoint = std::stoi(fontPointStr); } catch (...) {}
  std::string labelFormat = "%s. ";
  ReadWeaselSetting("style/label_format", labelFormat);
  std::string glassOpacityStr = "0.80";
  ReadWeaselSetting("style/glass_opacity", glassOpacityStr);
  int glassOpacity = 80;
  try {
    double v = std::stod(glassOpacityStr);
    glassOpacity = (v <= 1.0 && (glassOpacityStr.find('.') != std::string::npos || v == 0.0 || v == 1.0))
                       ? static_cast<int>(v * 100.0 + 0.5)
                       : static_cast<int>(v + 0.5);
  } catch (...) {}

  std::string triEnabledStr = "true";
  ReadWeaselSetting("group_colors/enabled", triEnabledStr);
  bool triEnabled = (triEnabledStr != "false" && triEnabledStr != "0");
  std::string redHex, yellowHex, greenHex, blueHex;
  ReadWeaselSetting("group_colors/red", redHex);
  ReadWeaselSetting("group_colors/yellow", yellowHex);
  ReadWeaselSetting("group_colors/green", greenHex);
  ReadWeaselSetting("group_colors/highlight", blueHex);
  std::string redCss = AbgrHexToCssRgb(redHex, "#D93831");
  std::string yellowCss = AbgrHexToCssRgb(yellowHex, "#F2B705");
  std::string greenCss = AbgrHexToCssRgb(greenHex, "#10A84B");
  std::string blueCss = AbgrHexToCssRgb(blueHex, "#0078D4");

  // 3. Shortcuts (Windows single-hand Tab defaults + long-press secondary action)
  std::string triMode = "trigger";
  ReadWeaselSetting("group_colors/mode", triMode);
  std::string triggerKey = "Tab";
  ReadWeaselSetting("group_colors/trigger_key", triggerKey);
  std::string dwellSecondKey = "Tab";
  ReadWeaselSetting("group_colors/dwell_second_key", dwellSecondKey);
  std::string dwellThirdKey = "grave";
  ReadWeaselSetting("group_colors/dwell_third_key", dwellThirdKey);
  std::string dwellDefaultStr = "false";
  ReadWeaselSetting("group_colors/dwell_use_default_keys_in_group", dwellDefaultStr);
  bool dwellUseDefault = (dwellDefaultStr == "true" || dwellDefaultStr == "1");
  std::string sliderTriggerKey = "Tab";
  if (!ReadWeaselSetting("group_colors/slider_trigger_key", sliderTriggerKey)) {
    ReadWeaselSetting("group_colors/slider_key", sliderTriggerKey);
  }
  std::string sliderBackKey = "grave";
  ReadWeaselSetting("group_colors/slider_back_key", sliderBackKey);
  std::string lpSecondStr = "true";
  ReadWeaselSetting("group_colors/long_press_as_second_key", lpSecondStr);
  bool longPressAsSecondKey = (lpSecondStr != "false" && lpSecondStr != "0");
  std::string lpMsStr = "260";
  ReadWeaselSetting("group_colors/long_press_ms", lpMsStr);
  int longPressMs = 260;
  try { longPressMs = (std::max)(120, (std::min)(1200, std::stoi(lpMsStr))); } catch (...) {}

  std::string shiftLMode = "commit_code";
  YamlLineEditor::GetScalar(defaultCustom, "patch/ascii_composer/switch_key/Shift_L",
                            shiftLMode);

  // 4. Custom phrases
  std::string customPhraseContent;
  YamlLineEditor::ReadUtf8File(userDir + L"\\custom_phrase.txt", customPhraseContent);

  // 5. UI Prefs
  std::string uiPrefsJson = "{}";
  YamlLineEditor::ReadUtf8File(userDir + L"\\settings_ui.json", uiPrefsJson);
  if (uiPrefsJson.empty() || uiPrefsJson[0] != '{') uiPrefsJson = "{}";

  // 6. Fonts
  auto fonts = EnumerateSystemFonts();

  std::ostringstream oss;
  oss << "{";
  oss << "\"version\":\"" << kAppVersion << "\",";
  oss << "\"userDataDir\":\"" << JsonEscape(WideToUtf8(userDir)) << "\",";
  oss << "\"installDir\":\"" << JsonEscape(WideToUtf8(GetInstallDir())) << "\",";
  oss << "\"availableSchemas\":[";
  for (size_t i = 0; i < available.size(); ++i) {
    if (i) oss << ",";
    oss << "{\"id\":\"" << JsonEscape(available[i].id)
        << "\",\"name\":\"" << JsonEscape(available[i].name) << "\"}";
  }
  oss << "],\"enabledSchemas\":[";
  for (size_t i = 0; i < enabledSchemas.size(); ++i) {
    if (i) oss << ",";
    oss << "\"" << JsonEscape(enabledSchemas[i]) << "\"";
  }
  oss << "],";
  oss << "\"pageSize\":" << pageSize << ",";
  oss << "\"switches\":{"
      << "\"traditionalization\":" << (swTraditional ? "true" : "false") << ","
      << "\"fullShape\":" << (swFullShape ? "true" : "false") << ","
      << "\"englishAssoc\":" << (swEnglish ? "true" : "false") << ","
      << "\"symbolAssoc\":" << (swSymbol ? "true" : "false") << "},";
  oss << "\"appearance\":{"
      << "\"colorScheme\":\"" << JsonEscape(colorScheme) << "\","
      << "\"horizontal\":" << (horizontal ? "true" : "false") << ","
      << "\"inlinePreedit\":" << (inlinePreedit ? "true" : "false") << ","
      << "\"fontFace\":\"" << JsonEscape(fontFace) << "\","
      << "\"fontPoint\":" << fontPoint << ","
      << "\"labelFormat\":\"" << JsonEscape(labelFormat) << "\","
      << "\"glassOpacity\":" << glassOpacity << ","
      << "\"triEnabled\":" << (triEnabled ? "true" : "false") << ","
      << "\"triRed\":\"" << JsonEscape(redCss) << "\","
      << "\"triYellow\":\"" << JsonEscape(yellowCss) << "\","
      << "\"triGreen\":\"" << JsonEscape(greenCss) << "\","
      << "\"triBlue\":\"" << JsonEscape(blueCss) << "\"},";
  oss << "\"shortcuts\":{"
      << "\"triMode\":\"" << JsonEscape(triMode) << "\","
      << "\"triggerKey\":\"" << JsonEscape(triggerKey) << "\","
      << "\"dwellSecondKey\":\"" << JsonEscape(dwellSecondKey) << "\","
      << "\"dwellThirdKey\":\"" << JsonEscape(dwellThirdKey) << "\","
      << "\"dwellUseDefault\":" << (dwellUseDefault ? "true" : "false") << ","
      << "\"sliderTriggerKey\":\"" << JsonEscape(sliderTriggerKey) << "\","
      << "\"sliderBackKey\":\"" << JsonEscape(sliderBackKey) << "\","
      << "\"longPressAsSecondKey\":" << (longPressAsSecondKey ? "true" : "false") << ","
      << "\"longPressMs\":" << longPressMs << ","
      << "\"shiftLMode\":\"" << JsonEscape(shiftLMode) << "\"},";
  oss << "\"customPhraseText\":\"" << JsonEscape(customPhraseContent) << "\",";
  oss << "\"uiPrefs\":" << uiPrefsJson << ",";
  oss << "\"fonts\":[";
  for (size_t i = 0; i < fonts.size(); ++i) {
    if (i) oss << ",";
    oss << "\"" << JsonEscape(fonts[i]) << "\"";
  }
  oss << "]}";
  return oss.str();
}

std::string ConfigBridge::HandleSaveConfig(const std::string& requestJson) {
  JsonVal req;
  JsonParser parser(requestJson);
  if (!parser.Parse(req))
    return MakeReply("", false, "", "Parse failed");
  std::string id = req.Get("id").AsStr();
  const JsonVal& p = req.Get("payload");
  if (p.type != JsonVal::JObj)
    return MakeReply(id, false, "", "Missing payload");

  std::wstring userDir = GetUserDataDir();
  std::wstring defaultCustom = userDir + L"\\default.custom.yaml";

  // 1. Schemas & menu
  std::string primarySchema = "luna_pinyin_simp";
  if (p.Has("enabledSchemas") && p.Get("enabledSchemas").type == JsonVal::JArr &&
      !p.Get("enabledSchemas").arr.empty()) {
    std::vector<std::string> schemas;
    for (const auto& item : p.Get("enabledSchemas").arr) {
      std::string s = item.AsStr();
      if (!s.empty()) schemas.push_back(s);
    }
    if (!schemas.empty()) {
      primarySchema = schemas.front();
      YamlLineEditor::SetSchemaList(defaultCustom, schemas);
    }
  }
  if (p.Has("pageSize")) {
    int ps = (std::max)(3, (std::min)(9, p.Get("pageSize").AsInt(9)));
    YamlLineEditor::SetScalar(defaultCustom, "patch/menu/page_size", std::to_string(ps));
    std::wstring schemaCustom = userDir + L"\\" + Utf8ToWide(primarySchema) + L".custom.yaml";
    YamlLineEditor::SetScalar(schemaCustom, "patch/menu/page_size", std::to_string(ps));
  }

  // 2. Switches on primary schema (matches TriFecta luna_pinyin.schema.yaml)
  if (p.Has("switches") && p.Get("switches").type == JsonVal::JObj) {
    const JsonVal& sw = p.Get("switches");
    std::wstring schemaCustom = userDir + L"\\" + Utf8ToWide(primarySchema) + L".custom.yaml";
    if (sw.Has("traditionalization")) {
      // @2: 0=傳統漢字, 1=简化字
      YamlLineEditor::SetScalar(schemaCustom, "patch/switches/@2/reset",
                                sw.Get("traditionalization").AsBool() ? "0" : "1");
    }
    if (sw.Has("fullShape"))
      YamlLineEditor::SetSwitchReset(schemaCustom, "full_shape",
                                     sw.Get("fullShape").AsBool() ? 1 : 0);
    if (sw.Has("englishAssoc"))
      YamlLineEditor::SetSwitchReset(schemaCustom, "english_candidates",
                                     sw.Get("englishAssoc").AsBool() ? 1 : 0);
    if (sw.Has("symbolAssoc"))
      YamlLineEditor::SetSwitchReset(schemaCustom, "symbol_candidates",
                                     sw.Get("symbolAssoc").AsBool() ? 1 : 0);
  }

  // 3. Appearance -> weasel.custom.yaml
  if (p.Has("appearance") && p.Get("appearance").type == JsonVal::JObj) {
    const JsonVal& ap = p.Get("appearance");
    if (ap.Has("colorScheme"))
      WriteWeaselSetting("style/color_scheme", ap.Get("colorScheme").AsStr("trifecta_light"));
    if (ap.Has("horizontal"))
      WriteWeaselSetting("style/horizontal", ap.Get("horizontal").AsBool(true) ? "true" : "false");
    if (ap.Has("inlinePreedit"))
      WriteWeaselSetting("style/inline_preedit", ap.Get("inlinePreedit").AsBool(true) ? "true" : "false");
    if (ap.Has("fontFace"))
      WriteWeaselSetting("style/font_face", YamlLineEditor::QuoteYamlString(ap.Get("fontFace").AsStr()));
    if (ap.Has("fontPoint")) {
      int fp = (std::max)(9, (std::min)(32, ap.Get("fontPoint").AsInt(15)));
      WriteWeaselSetting("style/font_point", std::to_string(fp));
    }
    if (ap.Has("labelFormat"))
      WriteWeaselSetting("style/label_format", YamlLineEditor::QuoteYamlString(ap.Get("labelFormat").AsStr("%s.")));
    if (ap.Has("glassOpacity")) {
      int gop = (std::max)(0, (std::min)(100, ap.Get("glassOpacity").AsInt(80)));
      char buf[16];
      snprintf(buf, sizeof(buf), "%.2f", gop / 100.0);
      WriteWeaselSetting("style/glass_opacity", buf);
    }
    if (ap.Has("triEnabled"))
      WriteWeaselSetting("group_colors/enabled", ap.Get("triEnabled").AsBool(true) ? "true" : "false");
    if (ap.Has("triRed"))
      WriteWeaselSetting("group_colors/red", CssRgbToAbgrHex(ap.Get("triRed").AsStr("#D93831"), 0xE6));
    if (ap.Has("triYellow"))
      WriteWeaselSetting("group_colors/yellow", CssRgbToAbgrHex(ap.Get("triYellow").AsStr("#F2B705"), 0xE6));
    if (ap.Has("triGreen"))
      WriteWeaselSetting("group_colors/green", CssRgbToAbgrHex(ap.Get("triGreen").AsStr("#10A84B"), 0xE6));
    if (ap.Has("triBlue"))
      WriteWeaselSetting("group_colors/highlight", CssRgbToAbgrHex(ap.Get("triBlue").AsStr("#0078D4"), 0xE6));
  }

  // 4. Shortcuts
  if (p.Has("shortcuts") && p.Get("shortcuts").type == JsonVal::JObj) {
    const JsonVal& sc = p.Get("shortcuts");
    std::wstring userCustom = userDir + L"\\weasel.custom.yaml";
    if (sc.Has("triMode"))
      WriteWeaselSetting("group_colors/mode", sc.Get("triMode").AsStr("trigger"));
    if (sc.Has("triggerKey"))
      WriteWeaselSetting("group_colors/trigger_key", sc.Get("triggerKey").AsStr("Tab"));
    if (sc.Has("dwellSecondKey")) {
      WriteWeaselSetting("group_colors/dwell_second_key", sc.Get("dwellSecondKey").AsStr("Tab"));
      YamlLineEditor::RemoveKey(userCustom, "patch/group_colors/dwell_back_key");
    }
    if (sc.Has("dwellThirdKey"))
      WriteWeaselSetting("group_colors/dwell_third_key", sc.Get("dwellThirdKey").AsStr("grave"));
    if (sc.Has("dwellUseDefault"))
      WriteWeaselSetting("group_colors/dwell_use_default_keys_in_group",
                         sc.Get("dwellUseDefault").AsBool(false) ? "true" : "false");
    if (sc.Has("sliderTriggerKey")) {
      WriteWeaselSetting("group_colors/slider_trigger_key", sc.Get("sliderTriggerKey").AsStr("Tab"));
      YamlLineEditor::RemoveKey(userCustom, "patch/group_colors/slider_key");
    }
    if (sc.Has("sliderBackKey"))
      WriteWeaselSetting("group_colors/slider_back_key", sc.Get("sliderBackKey").AsStr("grave"));
    if (sc.Has("longPressAsSecondKey"))
      WriteWeaselSetting("group_colors/long_press_as_second_key",
                         sc.Get("longPressAsSecondKey").AsBool(true) ? "true" : "false");
    if (sc.Has("longPressMs")) {
      int lpMs = (std::max)(120, (std::min)(1200, sc.Get("longPressMs").AsInt(260)));
      WriteWeaselSetting("group_colors/long_press_ms", std::to_string(lpMs));
    }
    if (sc.Has("shiftLMode")) {
      std::string sm = sc.Get("shiftLMode").AsStr("commit_code");
      YamlLineEditor::SetScalar(defaultCustom, "patch/ascii_composer/switch_key/Shift_L", sm);
      YamlLineEditor::SetScalar(defaultCustom, "patch/ascii_composer/switch_key/Shift_R", sm);
    }
  }

  // 5. Trigger silent redeploy so WeaselServer applies immediately
  std::wstring deployer = GetInstallDir() + L"\\WeaselDeployer.exe";
  bool deployed = RunSilentProcess(deployer, L"/deploy", 60000);

  std::ostringstream oss;
  oss << "{\"deployed\":" << (deployed ? "true" : "false") << "}";
  return MakeReply(id, true, oss.str());
}

std::string ConfigBridge::HandleSaveUiPrefs(const std::string& requestJson) {
  JsonVal req;
  JsonParser parser(requestJson);
  if (!parser.Parse(req)) return MakeReply("", false, "", "Parse failed");
  std::string id = req.Get("id").AsStr();
  // Extract raw JSON string of `payloadRaw`
  std::string raw = req.Get("payloadRaw").AsStr("{}");
  std::wstring path = GetUserDataDir() + L"\\settings_ui.json";
  bool ok = YamlLineEditor::WriteUtf8FileAtomic(path, raw, false);
  return MakeReply(id, ok, "{\"saved\":true}");
}

std::string ConfigBridge::HandleSaveCustomPhrases(const std::string& requestJson) {
  JsonVal req;
  JsonParser parser(requestJson);
  if (!parser.Parse(req)) return MakeReply("", false, "", "Parse failed");
  std::string id = req.Get("id").AsStr();
  std::string text = req.Get("payload").Get("text").AsStr();
  std::wstring path = GetUserDataDir() + L"\\custom_phrase.txt";
  bool ok = YamlLineEditor::WriteUtf8FileAtomic(path, text, true);
  if (ok) {
    RunSilentProcess(GetInstallDir() + L"\\WeaselDeployer.exe", L"/deploy", 60000);
  }
  return MakeReply(id, ok, "{\"saved\":true}");
}

std::string ConfigBridge::HandleOpenFolder(const std::string& requestJson) {
  JsonVal req;
  JsonParser parser(requestJson);
  if (!parser.Parse(req)) return MakeReply("", false, "", "Parse failed");
  std::string id = req.Get("id").AsStr();
  std::string target = req.Get("payload").Get("target").AsStr("user");
  std::wstring dir = (target == "install") ? GetInstallDir() : GetUserDataDir();
  CreateDirectoryW(dir.c_str(), nullptr);
  ShellExecuteW(m_ownerHwnd, L"open", dir.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
  return MakeReply(id, true, "{\"opened\":true}");
}

std::string ConfigBridge::HandleSyncRime() {
  bool ok = RunSilentProcess(GetInstallDir() + L"\\WeaselDeployer.exe", L"/sync", 60000);
  return std::string("{\"synced\":") + (ok ? "true}" : "false}");
}

std::string ConfigBridge::HandleDeployRime() {
  bool ok = RunSilentProcess(GetInstallDir() + L"\\WeaselDeployer.exe", L"/deploy", 60000);
  return std::string("{\"deployed\":") + (ok ? "true}" : "false}");
}

std::string ConfigBridge::HandleExportBackup() {
  wchar_t fileBuf[MAX_PATH] = L"TriFecta-Backup.zip";
  OPENFILENAMEW ofn{};
  ofn.lStructSize = sizeof(ofn);
  ofn.hwndOwner = m_ownerHwnd;
  ofn.lpstrFilter = L"TriFecta 备份压缩包 (*.zip)\0*.zip\0";
  ofn.lpstrFile = fileBuf;
  ofn.nMaxFile = MAX_PATH;
  ofn.lpstrDefExt = L"zip";
  ofn.Flags = OFN_OVERWRITEPROMPT | OFN_PATHMUSTEXIST;
  if (!GetSaveFileNameW(&ofn)) {
    return "{\"cancelled\":true}";
  }
  std::wstring destZip(fileBuf);
  std::wstring userDir = GetUserDataDir();

  // Stage files cleanly into %TEMP%\TriFectaBackupStage matching macOS layout
  wchar_t tmpRoot[MAX_PATH] = {0};
  GetTempPathW(MAX_PATH, tmpRoot);
  std::wstring stageDir = std::wstring(tmpRoot) + L"TriFectaBackupStage_" +
                          std::to_wstring(GetTickCount64());
  std::error_code ec;
  fs::create_directories(stageDir + L"\\config", ec);

  StopServer();

  // Copy YAML configs + custom_phrase.txt + *.userdb
  if (fs::exists(userDir, ec)) {
    for (const auto& entry : fs::directory_iterator(userDir, ec)) {
      std::wstring name = entry.path().filename().wstring();
      if (entry.is_regular_file()) {
        if (name.size() > 5 && name.compare(name.size() - 5, 5, L".yaml") == 0) {
          fs::copy_file(entry.path(), fs::path(stageDir) / L"config" / name,
                        fs::copy_options::overwrite_existing, ec);
        } else if (name == L"custom_phrase.txt" || name == L"settings_ui.json") {
          fs::copy_file(entry.path(), fs::path(stageDir) / name,
                        fs::copy_options::overwrite_existing, ec);
        }
      } else if (entry.is_directory()) {
        if (name.size() > 7 && name.compare(name.size() - 7, 7, L".userdb") == 0) {
          fs::copy(entry.path(), fs::path(stageDir) / name,
                   fs::copy_options::recursive | fs::copy_options::overwrite_existing, ec);
        }
      }
    }
  }
  // Write manifest compatible with macOS TriFecta-配置备份.json
  std::string manifest =
      std::string("{\"app\":\"TriFecta\",\"platform\":\"windows\",\"version\":\"") +
      kAppVersion + "\"}";
  YamlLineEditor::WriteUtf8FileAtomic(stageDir + L"\\TriFecta-配置备份.json", manifest, false);

  // Zip via bundled 7z.exe (fast, silent) or PowerShell fallback
  DeleteFileW(destZip.c_str());
  bool zipped = false;
  std::wstring sevenZ = GetInstallDir() + L"\\7z.exe";
  if (GetFileAttributesW(sevenZ.c_str()) != INVALID_FILE_ATTRIBUTES) {
    zipped = RunSilentProcess(sevenZ, L"a -tzip -y \"" + destZip + L"\" \"" + stageDir + L"\\*\"",
                              60000);
  }
  if (!zipped) {
    std::wstring psCmd = L"-NoProfile -Command \"Compress-Archive -Path '" + stageDir +
                         L"\\*' -DestinationPath '" + destZip + L"' -Force\"";
    zipped = RunSilentProcess(L"C:\\Windows\\System32\\WindowsPowerShell\\v1.0\\powershell.exe",
                              psCmd, 60000);
  }

  fs::remove_all(stageDir, ec);
  StartServer();

  return std::string("{\"exported\":") + (zipped ? "true" : "false") +
         ",\"path\":\"" + JsonEscape(WideToUtf8(destZip)) + "\"}";
}

std::string ConfigBridge::HandleImportBackup() {
  wchar_t fileBuf[MAX_PATH] = {0};
  OPENFILENAMEW ofn{};
  ofn.lStructSize = sizeof(ofn);
  ofn.hwndOwner = m_ownerHwnd;
  ofn.lpstrFilter = L"TriFecta 备份压缩包 (*.zip)\0*.zip\0";
  ofn.lpstrFile = fileBuf;
  ofn.nMaxFile = MAX_PATH;
  ofn.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST;
  if (!GetOpenFileNameW(&ofn)) {
    return "{\"cancelled\":true}";
  }
  std::wstring srcZip(fileBuf);
  std::wstring userDir = GetUserDataDir();

  wchar_t tmpRoot[MAX_PATH] = {0};
  GetTempPathW(MAX_PATH, tmpRoot);
  std::wstring stageDir = std::wstring(tmpRoot) + L"TriFectaRestoreStage_" +
                          std::to_wstring(GetTickCount64());
  std::error_code ec;
  fs::create_directories(stageDir, ec);

  bool unzipped = false;
  std::wstring sevenZ = GetInstallDir() + L"\\7z.exe";
  if (GetFileAttributesW(sevenZ.c_str()) != INVALID_FILE_ATTRIBUTES) {
    unzipped = RunSilentProcess(sevenZ, L"x -y -o\"" + stageDir + L"\" \"" + srcZip + L"\"", 60000);
  }
  if (!unzipped) {
    std::wstring psCmd = L"-NoProfile -Command \"Expand-Archive -Path '" + srcZip +
                         L"' -DestinationPath '" + stageDir + L"' -Force\"";
    unzipped = RunSilentProcess(L"C:\\Windows\\System32\\WindowsPowerShell\\v1.0\\powershell.exe",
                                psCmd, 60000);
  }
  if (!unzipped) {
    fs::remove_all(stageDir, ec);
    return "{\"imported\":false}";
  }

  StopServer();
  fs::create_directories(userDir, ec);

  // Restore config/*.yaml
  fs::path cfgDir = fs::path(stageDir) / L"config";
  if (fs::exists(cfgDir, ec)) {
    for (const auto& entry : fs::directory_iterator(cfgDir, ec)) {
      if (entry.is_regular_file()) {
        std::wstring fname = entry.path().filename().wstring();
        // Skip macOS-specific squirrel.yaml on Windows to avoid confusion, preserve Rime YAMLs
        if (fname == L"squirrel.yaml" || fname == L"squirrel.custom.yaml")
          continue;
        fs::copy_file(entry.path(), fs::path(userDir) / fname,
                      fs::copy_options::overwrite_existing, ec);
      }
    }
  }
  // Restore custom_phrase.txt, settings_ui.json, and *.userdb
  for (const auto& entry : fs::directory_iterator(stageDir, ec)) {
    std::wstring name = entry.path().filename().wstring();
    if (entry.is_regular_file() &&
        (name == L"custom_phrase.txt" || name == L"settings_ui.json")) {
      fs::copy_file(entry.path(), fs::path(userDir) / name,
                    fs::copy_options::overwrite_existing, ec);
    } else if (entry.is_directory() && name.size() > 7 &&
               name.compare(name.size() - 7, 7, L".userdb") == 0) {
      fs::remove_all(fs::path(userDir) / name, ec);
      fs::copy(entry.path(), fs::path(userDir) / name,
               fs::copy_options::recursive | fs::copy_options::overwrite_existing, ec);
    }
  }

  fs::remove_all(stageDir, ec);
  RunSilentProcess(GetInstallDir() + L"\\WeaselDeployer.exe", L"/deploy", 60000);
  StartServer();
  return "{\"imported\":true}";
}

std::string ConfigBridge::HandleCheckUpdate() {
  std::string body;
  HINTERNET hSession = WinHttpOpen(L"TriFecta-Windows/1.1.7",
                                   WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
                                   WINHTTP_NO_PROXY_NAME,
                                   WINHTTP_NO_PROXY_BYPASS, 0);
  if (hSession) {
    WinHttpSetTimeouts(hSession, 5000, 5000, 5000, 8000);
    HINTERNET hConnect =
        WinHttpConnect(hSession, L"api.github.com", INTERNET_DEFAULT_HTTPS_PORT, 0);
    if (hConnect) {
      HINTERNET hRequest = WinHttpOpenRequest(
          hConnect, L"GET", L"/repos/thesadbee/TriFecta/releases/latest", nullptr,
          WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, WINHTTP_FLAG_SECURE);
      if (hRequest) {
        if (WinHttpSendRequest(hRequest, L"Accept: application/vnd.github+json\r\n",
                               static_cast<DWORD>(-1), WINHTTP_NO_REQUEST_DATA, 0, 0, 0) &&
            WinHttpReceiveResponse(hRequest, nullptr)) {
          DWORD avail = 0;
          while (WinHttpQueryDataAvailable(hRequest, &avail) && avail > 0) {
            std::string chunk(avail, '\0');
            DWORD read = 0;
            if (WinHttpReadData(hRequest, &chunk[0], avail, &read) && read > 0) {
              body.append(chunk.data(), read);
            } else {
              break;
            }
            if (body.size() > 512 * 1024) break;
          }
        }
        WinHttpCloseHandle(hRequest);
      }
      WinHttpCloseHandle(hConnect);
    }
    WinHttpCloseHandle(hSession);
  }

  if (body.empty()) {
    return "{\"ok\":false,\"error\":\"无法连接 GitHub Releases，请检查网络\"}";
  }
  JsonVal parsed;
  JsonParser jp(body);
  if (!jp.Parse(parsed) || parsed.type != JsonVal::JObj) {
    return "{\"ok\":false,\"error\":\"解析版本信息失败\"}";
  }
  std::string tag = parsed.Get("tag_name").AsStr();
  std::string htmlUrl = parsed.Get("html_url").AsStr("https://github.com/thesadbee/TriFecta/releases");
  std::string notes = parsed.Get("body").AsStr();
  if (notes.size() > 600) notes = notes.substr(0, 600) + "...";
  bool hasUpdate = !tag.empty() && CompareSemver(kAppVersion, tag) < 0;

  std::ostringstream oss;
  oss << "{\"ok\":true,\"current\":\"" << kAppVersion << "\",\"latest\":\""
      << JsonEscape(tag) << "\",\"hasUpdate\":" << (hasUpdate ? "true" : "false")
      << ",\"url\":\"" << JsonEscape(htmlUrl) << "\",\"notes\":\"" << JsonEscape(notes) << "\"}";
  return oss.str();
}

std::string ConfigBridge::HandleOpenUrl(const std::string& requestJson) {
  JsonVal req;
  JsonParser parser(requestJson);
  if (!parser.Parse(req)) return MakeReply("", false, "", "Parse failed");
  std::string id = req.Get("id").AsStr();
  std::string url = req.Get("payload").Get("url").AsStr();
  if (url.rfind("https://", 0) == 0 || url.rfind("http://", 0) == 0) {
    ShellExecuteW(m_ownerHwnd, L"open", Utf8ToWide(url).c_str(), nullptr, nullptr, SW_SHOWNORMAL);
    return MakeReply(id, true, "{\"opened\":true}");
  }
  return MakeReply(id, false, "", "Unsupported URL scheme");
}

std::string ConfigBridge::HandleUninstall() {
  std::wstring uninst = GetInstallDir() + L"\\uninstall.exe";
  if (GetFileAttributesW(uninst.c_str()) == INVALID_FILE_ATTRIBUTES) {
    return "{\"launched\":false,\"error\":\"未找到 uninstall.exe（请通过安装包安装后再使用一键卸载）\"}";
  }
  HINSTANCE res = ShellExecuteW(m_ownerHwnd, L"runas", uninst.c_str(), nullptr,
                                GetInstallDir().c_str(), SW_SHOWNORMAL);
  bool launched = reinterpret_cast<INT_PTR>(res) > 32;
  return std::string("{\"launched\":") + (launched ? "true}" : "false}");
}

}  // namespace trifecta
