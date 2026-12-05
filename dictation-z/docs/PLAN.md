# Dictation-Z — plan chốt

Dictation tiếng Việt cho macOS, chấp nhận câu trộn Việt–Anh (90/10), thay dictation mặc định.

## Quyết định

| Hạng | Engine | Vai trò |
|---|---|---|
| 1 | Gemini 3.5 Transcribe Live (free tier) | mặc định: partial khi đang nói, code-switch, Smart Dictation |
| 2 | Groq `whisper-large-v3` (free tier) | dự phòng khi Gemini 429 / mất mạng |
| 3 | Apple Speech `vi_VN` (on-device) | offline, không cần key, không trộn tiếng Anh |

Thứ tự đổi được trong Settings, tự tụt hạng khi lỗi. Không có engine nào cần trả tiền:
Gemini free 100% (đổi lại: Google được dùng dữ liệu), Groq free 8 giờ audio/ngày.

## Luồng

```
giữ Fn ──► AudioRecorder (16 kHz mono) ──► EngineRouter
                                             ├─ Gemini Live: partial → overlay
                                             ├─ Groq: batch sau khi thả
                                             └─ Apple: on-device
thả Fn ──► polish (filler, từ điển, dấu câu) ──► clipboard + ⌘V ──► khôi phục clipboard
Esc    ──► huỷ, không chèn
```

- Chặn ô secure input (`IsSecureEventInputEnabled`) và field mật khẩu.
- Snapshot clipboard **trước** khi thả, chờ modifier nhả hết rồi mới ⌘V, khôi phục sau 600 ms
  nếu clipboard chưa bị user đổi.
- Mọi lỗi polish → chèn bản gốc. Không bao giờ nuốt transcript.

## Phạm vi

P0 (đang làm): menu bar app, Fn push-to-talk, 3 engine, overlay, Settings (thứ tự engine,
API key trong Keychain, thuật ngữ), clipboard insert, unit test phần thuần logic.

P1: silence gate theo frame 30 ms (kiểu Haynoi), correction memory (học từ lần sửa,
chỉ gợi ý, user xác nhận), chọn micro, thống kê độ trễ.

P2: zipformer + moonshine thay Apple Speech nếu đo thấy tốt hơn; hands-free double-tap;
từ điển phiên âm (`côm mít` → `commit`).

## Gate

`make check` trong `dictation-z/`: format, lint, unit test, build Release không ký.
Benchmark thật: 40 câu `vi-en-40.txt` (vflow, Apache-2.0), đo WER nhóm C + số từ Anh đúng.
