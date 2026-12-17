#include "counter_window.h"

#include <windowsx.h>

#include <algorithm>
#include <cmath>
#include <sstream>
#include <utility>

namespace {
constexpr wchar_t kClass[] = L"QJ510KCounterWindow";
constexpr int kMinWidth = 470;
constexpr int kMinHeight = 92;
constexpr int kMinAlpha = 20;
constexpr UINT kPosition = SWP_NOZORDER | SWP_NOACTIVATE;

int Width(const RECT& r) { return r.right - r.left; }
int Height(const RECT& r) { return r.bottom - r.top; }
RECT Bounds(HWND hwnd) {
  RECT r{};
  GetWindowRect(hwnd, &r);
  return r;
}

RECT WorkArea(const RECT& rect) {
  MONITORINFO monitor{};
  monitor.cbSize = sizeof(monitor);
  GetMonitorInfoW(MonitorFromRect(&rect, MONITOR_DEFAULTTONEAREST), &monitor);
  return monitor.rcWork;
}

void Fill(HDC dc, RECT r, COLORREF color, int radius = 0) {
  SetDCBrushColor(dc, color);
  if (radius) {
    RoundRect(dc, r.left, r.top, r.right, r.bottom, radius, radius);
  } else {
    FillRect(dc, &r, static_cast<HBRUSH>(GetStockObject(DC_BRUSH)));
  }
}

void Text(HDC dc, RECT r, const std::wstring& s, COLORREF color,
          bool left = false) {
  SetTextColor(dc, color);
  DrawTextW(dc, s.c_str(), -1, &r,
            DT_SINGLELINE | DT_VCENTER | DT_NOPREFIX | DT_END_ELLIPSIS |
                (left ? DT_LEFT : DT_CENTER));
}

HFONT Font(int size, bool bold) {
  return CreateFontW(-size, 0, 0, 0, bold ? FW_BOLD : FW_NORMAL, FALSE, FALSE,
                     FALSE, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS,
                     CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY, DEFAULT_PITCH,
                     L"Microsoft YaHei UI");
}

// The first column is the row label. The last two contain totals.
RECT Column(int width, int columns, int i) {
  const int pad = 7, label = width / 10, total = width / 15;
  const int start = pad + label, end = width - pad - 2 * total;
  if (i == 0) return {pad, 0, start, 0};
  if (i >= columns - 2) {
    const int x = end + (i - columns + 2) * total;
    return {x, 0, x + total, 0};
  }
  return {start + (i - 1) * (end - start) / (columns - 3), 0,
          start + i * (end - start) / (columns - 3), 0};
}
}  // namespace

CounterWindow::~CounterWindow() {
  if (window_) DestroyWindow(window_);
}

bool CounterWindow::Initialize(HWND owner, std::wstring settings,
                               std::function<void()> close) {
  if (window_) return true;
  WNDCLASSW wc{};
  wc.hInstance = GetModuleHandleW(nullptr);
  wc.lpfnWndProc = Proc;
  wc.lpszClassName = kClass;
  wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
  if (!RegisterClassW(&wc) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) {
    return false;
  }
  settings_ = std::move(settings);
  close_ = std::move(close);
  int x = 0, y = 0, width = 740, height = 144;
  wchar_t buffer[256]{};
  GetPrivateProfileStringW(L"counter", L"layout", L"", buffer, 256,
                           settings_.c_str());
  std::wistringstream saved(buffer);
  int sx, sy, sw, sh, opacity, compact, expanded;
  if ((saved >> sx >> sy >> sw >> sh >> opacity >> compact >> expanded) &&
      sx >= -100000 && sx <= 100000 && sy >= -100000 && sy <= 100000 &&
      sw >= kMinWidth && sw <= 16384 && sh >= 70 && sh <= 16384) {
    x = sx;
    y = sy;
    width = sw;
    compact_ = compact != 0;
    height = std::max(compact_ ? 70 : kMinHeight, sh);
    full_height_ = std::clamp(expanded, kMinHeight, 16384);
    alpha_ = std::clamp(opacity, kMinAlpha, 100);
    placed_ = true;
  }
  // An owned popup can leave the game bounds without taking keyboard focus.
  HWND popup =
      CreateWindowExW(WS_EX_TOOLWINDOW | WS_EX_LAYERED | WS_EX_NOACTIVATE,
                      kClass, L"潜江 510K · 记牌器", WS_POPUP, x, y, width,
                      height, owner, nullptr, wc.hInstance, this);
  if (!popup) return false;
  AdjustAlpha(alpha_);
  return true;
}

void CounterWindow::Update(CounterGrid grid) {
  grid_ = std::move(grid);
  hover_ = -1;
  if (!IsWindowVisible(window_)) {
    if (!placed_) {
      const RECT owner = Bounds(GetWindow(window_, GW_OWNER));
      const int w = std::clamp(Width(owner) * 56 / 100, 560, 960);
      const int h = std::max(108, w / 6);
      SetWindowPos(window_, nullptr, owner.left + (Width(owner) - w) / 2,
                   owner.top + Height(owner) / 5, w, h, kPosition);
      placed_ = true;
    }
    Constrain();
    ShowWindow(window_, SW_SHOWNOACTIVATE);
  }
  InvalidateRect(window_, nullptr, FALSE);
  UpdateWindow(window_);
}

void CounterWindow::Hide() {
  if (!window_) return;
  EndDrag();
  ShowWindow(window_, SW_HIDE);
  grid_.clear();
}

void CounterWindow::Save() const {
  if (!placed_ || !window_) return;
  const RECT r = Bounds(window_);
  std::wostringstream data;
  data << r.left << L' ' << r.top << L' ' << Width(r) << L' ' << Height(r)
       << L' ' << alpha_ << L' ' << compact_ << L' ' << full_height_;
  WritePrivateProfileStringW(L"counter", L"layout", data.str().c_str(),
                             settings_.c_str());
}

void CounterWindow::Constrain() {
  const RECT r = Bounds(window_), work = WorkArea(r);
  if (Width(work) <= 0 || Height(work) <= 0) return;
  const int w = std::min(Width(r), Width(work)),
            h = std::min(Height(r), Height(work));
  SetWindowPos(window_, nullptr, std::clamp(r.left, work.left, work.right - w),
               std::clamp(r.top, work.top, work.bottom - h), w, h, kPosition);
}

CounterWindow::Layout CounterWindow::Metrics() const {
  const RECT r = Bounds(window_);
  const int w = Width(r), h = Height(r);
  const int bar = std::clamp(w / 21, 27, std::min(48, std::max(27, h / 3)));
  const int gap = std::clamp(w / 125, 5, 9);
  const int end = w - gap - bar * 2;
  return {w,
          h,
          bar,
          gap,
          {end - 5 * bar, 0, end - 2 * bar, bar},
          {end, gap, end + bar, bar},
          {end + bar, gap, w - gap, bar}};
}

int CounterWindow::Hit(POINT p) const {
  const auto m = Metrics();
  int edges = p.x < m.grip ? kLeft : p.x >= m.width - m.grip ? kRight : 0;
  edges |= p.y < m.grip ? kTop : p.y >= m.height - m.grip ? kBottom : 0;
  if (edges) return edges;
  if (PtInRect(&m.close, p)) return kClose;
  if (PtInRect(&m.toggle, p) && grid_.size() > 4) return kCompact;
  if (PtInRect(&m.slider, p)) return kSlider;
  return kMove;
}

void CounterWindow::AdjustAlpha(int value) {
  alpha_ = std::clamp(value, kMinAlpha, 100);
  SetLayeredWindowAttributes(
      window_, 0, static_cast<BYTE>((alpha_ * 255 + 50) / 100), LWA_ALPHA);
  InvalidateRect(window_, nullptr, FALSE);
}

void CounterWindow::Drag(POINT p) {
  if (action_ == kSlider) {
    const RECT track = Metrics().slider;
    AdjustAlpha(kMinAlpha +
                MulDiv(p.x - track.left, 100 - kMinAlpha, Width(track)));
    return;
  }
  ClientToScreen(window_, &p);
  const int dx = p.x - start_.x, dy = p.y - start_.y;
  RECT r = original_;
  if (action_ == kMove) {
    OffsetRect(&r, dx, dy);
  } else {
    const int min_h = compact_ ? 70 : kMinHeight;
    if (action_ & kLeft) r.left = std::min(r.left + dx, r.right - kMinWidth);
    if (action_ & kRight) r.right = std::max(r.right + dx, r.left + kMinWidth);
    if (action_ & kTop) r.top = std::min(r.top + dy, r.bottom - min_h);
    if (action_ & kBottom) r.bottom = std::max(r.bottom + dy, r.top + min_h);
  }
  SetWindowPos(window_, nullptr, r.left, r.top, Width(r), Height(r), kPosition);
}

void CounterWindow::EndDrag() {
  if (!action_) return;
  action_ = kIdle;
  if (GetCapture() == window_) ReleaseCapture();
  Constrain();
  Save();
}

void CounterWindow::ToggleCompact() {
  const RECT r = Bounds(window_);
  if (!compact_) full_height_ = Height(r);
  compact_ = !compact_;
  const int height = compact_
                         ? std::max(70, (full_height_ + Metrics().header) / 2)
                         : full_height_;
  SetWindowPos(window_, nullptr, 0, 0, Width(r), height,
               kPosition | SWP_NOMOVE);
  Constrain();
  Save();
}

void CounterWindow::Draw(HDC dc) const {
  const auto m = Metrics();
  const int w = m.width, h = m.height, bar = m.header;
  constexpr COLORREF mint = RGB(138, 235, 205), gold = RGB(255, 212, 138);
  constexpr COLORREF cream = RGB(255, 241, 207), muted = RGB(168, 196, 187);
  const int state = SaveDC(dc);
  SetBkMode(dc, TRANSPARENT);
  SelectObject(dc, GetStockObject(DC_BRUSH));
  SelectObject(dc, GetStockObject(NULL_PEN));
  Fill(dc, {0, 0, w, h}, RGB(101, 163, 151));
  Fill(dc, {1, 1, w - 1, h - 1}, RGB(4, 28, 32));
  Fill(dc, {1, 1, w - 1, bar}, RGB(14, 58, 57));
  const HFONT header = Font(bar * 46 / 100, true);
  SelectObject(dc, header);
  for (int y = bar / 2 - 4; y <= bar / 2 + 6; y += 5) {
    for (int x : {11, 16}) Fill(dc, {x, y, x + 3, y + 3}, muted, 3);
  }
  const int columns = grid_.empty() ? 0 : static_cast<int>(grid_[0].size()) - 1;
  const auto& track = m.slider;
  const int cy = bar / 2 + 1;
  const int knob =
      track.left + MulDiv(Width(track), alpha_ - kMinAlpha, 100 - kMinAlpha);
  const bool detail =
      hover_ > 0 && hover_ < columns && !grid_[1][hover_ + 1].empty();
  Text(dc, {27, 2, track.left - bar * 2, bar},
       detail ? grid_[1][hover_ + 1] : L"记牌器", detail ? mint : cream, true);
  Text(dc, {track.left - 2 * bar, 2, track.left - 3, bar}, L"不透明度", muted);
  Fill(dc, {track.left, cy - 2, track.right, cy + 2}, RGB(79, 112, 105), 4);
  Fill(dc, {track.left, cy - 2, knob, cy + 2}, mint, 4);
  Fill(dc, {knob - 5, cy - 5, knob + 6, cy + 6}, cream, 11);
  Text(dc, {track.right + 4, 2, m.toggle.left, bar},
       std::to_wstring(alpha_) + L"%", gold);
  if (grid_.size() > 4) {
    Text(dc, m.toggle, compact_ ? L"展开" : L"精简", mint);
  }
  const HPEN pen = CreatePen(PS_SOLID, 2, cream);
  SelectObject(dc, pen);
  const int cx = m.close.left + bar / 2;
  const int radius = bar / 7;
  for (int sign : {-1, 1}) {
    MoveToEx(dc, cx - radius, cy - sign * radius, nullptr);
    LineTo(dc, cx + radius, cy + sign * radius);
  }
  SelectObject(dc, GetStockObject(NULL_PEN));
  DeleteObject(pen);

  if (columns < 4) {
    Text(dc, {0, bar, w, h}, L"本局出牌记录不完整，暂时无法统计", gold);
  } else {
    const int lines = compact_ ? 2 : static_cast<int>(grid_.size()) - 2;
    const int cell = (h - bar - 6) / lines;
    const int normal = std::clamp(std::min(w / 44, cell * 4 / 5), 10, 42);
    const HFONT body = Font(normal, false);
    const HFONT emphasis = Font(std::min(normal + 2, cell), true);
    const HFONT small_font = Font(std::max(10, normal * 4 / 5), true);
    for (int i = 0; i < columns; ++i) {
      RECT r = Column(w, columns, i);
      const int col = i + 1;
      const bool point = grid_[2][col] == L"point";
      r.top = bar + 4;
      r.bottom = h - 4;
      if (i > 0 && i < columns - 2) {
        Fill(dc, {r.left + 1, r.top, r.right - 1, r.bottom},
             i == hover_ ? RGB(34, 81, 76)
             : point     ? RGB(54, 52, 35)
                         : RGB(16, 43, 46),
             8);
      }
      int line = 0;
      for (size_t j = 0; j < grid_.size(); ++j) {
        const auto& row = grid_[j];
        const bool outside = row[0] == L"outside";
        if (j == 1 || j == 2 || (compact_ && j != 0 && !outside)) continue;
        r.top = bar + 3 + (h - bar - 6) * line++ / lines;
        r.bottom = bar + 3 + (h - bar - 6) * line / lines;
        const bool short_label = i == 0 || (j == 0 && row[col].size() > 1);
        SelectObject(dc, short_label ? small_font : outside ? emphasis : body);
        const COLORREF color =
            j == 0             ? (grid_[2][col] == L"red" ? RGB(255, 146, 127)
                                  : point                 ? gold
                                                          : cream)
            : row[col] == L"0" ? RGB(105, 138, 134)
            : outside          ? mint
            : row[0] == L"played" ? muted
                                  : cream;
        Text(dc, r, row[col], color);
      }
    }
    SelectObject(dc, header);
    DeleteObject(body);
    DeleteObject(emphasis);
    DeleteObject(small_font);
  }
  for (int i : {5, 9, 13}) Fill(dc, {w - i, h - 5, w - i + 2, h - 3}, muted);
  RestoreDC(dc, state);
  DeleteObject(header);
}

void CounterWindow::Repaint(HDC dc) const {
  const auto m = Metrics();
  HDC buffer = CreateCompatibleDC(dc);
  HBITMAP bitmap = CreateCompatibleBitmap(dc, m.width, m.height);
  const auto old = SelectObject(buffer, bitmap);
  Draw(buffer);
  BitBlt(dc, 0, 0, m.width, m.height, buffer, 0, 0, SRCCOPY);
  SelectObject(buffer, old);
  DeleteObject(bitmap);
  DeleteDC(buffer);
}

LRESULT CALLBACK CounterWindow::Proc(HWND hwnd, UINT msg, WPARAM wp,
                                     LPARAM lp) {
  if (msg == WM_NCCREATE) {
    auto self = static_cast<CounterWindow*>(
        reinterpret_cast<CREATESTRUCTW*>(lp)->lpCreateParams);
    self->window_ = hwnd;
    SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(self));
  }
  auto self =
      reinterpret_cast<CounterWindow*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  if (!self) return DefWindowProcW(hwnd, msg, wp, lp);
  const auto result = self->Handle(msg, wp, lp);
  if (msg == WM_NCDESTROY) self->window_ = nullptr;
  return result;
}

LRESULT CounterWindow::Handle(UINT msg, WPARAM wp, LPARAM lp) {
  POINT p{GET_X_LPARAM(lp), GET_Y_LPARAM(lp)};
  switch (msg) {
    case WM_MOUSEACTIVATE:
      return MA_NOACTIVATE;
    case WM_ERASEBKGND:
      return 1;
    case WM_PRINTCLIENT:
      Draw(reinterpret_cast<HDC>(wp));
      return 0;
    case WM_PAINT: {
      PAINTSTRUCT ps{};
      HDC dc = BeginPaint(window_, &ps);
      Repaint(dc);
      EndPaint(window_, &ps);
      return 0;
    }
    case WM_SIZE: {
      HRGN mask =
          CreateRoundRectRgn(0, 0, LOWORD(lp) + 1, HIWORD(lp) + 1, 16, 16);
      if (!SetWindowRgn(window_, mask, FALSE)) DeleteObject(mask);
      InvalidateRect(window_, nullptr, FALSE);
      return 0;
    }
    case WM_DISPLAYCHANGE:
    case WM_SETTINGCHANGE:
      if (placed_ && !action_) Constrain();
      return 0;
    case WM_SETCURSOR: {
      GetCursorPos(&p);
      ScreenToClient(window_, &p);
      const int hit = action_ ? action_ : Hit(p);
      LPCWSTR cursor = IDC_HAND;
      if (hit == kMove)
        cursor = IDC_SIZEALL;
      else if (hit == kLeft || hit == kRight)
        cursor = IDC_SIZEWE;
      else if (hit == kTop || hit == kBottom)
        cursor = IDC_SIZENS;
      else if (hit < kMove)
        cursor = hit == (kTop | kLeft) || hit == (kBottom | kRight)
                     ? IDC_SIZENWSE
                     : IDC_SIZENESW;
      SetCursor(LoadCursorW(nullptr, cursor));
      return TRUE;
    }
    case WM_LBUTTONDOWN: {
      const int hit = Hit(p);
      if (hit == kClose) return Handle(WM_CLOSE, 0, 0);
      if (hit == kCompact) {
        ToggleCompact();
        return 0;
      }
      original_ = Bounds(window_);
      start_ = p;
      ClientToScreen(window_, &start_);
      action_ = hit;
      SetCapture(window_);
      if (hit == kSlider) Drag(p);
      return 0;
    }
    case WM_MOUSEMOVE: {
      if (action_) {
        Drag(p);
        return 0;
      }
      const auto m = Metrics();
      int column = -1;
      if (p.y > m.header && !grid_.empty()) {
        const int count = static_cast<int>(grid_[0].size()) - 1;
        for (int i = 1; i < count; ++i) {
          const RECT c = Column(m.width, count, i);
          if (p.x >= c.left && p.x < c.right) column = i;
        }
      }
      if (column != hover_) {
        hover_ = column;
        TRACKMOUSEEVENT track{sizeof(TRACKMOUSEEVENT), TME_LEAVE, window_, 0};
        TrackMouseEvent(&track);
        InvalidateRect(window_, nullptr, FALSE);
      }
      return 0;
    }
    case WM_MOUSELEAVE:
      hover_ = -1;
      InvalidateRect(window_, nullptr, FALSE);
      return 0;
    case WM_LBUTTONUP:
    case WM_CAPTURECHANGED:
    case WM_CANCELMODE:
      EndDrag();
      return 0;
    case WM_CLOSE:
      Hide();
      close_();
      return 0;
  }
  return DefWindowProcW(window_, msg, wp, lp);
}
