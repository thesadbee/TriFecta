#pragma once

#include <string>
#include <vector>
#include <utility>

namespace trifecta {

// Surgical line-by-line YAML editor matching macOS TriFectaSettingsCore/YamlLineEditor.swift.
// Preserves user comments, blank lines, and untouched keys. Writes .bak backup + atomic rename.
class YamlLineEditor {
 public:
  // Read a scalar value at a slash-separated path (e.g. "style/font_point", "group_colors/red",
  // "patch/ascii_composer/switch_key/Shift_L"). Returns true if found.
  static bool GetScalar(const std::wstring& filePath,
                        const std::string& slashPath,
                        std::string& outValue);

  // Set or insert a scalar value at a slash-separated path (raw YAML value string, e.g. "15",
  // "true", "\"Microsoft YaHei\"", "0xAD2933F0").
  static bool SetScalar(const std::wstring& filePath,
                        const std::string& slashPath,
                        const std::string& rawYamlValue);

  // Remove a key (and its children block) at a slash-separated path if present.
  static bool RemoveKey(const std::wstring& filePath,
                        const std::string& slashPath);

  // Read patch/schema_list -> list of schema IDs.
  static std::vector<std::string> GetSchemaList(const std::wstring& filePath);

  // Write patch/schema_list cleanly (preserves other keys in default.custom.yaml).
  static bool SetSchemaList(const std::wstring& filePath,
                            const std::vector<std::string>& schemas);

  // Read switches/@N/reset or switches/@name/reset style overrides in <schema>.custom.yaml.
  static bool GetSwitchReset(const std::wstring& filePath,
                             const std::string& switchName,
                             int& outReset);

  // Set switches reset in <schema>.custom.yaml under patch/switches.
  static bool SetSwitchReset(const std::wstring& filePath,
                             const std::string& switchName,
                             int resetValue);

  // Utility helpers for UTF-8 file I/O with atomic save + .bak backup.
  static bool ReadUtf8File(const std::wstring& filePath, std::string& out);
  static bool WriteUtf8FileAtomic(const std::wstring& filePath,
                                  const std::string& content,
                                  bool createBackup = true);
  static std::string QuoteYamlString(const std::string& s);
  static std::string UnquoteYamlScalar(const std::string& raw);
};

}  // namespace trifecta
