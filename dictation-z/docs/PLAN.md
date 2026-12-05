# Dictation-Z — plan chốt

Dictation tiếng Việt cho macOS, chấp nhận câu trộn Việt–Anh (90/10), thay dictation mặc định.
Menu bar app (`LSUIElement`), bundle `com.best.dictationz`.

## Engine

| Hạng | Engine | Vai trò |
|---|---|---|
| 1 | Gemini 3.5 Transcribe Live (free tier) | mặc định: partial khi đang nói, code-switch, Smart Dictation |
| 2 | Groq `whisper-large-v3` (free tier) | dự phòng khi Gemini 429 / mất mạng |
| 3 | Apple Speech `vi_VN` (on-device) | offline, không cần key, không trộn tiếng Anh |

Thứ tự đổi được trong Settings (mũi lên/xuống), tự tụt hạng khi lỗi nếu bật auto-fallback.
Không engine nào cần trả tiền: Gemini free 100% (đổi lại: Google được dùng dữ liệu),
Groq free 8 giờ audio/ngày. API key lưu trong Keychain (`api-key-gemini`, `api-key-groq`).

## Luồng

```
phím tắt combo ──► AudioRecorder (16 kHz mono Float32) ──► DictationSession
                                                              ├─ Gemini Live: partial → overlay
                                                              ├─ Groq: batch sau khi thả
                                                              └─ Apple: on-device
thả phím ──► polish (filler, từ điển, thay thế, dấu câu) ──► clipboard + ⌘V ──► khôi phục clipboard
Esc      ──► huỷ, không chèn
```

- Phím tắt: ghi tổ hợp tự do (`AppzShortcutRecorderField`), chế độ nhấn-thả (toggle) hoặc giữ
  (hold). Mặc định `⌃⌥Z` (không dùng `⌃Space` vì trùng đổi input source của macOS). Phím không có
  modifier bị từ chối.
- Chặn ô secure input (`IsSecureEventInputEnabled`) và field mật khẩu.
- Snapshot clipboard **trước** khi dán (deep-copy, từ chối promised/lazy item), ghi marker +
  `changeCount`, chờ modifier nhả (nếu kẹt thì xoá cờ), ⌘V, khôi phục sau 600 ms nếu clipboard
  chưa bị user đổi; dọn transcript còn sót sau 60 s.
- Mọi lỗi polish → chèn bản gốc. Không bao giờ nuốt transcript.
- Im lặng / quá ngắn → báo "Không nghe thấy giọng nói", không chèn rỗng.
- Giới hạn 5 phút mỗi bản ghi; cờ `isTruncated` khi bị cắt.
- Overlay nổi đáy màn hình của cửa sổ chính: nghe / xử lý / kết quả (kèm latency) / lỗi.

## Đã làm

- Menu bar: icon đổi theo trạng thái (mic đỏ khi thu, hourglass khi xử lý), menu Bắt đầu/Dừng,
  cảnh báo khi thiếu Accessibility.
- Settings: thứ tự engine, API key (Keychain), thuật ngữ, phím tắt + chế độ, tự khởi động khi
  đăng nhập, trạng thái quyền Accessibility / Microphone / Speech.
- App icon (asset catalog), ký Apple Development, cài `/Applications/DictationZ.app`.
- 21 unit test (polish, session fallback, Gemini frame parsing, WAV header, preferences,
  clipboard snapshot); `make check` = format + lint + test + build Release không ký.

## Sau này

- Silence gate theo frame 30 ms (kiểu Haynoi), correction memory (học từ lần sửa, chỉ gợi ý,
  user xác nhận), chọn micro, từ điển phiên âm (`côm mít` → `commit`).
- Benchmark thật 40 câu `vi-en-40.txt` (vflow, Apache-2.0), đo WER nhóm C + số từ Anh đúng.
