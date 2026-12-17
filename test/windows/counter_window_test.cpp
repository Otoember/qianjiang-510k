// Standalone Win32 regression test. Build with counter_window.cpp, user32 and
// gdi32.
#include "../../windows/runner/counter_window.h"

#include <cassert>
#include <iostream>

namespace {
RECT Bounds(HWND hwnd) {
  RECT r{};
  assert(GetWindowRect(hwnd, &r));
  return r;
}
void Drag(HWND hwnd, int x, int y, int dx, int dy) {
  SendMessage(hwnd, WM_LBUTTONDOWN, MK_LBUTTON, MAKELPARAM(x, y));
  SendMessage(hwnd, WM_MOUSEMOVE, MK_LBUTTON, MAKELPARAM(x + dx, y + dy));
  SendMessage(hwnd, WM_LBUTTONUP, 0, MAKELPARAM(x, y));
}
HWND Find(HWND owner) {
  HWND w = nullptr;
  while ((w = FindWindowEx(nullptr, w, L"QJ510KCounterWindow", nullptr))) {
    if (GetWindow(w, GW_OWNER) == owner) return w;
  }
  return nullptr;
}
BYTE Alpha(HWND hwnd) {
  BYTE alpha = 0;
  assert(GetLayeredWindowAttributes(hwnd, nullptr, &alpha, nullptr));
  return alpha;
}
}  // namespace

int main() {
  SetProcessDPIAware();
  wchar_t dir[MAX_PATH]{}, ini[MAX_PATH]{};
  assert(GetTempPathW(MAX_PATH, dir));
  assert(GetTempFileNameW(dir, L"qjc", 0, ini));
  const HWND owner =
      CreateWindowW(L"STATIC", L"Test", WS_POPUP, 20, 20, 380, 160, nullptr,
                    nullptr, GetModuleHandle(nullptr), nullptr);
  assert(owner);
  CounterGrid data = {
      {L"heading", L"点数", L"大王", L"小王", L"2", L"A", L"K", L"Q", L"J",
       L"10", L"9", L"8", L"7", L"6", L"5", L"4", L"3", L"张数", L"牌分"},
      {L"tips", L"", L"其余三家 · 大王 共 2 张", L"", L"", L"", L"", L"", L"",
       L"", L"", L"", L"", L"", L"", L"", L"", L"", L""},
      {L"style", L"", L"red", L"", L"", L"", L"point", L"", L"", L"point", L"",
       L"", L"", L"", L"point", L"", L"", L"", L""},
      {L"outside", L"其余三家", L"2", L"1", L"5", L"7", L"6", L"7", L"5", L"6",
       L"6", L"4", L"5", L"7", L"7", L"6", L"7", L"81", L"155"},
      {L"hand", L"手中", L"0", L"1", L"3", L"1", L"2", L"1", L"3", L"2", L"2",
       L"4", L"3", L"1", L"1", L"2", L"1", L"27", L"45"},
      {L"played", L"已出", L"0", L"0", L"0", L"0", L"0", L"0", L"0", L"0", L"0",
       L"0", L"0", L"0", L"0", L"0", L"0", L"0", L"0"},
  };
  bool closed = false;
  RECT saved{};
  BYTE alpha = 0;
  {
    CounterWindow window;
    assert(window.Initialize(owner, ini, [&]() { closed = true; }));
    window.Update(data);
    HWND w = Find(owner);
    assert(w && IsWindowVisible(w));
    assert(SendMessage(w, WM_MOUSEACTIVATE, 0, 0) == MA_NOACTIVATE);
    RECT start = Bounds(w);
    Drag(w, 36, 19, 50, 180);
    RECT moved = Bounds(w);
    assert(moved.top > Bounds(owner).bottom && moved.left != start.left);
    const int width = moved.right - moved.left;
    const int height = moved.bottom - moved.top;
    Drag(w, width - 2, height - 2, 108, 36);
    saved = Bounds(w);
    assert(saved.right - saved.left == width + 108);
    assert(saved.bottom - saved.top == height + 36);
    const int size = saved.right - saved.left;
    const int bar = size / 21;
    const int right = size - 5 - 2 * bar;
    Drag(w, right - 5 * bar + 3, 16, 42, 0);
    alpha = Alpha(w);
    assert(alpha >= 51 && alpha < 240);
    SendMessage(w, WM_LBUTTONDOWN, 0, MAKELPARAM(right + 10, 15));
    assert(Bounds(w).bottom < saved.bottom);
    SendMessage(w, WM_LBUTTONDOWN, 0, MAKELPARAM(right + 10, 15));
    auto expanded = Bounds(w);
    assert(EqualRect(&saved, &expanded));
    window.Hide();
    assert(!IsWindowVisible(w));
    window.Update(data);
    assert(IsWindowVisible(w));
    SendMessage(w, WM_CLOSE, 0, 0);
    assert(closed && !IsWindowVisible(w));
  }
  assert(!Find(owner));
  {
    CounterWindow restored;
    assert(restored.Initialize(owner, ini, []() {}));
    restored.Update(data);
    HWND w = Find(owner);
    auto after = Bounds(w);
    assert(EqualRect(&saved, &after) && Alpha(w) == alpha);
    restored.Update({});
    restored.Hide();
  }
  WritePrivateProfileStringW(L"counter", L"layout",
                             L"-99999 -99999 740 144 65 0 144", ini);
  {
    CounterWindow recovered;
    assert(recovered.Initialize(owner, ini, []() {}));
    recovered.Update(data);
    assert(MonitorFromWindow(Find(owner), MONITOR_DEFAULTTONULL));
  }
  DestroyWindow(owner);
  DeleteFileW(ini);
  std::cout << "PASS: outside, resize, opacity, compact, close, restore, "
               "monitor recovery\n";
}
