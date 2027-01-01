#include "flutter_window.h"

#include <optional>
#include <string>
#include <vector>

#include "flutter/generated_plugin_registrant.h"
#include <flutter/standard_method_codec.h>
#include <winrt/Windows.ApplicationModel.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Services.Store.h>
#include <winrt/base.h>

namespace {
constexpr char kUpdateChannelName[] = "icarus/update_checker";
constexpr char kCheckWindowsStoreUpdateMethod[] = "checkWindowsStoreUpdate";
constexpr char kOverlayChannelName[] = "pango/overlay";
constexpr int kHotkeyStop = 0x51;
constexpr int kHotkeyHide = 0x52;

std::wstring Utf16(const std::string& utf8) {
  if (utf8.empty()) {
    return L"";
  }
  const int n = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, nullptr, 0);
  std::wstring out(n ? n - 1 : 0, L'\0');
  if (n > 1) {
    MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, out.data(), n);
  }
  return out;
}
}

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  update_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), kUpdateChannelName,
          &flutter::StandardMethodCodec::GetInstance());

  update_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == kCheckWindowsStoreUpdateMethod) {
          result->Success(flutter::EncodableValue(CheckWindowsStoreUpdate()));
          return;
        }

        result->NotImplemented();
      });

  overlay_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), kOverlayChannelName,
          &flutter::StandardMethodCodec::GetInstance());
  overlay_.SetActionHandler([this](const std::string& action) {
    EmitOverlayAction(action);
  });
  overlay_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) { HandleOverlayCall(call, std::move(result)); });

  RegisterHotKey(GetHandle(), kHotkeyStop, MOD_CONTROL | MOD_SHIFT, VK_F9);
  RegisterHotKey(GetHandle(), kHotkeyHide, MOD_CONTROL | MOD_SHIFT, VK_F10);

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  UnregisterHotKey(GetHandle(), kHotkeyStop);
  UnregisterHotKey(GetHandle(), kHotkeyHide);
  overlay_.Hide();
  overlay_channel_.reset();
  update_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_HOTKEY:
      if (wparam == kHotkeyStop) {
        EmitOverlayAction("stop");
        return 0;
      }
      if (wparam == kHotkeyHide) {
        overlay_.SetCaptionsVisible(!overlay_.captions_visible());
        EmitOverlayAction("toggleCaptions");
        return 0;
      }
      break;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_SYSCOMMAND:
      // Alt or F10 on its own arrives here and would put the window in menu
      // mode, where the next key goes to a menu this window doesn't show.
      // Alt is for keeping items on the map. Alt+Space names a key, so it
      // still opens the window menu.
      if ((wparam & 0xFFF0) == SC_KEYMENU && lparam == 0) {
        return 0;
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}

void FlutterWindow::EmitOverlayAction(const std::string& action) {
  if (!overlay_channel_) {
    return;
  }
  overlay_channel_->InvokeMethod(
      "action", std::make_unique<flutter::EncodableValue>(action));
}

void FlutterWindow::HandleOverlayCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
  if (call.method_name() == "show") {
    result->Success(flutter::EncodableValue(overlay_.Show()));
    return;
  }
  if (call.method_name() == "hide") {
    overlay_.Hide();
    result->Success();
    return;
  }
  if (call.method_name() == "setCaptionsVisible" && args) {
    auto it = args->find(flutter::EncodableValue("visible"));
    if (it != args->end()) {
      if (const auto* visible = std::get_if<bool>(&it->second)) {
        overlay_.SetCaptionsVisible(*visible);
      }
    }
    result->Success();
    return;
  }
  if (call.method_name() == "setStatus" && args) {
    auto it = args->find(flutter::EncodableValue("status"));
    if (it != args->end()) {
      if (const auto* text = std::get_if<std::string>(&it->second)) {
        overlay_.SetStatus(Utf16(*text));
      }
    }
    result->Success();
    return;
  }
  if (call.method_name() == "setCaptions" && args) {
    std::vector<std::wstring> lines;
    std::vector<bool> dimmed;
    auto lit = args->find(flutter::EncodableValue("lines"));
    auto dit = args->find(flutter::EncodableValue("dimmed"));
    if (lit != args->end()) {
      if (const auto* list = std::get_if<flutter::EncodableList>(&lit->second)) {
        for (const auto& item : *list) {
          if (const auto* text = std::get_if<std::string>(&item)) {
            lines.push_back(Utf16(*text));
          }
        }
      }
    }
    if (dit != args->end()) {
      if (const auto* list = std::get_if<flutter::EncodableList>(&dit->second)) {
        for (const auto& item : *list) {
          dimmed.push_back(std::get_if<bool>(&item) ? std::get<bool>(item)
                                                    : false);
        }
      }
    }
    overlay_.SetCaptions(lines, dimmed);
    result->Success();
    return;
  }
  result->NotImplemented();
}

flutter::EncodableMap FlutterWindow::CheckWindowsStoreUpdate() const {
  flutter::EncodableMap payload;
  payload[flutter::EncodableValue("source")] =
      flutter::EncodableValue("windows_store");
  payload[flutter::EncodableValue("isSupported")] =
      flutter::EncodableValue(false);
  payload[flutter::EncodableValue("isUpdateAvailable")] =
      flutter::EncodableValue(false);

  try {
    // Throws on unpackaged desktop runs where Package identity is unavailable.
    auto package = winrt::Windows::ApplicationModel::Package::Current();
    (void)package;

    const auto context =
        winrt::Windows::Services::Store::StoreContext::GetDefault();
    const auto updates = context.GetAppAndOptionalStorePackageUpdatesAsync().get();

    payload[flutter::EncodableValue("isSupported")] =
        flutter::EncodableValue(true);
    payload[flutter::EncodableValue("isUpdateAvailable")] =
        flutter::EncodableValue(updates.Size() > 0);
    payload[flutter::EncodableValue("updateCount")] =
        flutter::EncodableValue(static_cast<int32_t>(updates.Size()));
  } catch (const winrt::hresult_error& error) {
    payload[flutter::EncodableValue("errorCode")] =
        flutter::EncodableValue(static_cast<int32_t>(error.code().value));
    payload[flutter::EncodableValue("message")] =
        flutter::EncodableValue(winrt::to_string(error.message()));
  } catch (const std::exception& error) {
    payload[flutter::EncodableValue("message")] =
        flutter::EncodableValue(std::string(error.what()));
  } catch (...) {
    payload[flutter::EncodableValue("message")] =
        flutter::EncodableValue("Unknown Windows Store update check failure.");
  }

  return payload;
}
