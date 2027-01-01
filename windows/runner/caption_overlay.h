#ifndef RUNNER_CAPTION_OVERLAY_H_
#define RUNNER_CAPTION_OVERLAY_H_

#include <windows.h>

#include <functional>
#include <string>
#include <vector>

// Always-on-top caption overlay and a clickable recording strip.
class CaptionOverlay {
 public:
  using Action = std::function<void(const std::string& action)>;

  CaptionOverlay();
  ~CaptionOverlay();

  void SetActionHandler(Action handler);
  bool Show();
  void Hide();
  void SetCaptions(const std::vector<std::wstring>& lines,
                   const std::vector<bool>& dimmed);
  void SetStatus(const std::wstring& status);
  void SetCaptionsVisible(bool visible);
  bool captions_visible() const { return captions_visible_; }
  HWND hwnd() const { return hwnd_; }

 private:
  static LRESULT CALLBACK WndProc(HWND hwnd, UINT message, WPARAM wparam,
                                  LPARAM lparam);
  void PaintStrip(HDC hdc);
  void PaintCaptions(HDC hdc);
  void Layout();
  bool HitStop(POINT pt) const;
  void Invalidate();

  HWND hwnd_ = nullptr;
  HWND strip_ = nullptr;
  Action action_;
  std::vector<std::wstring> lines_;
  std::vector<bool> dimmed_;
  std::wstring status_ = L"Recording";
  bool captions_visible_ = true;
  RECT stop_btn_{};
};

#endif
