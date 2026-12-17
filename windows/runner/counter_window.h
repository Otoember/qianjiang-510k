#pragma once

#include <windows.h>

#include <functional>
#include <string>
#include <vector>

// Display-only snapshot. No game objects, identities or card IDs cross the
// bridge.
using CounterGrid = std::vector<std::vector<std::wstring>>;

class CounterWindow {
 public:
  ~CounterWindow();
  bool Initialize(HWND owner, std::wstring settings,
                  std::function<void()> close);
  void Update(CounterGrid grid);
  void Hide();

 private:
  enum Action {
    kIdle = 0,
    kLeft = 1,
    kRight = 2,
    kTop = 4,
    kBottom = 8,
    kMove = 16,
    kSlider,
    kCompact,
    kClose
  };
  struct Layout {
    int width, height, header, grip;
    RECT slider, toggle, close;
  };

  static LRESULT CALLBACK Proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp);
  LRESULT Handle(UINT msg, WPARAM wp, LPARAM lp);
  Layout Metrics() const;
  int Hit(POINT point) const;
  void AdjustAlpha(int value);
  void Drag(POINT point);
  void EndDrag();
  void Constrain();
  void Save() const;
  void Draw(HDC dc) const;
  void Repaint(HDC dc) const;
  void ToggleCompact();

  HWND window_ = nullptr;
  std::wstring settings_;
  std::function<void()> close_;
  CounterGrid grid_;
  int alpha_ = 96;
  int action_ = kIdle;
  int hover_ = -1;
  int full_height_ = 144;
  bool compact_ = false;
  bool placed_ = false;
  POINT start_{};
  RECT original_{};
};
