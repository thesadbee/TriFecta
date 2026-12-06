#pragma once

#include <Windows.h>
#include <string>

namespace trifecta {

class ConfigBridge {
 public:
  explicit ConfigBridge(HWND ownerHwnd);

  // Process a JSON request string from WebView2 JS and return a JSON response string.
  std::string HandleMessage(const std::string& requestJson);

  static std::wstring GetUserDataDir();
  static std::wstring GetInstallDir();
  static std::wstring GetSharedDataDir();

 private:
  HWND m_ownerHwnd;

  std::string HandleGetState();
  std::string HandleSaveConfig(const std::string& payloadJson);
  std::string HandleSaveUiPrefs(const std::string& payloadJson);
  std::string HandleSaveCustomPhrases(const std::string& payloadJson);
  std::string HandleOpenFolder(const std::string& payloadJson);
  std::string HandleSyncRime();
  std::string HandleDeployRime();
  std::string HandleExportBackup();
  std::string HandleImportBackup();
  std::string HandleCheckUpdate();
  std::string HandleOpenUrl(const std::string& payloadJson);
  std::string HandleUninstall();

  static bool RunSilentProcess(const std::wstring& exePath,
                               const std::wstring& args,
                               DWORD timeoutMs = 60000);
  static void StopServer();
  static void StartServer();
};

}  // namespace trifecta
