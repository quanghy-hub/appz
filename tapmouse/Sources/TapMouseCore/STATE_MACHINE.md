# Mouse Button State Machine Specification

> ⚠️ **Đây là hợp đồng hành vi của FSM.** Trước khi sửa `EventTapController` /
> `ButtonClickActionRecognizer` / `TapMouseConstants`, đọc mục **Invariants** ở cuối file.
> Sửa code liên quan FSM **bắt buộc** kèm sửa tài liệu + test trong cùng commit
> (`StateMachineInvariantsTests` khóa các hằng số).

Sơ đồ trạng thái chuẩn cho nút chuột (Hold / Combo / Click / Double Click):

```text
IDLE
  |
  | B1 DOWN
  v
PENDING (Bắt đầu quan sát cử chỉ, hẹn giờ t1)
  |
  +----------------------+----------------------+----------------------+
  |                      |                      |
  | B1 UP < t1           | B2 DOWN < t1         | t = t1
  |                      |                      |
  v                      v                      v
SHORT CLICK             COMBO               HOLD CHECK
  |                  (Chạy combo)               |
  | Double ON?                         +--------+--------+
  |                                    |                 |
  | YES                                | HOLD (Đang đè)  | NO HOLD (Đã nhả)
  v                                    v                 v
CLICK_PENDING                         HOLD          WAIT_COMBO
  |                                                       |
  +-------------------+                                   +----------+
  |                   |                                   |          |
  | B1 DOWN < t2      | t2 expires                       | B2 DOWN  | B1 UP
  v                   v                                   v          v
SECOND_CLICK         SINGLE                             COMBO      CANCEL (Replay click gốc)
  |               (Click đơn)
  | B1 UP
  v
DOUBLE
(Double click)
```

## Giải thích các biến và trạng thái:
- **t1 (`tapActionDelayMS`)**: Thời gian phân biệt giữa Click nhanh (Short Click) và Giữ chuột (Hold/Combo).
- **t2 (`doubleClickWindowMS`)**: Cửa sổ thời gian tối đa để nhận cú click thứ hai tạo thành Double Click.
- **Long Hold (`longHoldDelayMS`)**: Nếu bật trigger Long Hold, hết thời gian này mà vẫn còn đè B1 → chạy Long Hold action và chuyển vào HOLD (B1 UP sau đó sẽ không kích hoạt Single/Double).
- **Double ON**: Trigger Double được bật (kể cả khi chưa gán action) → SHORT CLICK luôn vào CLICK_PENDING chờ t2; nếu 2 click mà không có action Double → fallback về SINGLE.
- **Chống nhiễu (bounce)**: DOWN đến trong khoảng `minimumDoubleClickIntervalMS` sau UP cuối ở cùng vị trí (≤4px) → bỏ qua cả DOWN lẫn UP tương ứng (0 = tắt filter). **Chỉ áp dụng cho nút TapMouse đang quản lý** (có active session hoặc có mapping trong `buttonClickRecognizer`). Nút không được quản lý (vd. left click không có mapping) phải pass-through hoàn toàn — nếu ghi `lastPrimaryUp` cho chúng rồi user kéo-thả-click lại < 80ms thì DOWN kế bị suppress, UP bị nuốt → NSDraggingSession không nhận mouseUp → drag dính (I11).
- **B1 UP trong HOLD mà Long Hold chưa chạy** → coi như một click bình thường (single/native), không mất click khi giữ hơi lâu; Long Hold đã chạy rồi thì close, không replay.
- **Replay native click**: post DOWN ngay nhưng UP hoãn `nativeClickUpSplitDelay` (40ms). KHÔNG post down+up atomic cùng một batch: AppKit xử lý cả hai trong cùng run-loop pass → NSMenu tracking thoát ngay khi vừa mở → menu "zombie" không đóng được (bị stuck qua hàng chục click).
- **Tách bạch combo/menu**: drag chỉ công nhận khi di chuyển ≥ `dragActivationDistance` (10pt) — rung tay khi giữ B1 bị nuốt, không post native down nên menu không mở nhầm. Vượt ngưỡng → post native down (app/menu giữ nút) và **hủy replay/single của cú đó**. **Nguyên tắc một cú = một kết quả**: drag → menu, B2 → combo, Long Hold → longHold; khi một trong ba đã chiếm cú bấm thì hai cơ chế còn lại bị chặn — toàn bộ điều kiện nằm trong `PressGestureExclusion.blocks` (Core, có truth-table test).
- **Drift px trong cú click (bug "trùng lặp 2 trigger" — đã fix)**: con trỏ dịch vài px ngay lúc bấm không được tạo 2 kết quả. Phân loại bằng ngưỡng 10pt: dưới ngưỡng = nuốt rồi resolve đúng 1 lần; vượt = drag → menu native, không replay. Kèm bounce filter chặn nhiễu contact lặp tại chỗ (≤ `maximumBounceDistance` 4pt, trong `minimumDoubleClickInterval`).
- **B1**: Nút chính (ví dụ Chuột Phải / Button 3 / Button 4).
- **B2**: Nút phụ (Bấm nút khác hoặc cuộn chuột trong khi đang đè B1).

## Invariants (quy tắc bất biến — không được phá)

Mỗi dòng = một quy tắc. "Khóa bằng" = thứ sẽ fail/cảnh báo nếu agent sau vô tình phá.

| # | Quy tắc | Nơi thực thi | Khóa bằng |
|---|---------|--------------|-----------|
| I1 | **Một cú = một kết quả**: khi cú bấm đã bị chiếm bởi drag (native down posted), combo (`consumedByCombo`) hoặc Long Hold (`longHoldFired`) → 2 cơ chế còn lại phải bị chặn. Nút phụ đã bị combo chiếm DOWN (`isConsumedSecondary`) → dragged của nó cũng bị nuốt: DOWN+UP bị nuốt mà dragged lọt xuống app sẽ thành drag mồ côi không bao giờ nhả (chỉ Esc hủy) | `TapMouseCore/PressGestureExclusion.blocks` + guard `isConsumedSecondary` ở nhánh dragged trong `EventTapController.handle` (gọi từ `EventTapController`: nhánh dragged, `processDecision`, `handleLongHoldFired`) | `PressGestureExclusionTests` (truth table 3 incoming × 8 tổ hợp claim) + `MappingEngineTests.testConsumedSecondaryFlagTracksComboLifecycle` + log contract: chặn phải có `combo suppressed…` / `longHold suppressed…` / `combo consumed … swallowed` |
| I2 | **Replay = down ngay, UP hoãn 40ms**; không bao giờ post down+up atomic cùng batch | `postNativeClickTransaction` | `StateMachineInvariantsTests.testNativeClickUpSplitDelayNeverAtomic` |
| I3 | **Drag chỉ công nhận khi di chuyển ≥ 10pt**; dưới ngưỡng bị nuốt, không post native down | nhánh `rightMouseDragged`-type trong `EventTapController.handle` | `StateMachineInvariantsTests.testDragActivationDistanceThreshold` |
| I4 | **Double ON chưa gán action → fallback SINGLE**; bounce filter `0` = tắt, `5ms` hợp lệ | `ButtonClickActionRecognizer` | `ButtonActionSettingsTests` |
| I5 | **Long Hold đã chạy** → B1 UP close, không replay single/double; **chưa chạy** → B1 UP trong HOLD tính click bình thường (không mất click) | `TapMouseCore/PressGestureExclusion.resolutionAfterHoldUp` (gọi từ `handleSessionButtonUp` case `.hold`) | `PressGestureExclusionTests.testHoldUpResolution` |
| I6 | **Sau khi native down posted → event đi native**, không nuốt nữa (app/menu giữ nút, cuộn phải chạy native được) | guard `dragForwarded` | scenario test qua CGEvent (`fsmtest` scripts) + log `drag native down posted` |
| I7 | **Drift px trong cú click → chỉ 1 trigger** (bug "trùng lặp 2 trigger do diễy px" — đã fix): trỏ dịch vài px lúc bấm không được nhân đôi kết quả. Dưới `dragActivationDistance` (10pt) → nuốt, click resolve đúng 1 lần (replay/action); ≥ 10pt → drag, native down mở menu và **hủy replay/single** (`didDrag` → không resolve nữa). Không bao giờ menu + replay cùng một cú | nhánh dragged (ngưỡng 10pt) + `handleSessionButtonUp` (guard `didDrag`) + bounce filter ≤4pt | scenario CGEvent (fsmtest A/B: wobble 3pt → 1 replay; move 36pt → `drag native down posted`, không có `single → replay`) |
| I8 | **Khắc phục dính chuột — Chuyển UP bắt buộc & Post duy nhất**: `postNativeClickTransaction` và `clearStalePrimary` bắt buộc biến đổi sự kiện `up` thành `mouseUp` tương ứng (`leftMouseUp`/`rightMouseUp`/`otherMouseUp`), tuyệt đối cấm gửi sự kiện kiểu `mouseDown` làm sự kiện nhả. Replay event CHỈ post vào một đích duy nhất `.cgSessionEventTap` (cấm post trùng lặp vào `.cghidEventTap` vì macOS sẽ tự route xuống session tạo double click/drag) | `postNativeClickTransaction` + `postNativeUp` trong `EventTapController+InputNormalization` | Code inspection & log: không bao giờ có 2 DOWN liên tiếp không kèm UP, không post đúp tap target |
| I9 | **Watchdog không nuốt drag active**: khi `dragForwarded == true`, watchdog 4s theo dõi thời gian im lặng (`lastActivity`) thay vì tổng thời gian từ lúc bấm; nếu watchdog buộc phải clear một drag session thì bắt buộc phát `postNativeUp` | `scheduleWatchdog` + `clearStalePrimary` trong `EventTapController` | Log contract: `FSM drag native up posted for...` khi watchdog dọn stale drag |
| I10 | **Xả nút an toàn khi dừng/reset**: khi `resetInputState()` (sleep/wake/switch space) hoặc `stop()` / `pause()` / app terminate, phát synthetic `mouseUp` cho các nút đang thực sự active trong `activeSessions` **+ flush đồng bộ mọi replay UP đang hoãn 40ms trong `pendingReplayUps`** (replay đã xóa session nên `releaseSuppressedButtons` không thấy được; không flush sẽ để lại DOWN mồ côi → drag dính, chỉ Esc mới hủy) vào `.cgSessionEventTap` (không phát mù quáng cho mọi nút khi chưa từng bị giữ; không spam reset khi thiếu quyền Accessibility) | `releaseSuppressedButtons` + `flushPendingReplayUps` trong `EventTapController+InputNormalization` | Code inspection: gọi duy nhất từ `resetInputState()` + log `replay queue flushed` |
| I11 | **Bounce filter chỉ áp dụng cho nút TapMouse đang quản lý**: `lastPrimaryUp` chỉ ghi khi button có `activeSessions[button] != nil` HOẶC `buttonClickRecognizer.handles(button)`. Nút không được quản lý (vd. left click không mapping) phải pass-through hoàn toàn — ghi UP của drag rồi bounce-suppress DOWN kế tiếp (< 80ms, ≤4pt) sẽ nuốt UP tương ứng → NSDraggingSession không nhận mouseUp → drag dính chỉ Esc hủy | điều kiện ghi `lastPrimaryUp` trong `EventTapController.process()` | Code inspection: guard `activeSessions[button] != nil \|\| buttonClickRecognizer.handles(button)` bắt buộc có trước khi ghi `lastPrimaryUp` |
| I12 | **Một cú bấm tới app trọn vẹn hoặc bị giữ trọn vẹn** (gốc chung của mọi lỗi dính chuột): app đã nhận DOWN (pass native hoặc TapMouse tự post) thì dragged/UP của cú đó phải tới app; DOWN bị nuốt thì dragged/UP phải nuốt (trừ khi TapMouse đã tự post DOWN, vd. replay/drag native). Không biết DOWN (tap tắt, mất quyền, reset) → không ép. Lỗi cũ từ đây: combo bị chặn cho DOWN B3 chạy native rồi UP B3 bị recognizer nuốt (log 2026-10-23 14:19:10); nhả primary trước nút phụ nên UP nút phụ lọt xuống app; `NativeLookUpSuppressor` nuốt dragged/UP của cú đã tới app khi pressure ≥3 ngón đến giữa chừng | `TapMouseCore/PressLedger.resolve` ở MỘT điểm ra: `EventTapController.settlePress` (mọi DOWN/dragged/UP thật) + `deliverPendingRelease` (UP hoãn của normalizer) + `NativeLookUpSuppressor.handle`; sự kiện tự post ghi qua `recordSynthetic` (tap thấy lại bản post + `postNativeDown`/`postNativeUp` ghi ngay) | `PressLedgerTests` (kịch bản log thật + truth table) + `TapMouseCoreChecks.checkPressLedgerNeverLeavesHalfAPress` + log contract `FSM ledger UP … released/swallowed (I12)` |

**Quy ước cho agent sửa FSM:** thêm nhánh/timing mới → thêm dòng vào bảng này + test (hoặc log
contract) trong cùng commit. Không sửa behavior mà chỉ sửa code. Nhánh mới không cần tự lo
cặp DOWN/UP: `settlePress` chốt I12 cho mọi nhánh. Event tap mới có thể nuốt sự kiện chuột thì phải
chốt quyết định qua `PressLedger` như `NativeLookUpSuppressor`.
