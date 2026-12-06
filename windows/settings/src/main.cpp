#include <Windows.h>
#include <dwmapi.h>
#include <wrl.h>
#include <WebView2.h>

#include <memory>
#include <string>
#include <thread>

#include "../res/resource.h"
#include "ConfigBridge.h"

#pragma comment(lib, "dwmapi.lib")
#pragma comment(lib, "ole32.lib")
#pragma comment(lib, "advapi32.lib")
#pragma comment(lib, "user32.lib")

using Microsoft::WRL::Callback;
using Microsoft::WRL::ComPtr;

namespace {

constexpr wchar_t kWndClass[] = L"TriFectaSettingsWindowClass";
constexpr wchar_t kMutexName[] = L"Global\\TriFectaSettingsSingleInstance";
constexpr UINT WM_APP_BRIDGE_REPLY = WM_APP + 101;

ComPtr<ICoreWebView2Controller> g_controller;
ComPtr<ICoreWebView2> g_webview;
std::unique_ptr<trifecta::ConfigBridge> g_bridge;
HWND g_hwnd = nullptr;

std::string WideToUtf8(const std::wstring& ws) {
  if (ws.empty()) return {};
  int n = WideCharToMultiByte(CP_UTF8, 0, ws.data(), static_cast<int>(ws.size()),
                              nullptr, 0, nullptr, nullptr);
  std::string out(n, '\0');
  WideCharToMultiByte(CP_UTF8, 0, ws.data(), static_cast<int>(ws.size()),
                      &out[0], n, nullptr, nullptr);
  return out;
}

std::wstring Utf8ToWide(const std::string& s) {
  if (s.empty()) return {};
  int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()),
                              nullptr, 0);
  std::wstring out(n, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()),
                      &out[0], n);
  return out;
}

bool IsSystemDarkMode() {
  DWORD value = 1;
  DWORD sz = sizeof(value);
  if (RegGetValueW(HKEY_CURRENT_USER,
                   L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
                   L"AppsUseLightTheme", RRF_RT_REG_DWORD, nullptr, &value, &sz) == ERROR_SUCCESS) {
    return value == 0;
  }
  return false;
}

void ApplyTitleBarTheme(HWND hwnd, bool dark) {
  BOOL useDark = dark ? TRUE : FALSE;
  // 20 = DWMWA_USE_IMMERSIVE_DARK_MODE (Win10 20H1+ / Win11)
  DwmSetWindowAttribute(hwnd, 20, &useDark, sizeof(useDark));
}

std::wstring LoadEmbeddedHtml() {
  HRSRC hRes = FindResourceW(nullptr, MAKEINTRESOURCEW(IDR_HTML_UI), RT_RCDATA);
  if (!hRes) return L"<html><body><h3>UI resource missing</h3></body></html>";
  HGLOBAL hData = LoadResource(nullptr, hRes);
  if (!hData) return L"";
  DWORD size = SizeofResource(nullptr, hRes);
  const char* ptr = static_cast<const char*>(LockResource(hData));
  if (!ptr || size == 0) return L"";
  std::string utf8(ptr, size);
  if (utf8.size() >= 3 && static_cast<unsigned char>(utf8[0]) == 0xEF &&
      static_cast<unsigned char>(utf8[1]) == 0xBB &&
      static_cast<unsigned char>(utf8[2]) == 0xBF) {
    utf8.erase(0, 3);
  }
  return Utf8ToWide(utf8);
}

void ResizeWebView() {
  if (!g_controller || !g_hwnd) return;
  RECT rc{};
  GetClientRect(g_hwnd, &rc);
  g_controller->put_Bounds(rc);
}

void InitWebView(HWND hwnd) {
  // Store WebView2 user data cleanly inside %TEMP%\TriFectaSettingsWebView2
  wchar_t tmp[MAX_PATH] = {0};
  GetTempPathW(MAX_PATH, tmp);
  std::wstring userDataFolder = std::wstring(tmp) + L"TriFectaSettingsWebView2";

  HRESULT hr = CreateCoreWebView2EnvironmentWithOptions(
      nullptr, userDataFolder.c_str(), nullptr,
      Callback<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler>(
          [hwnd](HRESULT envHr, ICoreWebView2Environment* env) -> HRESULT {
            if (FAILED(envHr) || !env) {
              MessageBoxW(hwnd,
                          L"未能初始化 Microsoft Edge WebView2 运行时。\n"
                          L"Windows 11 默认内置该组件；如在旧版 Windows 10 上运行，请先安装 Microsoft Edge WebView2 Runtime。",
                          L"TriFecta 设置", MB_ICONERROR | MB_OK);
              PostQuitMessage(1);
              return envHr;
            }
            env->CreateCoreWebView2Controller(
                hwnd,
                Callback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>(
                    [hwnd](HRESULT ctrlHr, ICoreWebView2Controller* controller) -> HRESULT {
                      if (FAILED(ctrlHr) || !controller) return ctrlHr;
                      g_controller = controller;
                      g_controller->get_CoreWebView2(&g_webview);
                      ResizeWebView();

                      ComPtr<ICoreWebView2Settings> settings;
                      if (SUCCEEDED(g_webview->get_Settings(&settings)) && settings) {
                        settings->put_IsStatusBarEnabled(FALSE);
                        settings->put_AreDefaultContextMenusEnabled(FALSE);
                        settings->put_IsZoomControlEnabled(FALSE);
                      }

                      g_webview->add_WebMessageReceived(
                          Callback<ICoreWebView2WebMessageReceivedEventHandler>(
                              [hwnd](ICoreWebView2*,
                                     ICoreWebView2WebMessageReceivedEventArgs* args) -> HRESULT {
                                LPWSTR rawMsg = nullptr;
                                if (SUCCEEDED(args->get_WebMessageAsJson(&rawMsg)) && rawMsg) {
                                  std::string reqJson = WideToUtf8(rawMsg);
                                  CoTaskMemFree(rawMsg);

                                  // Check if UI requests native titlebar dark/light update
                                  if (reqJson.find("\"action\":\"setTitlebarTheme\"") != std::string::npos) {
                                    bool dark = (reqJson.find("\"dark\":true") != std::string::npos);
                                    ApplyTitleBarTheme(hwnd, dark);
                                    return S_OK;
                                  }

                                  // Run file dialogs / UI-bound actions on UI thread; heavy deploy/network on worker thread
                                  bool needsUiThread =
                                      reqJson.find("\"action\":\"exportBackup\"") != std::string::npos ||
                                      reqJson.find("\"action\":\"importBackup\"") != std::string::npos ||
                                      reqJson.find("\"action\":\"openFolder\"") != std::string::npos ||
                                      reqJson.find("\"action\":\"openUrl\"") != std::string::npos ||
                                      reqJson.find("\"action\":\"uninstall\"") != std::string::npos;

                                  if (needsUiThread) {
                                    std::string reply = g_bridge->HandleMessage(reqJson);
                                    std::wstring wReply = Utf8ToWide(reply);
                                    if (g_webview) g_webview->PostWebMessageAsJson(wReply.c_str());
                                  } else {
                                    std::thread([hwnd, reqJson]() {
                                      std::string reply = g_bridge->HandleMessage(reqJson);
                                      auto* pReply = new std::wstring(Utf8ToWide(reply));
                                      if (!PostMessageW(hwnd, WM_APP_BRIDGE_REPLY, 0,
                                                        reinterpret_cast<LPARAM>(pReply))) {
                                        delete pReply;
                                      }
                                    }).detach();
                                  }
                                }
                                return S_OK;
                              })
                              .Get(),
                          nullptr);

                      std::wstring html = LoadEmbeddedHtml();
                      g_webview->NavigateToString(html.c_str());
                      return S_OK;
                    })
                    .Get());
            return S_OK;
          })
          .Get());

  if (FAILED(hr)) {
    MessageBoxW(hwnd,
                L"创建 WebView2 环境失败，请确认系统已安装 Edge WebView2 Runtime。",
                L"TriFecta 设置", MB_ICONERROR | MB_OK);
    PostQuitMessage(1);
  }
}

LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam) {
  switch (msg) {
    case WM_SIZE:
      ResizeWebView();
      return 0;
    case WM_GETMINMAXINFO: {
      auto* mmi = reinterpret_cast<MINMAXINFO*>(lParam);
      mmi->ptMinTrackSize.x = 780;
      mmi->ptMinTrackSize.y = 540;
      return 0;
    }
    case WM_SETTINGCHANGE:
      ApplyTitleBarTheme(hwnd, IsSystemDarkMode());
      return 0;
    case WM_APP_BRIDGE_REPLY: {
      auto* pReply = reinterpret_cast<std::wstring*>(lParam);
      if (pReply) {
        if (g_webview) {
          g_webview->PostWebMessageAsJson(pReply->c_str());
        }
        delete pReply;
      }
      return 0;
    }
    case WM_DESTROY:
      if (g_controller) {
        g_controller->Close();
        g_controller.Reset();
      }
      g_webview.Reset();
      PostQuitMessage(0);
      return 0;
  }
  return DefWindowProcW(hwnd, msg, wParam, lParam);
}

}  // namespace

int WINAPI wWinMain(HINSTANCE hInstance, HINSTANCE, LPWSTR, int nCmdShow) {
  SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);

  // Single instance check: focus existing window if already open
  HANDLE hMutex = CreateMutexW(nullptr, TRUE, kMutexName);
  if (hMutex && GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing = FindWindowW(kWndClass, nullptr);
    if (existing) {
      ShowWindow(existing, SW_RESTORE);
      SetForegroundWindow(existing);
    }
    CloseHandle(hMutex);
    return 0;
  }

  CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  WNDCLASSEXW wc{};
  wc.cbSize = sizeof(wc);
  wc.lpfnWndProc = WndProc;
  wc.hInstance = hInstance;
  wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
  wc.hIcon = LoadIconW(hInstance, MAKEINTRESOURCEW(IDI_APP_ICON));
  wc.hIconSm = LoadIconW(hInstance, MAKEINTRESOURCEW(IDI_APP_ICON));
  wc.hbrBackground = reinterpret_cast<HBRUSH>(COLOR_WINDOW + 1);
  wc.lpszClassName = kWndClass;
  RegisterClassExW(&wc);

  // Center 920x640 (DPI-scaled) window on primary monitor
  UINT dpi = GetDpiForSystem();
  int w = MulDiv(920, dpi, 96);
  int h = MulDiv(640, dpi, 96);
  int sx = GetSystemMetrics(SM_CXSCREEN);
  int sy = GetSystemMetrics(SM_CYSCREEN);
  int x = (sx - w) / 2;
  int y = (sy - h) / 2;

  g_hwnd = CreateWindowExW(
      0, kWndClass, L"TriFecta 输入法设置",
      WS_OVERLAPPEDWINDOW, x, y, w, h,
      nullptr, nullptr, hInstance, nullptr);

  if (!g_hwnd) {
    CoUninitialize();
    if (hMutex) CloseHandle(hMutex);
    return 1;
  }

  ApplyTitleBarTheme(g_hwnd, IsSystemDarkMode());
  g_bridge = std::make_unique<trifecta::ConfigBridge>(g_hwnd);

  ShowWindow(g_hwnd, nCmdShow);
  UpdateWindow(g_hwnd);
  InitWebView(g_hwnd);

  MSG msg{};
  while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
    TranslateMessage(&msg);
    DispatchMessageW(&msg);
  }

  g_bridge.reset();
  CoUninitialize();
  if (hMutex) CloseHandle(hMutex);
  return 0;
}
