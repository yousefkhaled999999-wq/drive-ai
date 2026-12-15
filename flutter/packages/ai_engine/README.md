# ai_engine

Drive Guard AI engine: drowsiness and phone-use detection, running **on the phone**. No image leaves the device.

- Plan: [docs/ON_DEVICE_ENGINE.md](../../docs/ON_DEVICE_ENGINE.md)
- Who does what, and what each phase delivers: [docs/TEAM_SPLIT.md](../../docs/TEAM_SPLIT.md)

## Use from the app

```dart
import 'package:ai_engine/ai_engine.dart';
```

## Agreed files (Phase 0)

Do not change these without both people agreeing:

| File | What |
|---|---|
| `lib/src/frame_result.dart` | `FrameResult`: face points + phone score for one frame |
| `lib/src/frame_source.dart` | `FrameSource`: implemented by `CameraFrameSource` (real) and `FakeFrameSource` (scenarios) |
| `lib/src/guard_state.dart` | `GuardState`, `GuardLevel`, `GuardReason`, `GuardEvent`: what the screens and the trip summary get |

## Tests

```bash
cd packages/ai_engine
flutter test
```
