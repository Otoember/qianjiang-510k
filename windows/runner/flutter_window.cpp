#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"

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
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  RegisterCounter();

  flutter_controller_->engine()->SetNextFrameCallback([&]() { this->Show(); });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

namespace {
std::wstring ToWide(const std::string& text) {
  const int size =
      MultiByteToWideChar(CP_UTF8, 0, text.c_str(), -1, nullptr, 0);
  if (!size) return {};
  std::wstring result(size, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, text.c_str(), -1, result.data(), size);
  result.pop_back();
  return result;
}

bool DecodeGrid(const flutter::EncodableValue* value, CounterGrid& grid) {
  const auto* rows = std::get_if<flutter::EncodableList>(value);
  if (!rows) return false;
  if (rows->empty()) return true;  // A missing public trick.
  if (rows->size() < 4 || rows->size() > 6) return false;
  for (const auto& entry : *rows) {
    const auto* cells = std::get_if<flutter::EncodableList>(&entry);
    if (!cells || cells->size() < 5 || cells->size() > 64 ||
        (!grid.empty() && cells->size() != grid.front().size()))
      return false;
    auto& row = grid.emplace_back();
    for (const auto& cell : *cells) {
      const auto* str = std::get_if<std::string>(&cell);
      if (!str) return false;
      row.push_back(ToWide(*str));
    }
  }
  return true;
}
}  // namespace

void FlutterWindow::RegisterCounter() {
  counter_channel_ = std::make_unique<flutter::MethodChannel<>>(
      flutter_controller_->engine()->messenger(), "qianjiang/card-counter",
      &flutter::StandardMethodCodec::GetInstance());
  counter_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    const auto& name = call.method_name();
    if (name == "prepare") {
      wchar_t base[MAX_PATH]{};
      const DWORD length =
          GetEnvironmentVariableW(L"LOCALAPPDATA", base, MAX_PATH);
      if (!counter_) counter_ = std::make_unique<CounterWindow>();
      const bool ready =
          length && length < MAX_PATH &&
          counter_->Initialize(
              GetHandle(),
              std::wstring(base) + L"\\Qianjiang510K\\mods\\counter-window.ini",
              [this]() { counter_channel_->InvokeMethod("closed", nullptr); });
      result->Success(flutter::EncodableValue(ready));
    } else if (counter_ && name == "show") {
      CounterGrid grid;
      if (!DecodeGrid(call.arguments(), grid)) {
        result->Error("invalid", "Invalid counter grid");
        return;
      }
      counter_->Update(std::move(grid));
      result->Success();
    } else if (counter_ && name == "hide") {
      counter_->Hide();
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
}

void FlutterWindow::OnDestroy() {
  if (counter_channel_) counter_channel_->SetMethodCallHandler(nullptr);
  counter_.reset();
  counter_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
