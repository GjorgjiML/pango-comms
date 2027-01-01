#include "caption_overlay.h"

#include <windowsx.h>

namespace {
constexpr wchar_t kClassName[] = L"PANGO_CAPTION_OVERLAY";
constexpr int kWidth = 720;
constexpr int kCaptionH = 176;
constexpr int kStrip = 44;

CaptionOverlay* g_overlay = nullptr;
}

CaptionOverlay::CaptionOverlay() { g_overlay = this; }

CaptionOverlay::~CaptionOverlay() {
  Hide();
  if (g_overlay == this) {
    g_overlay = nullptr;
  }
}

void CaptionOverlay::SetActionHandler(Action handler) { action_ = std::move(handler); }

bool CaptionOverlay::Show() {
  if (strip_ && hwnd_) {
    ShowWindow(strip_, SW_SHOWNOACTIVATE);
    ShowWindow(hwnd_, captions_visible_ ? SW_SHOWNOACTIVATE : SW_HIDE);
    return true;
  }
  WNDCLASSW wc{};
  wc.lpfnWndProc = CaptionOverlay::WndProc;
  wc.hInstance = GetModuleHandle(nullptr);
  wc.lpszClassName = kClassName;
  wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
  RegisterClassW(&wc);

  const int screen_w = GetSystemMetrics(SM_CXSCREEN);
  const int x = (screen_w - kWidth) / 2;
  strip_ = CreateWindowExW(
      WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_LAYERED,
      kClassName, L"Pango recording", WS_POPUP, x, 24, kWidth, kStrip, nullptr,
      nullptr, wc.hInstance, nullptr);
  hwnd_ = CreateWindowExW(
      WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_LAYERED |
          WS_EX_TRANSPARENT,
      kClassName, L"Pango captions", WS_POPUP, x, 24 + kStrip, kWidth, kCaptionH,
      nullptr, nullptr, wc.hInstance, nullptr);
  if (!strip_ || !hwnd_) {
    Hide();
    return false;
  }
  SetLayeredWindowAttributes(strip_, 0, 230, LWA_ALPHA);
  SetLayeredWindowAttributes(hwnd_, 0, 230, LWA_ALPHA);
  Layout();
  ShowWindow(strip_, SW_SHOWNOACTIVATE);
  ShowWindow(hwnd_, captions_visible_ ? SW_SHOWNOACTIVATE : SW_HIDE);
  return true;
}

void CaptionOverlay::Hide() {
  if (hwnd_) {
    DestroyWindow(hwnd_);
    hwnd_ = nullptr;
  }
  if (strip_) {
    DestroyWindow(strip_);
    strip_ = nullptr;
  }
}

void CaptionOverlay::SetCaptions(const std::vector<std::wstring>& lines,
                                 const std::vector<bool>& dimmed) {
  lines_ = lines;
  dimmed_ = dimmed;
  Invalidate();
}

void CaptionOverlay::SetStatus(const std::wstring& status) {
  status_ = status;
  Invalidate();
}

void CaptionOverlay::SetCaptionsVisible(bool visible) {
  captions_visible_ = visible;
  if (hwnd_) {
    ShowWindow(hwnd_, visible ? SW_SHOWNOACTIVATE : SW_HIDE);
  }
  Invalidate();
}

void CaptionOverlay::Layout() {
  stop_btn_.left = kWidth - 96;
  stop_btn_.top = 8;
  stop_btn_.right = kWidth - 12;
  stop_btn_.bottom = 36;
}

bool CaptionOverlay::HitStop(POINT pt) const {
  return PtInRect(&stop_btn_, pt);
}

void CaptionOverlay::Invalidate() {
  if (strip_) {
    InvalidateRect(strip_, nullptr, TRUE);
  }
  if (hwnd_) {
    InvalidateRect(hwnd_, nullptr, TRUE);
  }
}

void CaptionOverlay::PaintStrip(HDC hdc) {
  RECT client{};
  GetClientRect(strip_, &client);
  HBRUSH bg = CreateSolidBrush(RGB(24, 24, 27));
  FillRect(hdc, &client, bg);
  DeleteObject(bg);

  SetBkMode(hdc, TRANSPARENT);
  SetTextColor(hdc, RGB(250, 250, 250));
  RECT status_rc{12, 10, kWidth - 110, 36};
  DrawTextW(hdc, status_.c_str(), -1, &status_rc,
            DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);

  HBRUSH stop_bg = CreateSolidBrush(RGB(239, 68, 68));
  FillRect(hdc, &stop_btn_, stop_bg);
  DeleteObject(stop_bg);
  SetTextColor(hdc, RGB(250, 250, 250));
  DrawTextW(hdc, L"Stop", -1, &stop_btn_, DT_CENTER | DT_VCENTER | DT_SINGLELINE);
}

void CaptionOverlay::PaintCaptions(HDC hdc) {
  RECT client{};
  GetClientRect(hwnd_, &client);
  HBRUSH bg = CreateSolidBrush(RGB(9, 9, 11));
  FillRect(hdc, &client, bg);
  DeleteObject(bg);

  if (!captions_visible_) {
    return;
  }
  SetBkMode(hdc, TRANSPARENT);
  int y = 10;
  for (size_t i = 0; i < lines_.size(); ++i) {
    const bool dim = i < dimmed_.size() && dimmed_[i];
    SetTextColor(hdc, dim ? RGB(161, 161, 170) : RGB(250, 250, 250));
    RECT line_rc{16, y, client.right - 16, y + 28};
    DrawTextW(hdc, lines_[i].c_str(), -1, &line_rc,
              DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);
    y += 30;
  }
}

LRESULT CALLBACK CaptionOverlay::WndProc(HWND hwnd, UINT message, WPARAM wparam,
                                         LPARAM lparam) {
  CaptionOverlay* self = g_overlay;
  switch (message) {
    case WM_NCHITTEST: {
      if (self && hwnd == self->hwnd_) {
        return HTTRANSPARENT;
      }
      break;
    }
    case WM_LBUTTONUP: {
      if (!self || hwnd != self->strip_) {
        break;
      }
      POINT pt{GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      if (self->HitStop(pt) && self->action_) {
        self->action_("stop");
      }
      return 0;
    }
    case WM_PAINT: {
      PAINTSTRUCT ps;
      HDC hdc = BeginPaint(hwnd, &ps);
      if (self && hwnd == self->strip_) {
        self->PaintStrip(hdc);
      } else if (self && hwnd == self->hwnd_) {
        self->PaintCaptions(hdc);
      }
      EndPaint(hwnd, &ps);
      return 0;
    }
    case WM_DESTROY:
      if (self && self->hwnd_ == hwnd) {
        self->hwnd_ = nullptr;
      }
      if (self && self->strip_ == hwnd) {
        self->strip_ = nullptr;
      }
      return 0;
  }
  return DefWindowProc(hwnd, message, wparam, lparam);
}
