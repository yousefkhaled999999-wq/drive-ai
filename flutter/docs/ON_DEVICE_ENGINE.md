# Drive Guard: محرك الكشف جوه تطبيق الفلاتر (On-Device)

الهدف: كشف النعاس (Step 6) وكشف الموبايل (Step 7) يشتغلوا **جوه التطبيق على الموبايل**، من غير ما أي صورة تخرج برا الجهاز.
هنبدأ بـ Android، والكود يفضل جاهز لـ iOS من غير ما نعيد كتابة حاجة.

---

## 1. القرارات الأساسية

| القرار | الاختيار | السبب |
|---|---|---|
| مكان المعالجة | على الموبايل بس | الخصوصية، وكمان بيشتغل من غير نت جوه العربية، والـ latency أقل |
| لغة الكود | **Dart بس**. مفيش Kotlin ولا Swift | بيتكتب مرة واحدة ويشتغل على Android وiOS |
| تشغيل الموديلات | `tflite_flutter` | شغال على Android وiOS، وبيشغّل ملفات `.tflite` على طول |
| موديل الوش | موديلات **MediaPipe نفسها** (`face_detection_short_range.tflite` و `face_landmark.tflite`) | بتطلّع نفس الـ 468 نقطة اللي في Python، فأرقام النقط والـ thresholds تفضل زي ما هي |
| موديل الموبايل | `efficientdet_lite0.tflite` (الافتراضي) أو `phone_model.tflite` | نفس الموديلات اللي اتجربت في Step 7 |
| ML Kit Face Mesh | **مش هنستخدمه** | شغال على Android بس |
| السيرفر | بيستقبل **الـ events والملخص بس** | زي ما الـ UI بيقول: "Video never leaves this phone" |

Kotlin هنحتاجه في حالة واحدة بس: لو القياس على موبايل حقيقي طلّع سرعة أقل من 10 FPS حتى بعد التحسينات اللي في الجزء 7. ساعتها نشغّل MediaPipe الأصلي عن طريق platform channel. ده حل احتياطي، مش جزء من الخطة.

---

## 2. المعمارية

الشغل مقسوم على جزئين، وبينهم interface ثابت (التقسيمة على الفريق في [TEAM_SPLIT.md](TEAM_SPLIT.md)):
- **`FrameSource`** ("يشوف"): بياخد الصورة من الكاميرا، وبيطلّع `FrameResult`، وده فيه النقط و phone score.
- **`GuardBrain`** ("يفهم ويتصرف"): بياخد `FrameResult` وبيطلّع `GuardState` (وفيه إمتى لازم إنذار)، وبيحفظ الـ events.

```
┌──────────────────────── CameraFrameSource implements FrameSource ──────────────────────┐
│ Main isolate:                                                                          │
│   CameraController (front, ResolutionPreset.medium, startImageStream)                  │
│     │ CameraImage (YUV420 على Android / BGRA8888 على iOS)                               │
│     │ لو الـ worker مشغول: الـ frame بتتساب (frame dropping)                            │
│     ▼ planes + timestamp (TransferableTypedData)                                       │
│ Worker isolate (guard_worker.dart):                                                    │
│   1. camera_frames.dart   تحويل + rotate + mirror → RGB (بس للأجزاء المطلوبة)           │
│   2. face_landmarker.dart BlazeFace (أول مرة / لما الوش يضيع) → ROI                     │
│                           face_landmark 192x192 → 468 نقطة بالـ pixels                  │
│   3. phone_detector.dart  efficientdet كل frame تانية → score + box                     │
└─────┼──────────────────────────────────────────────────────────────────────────────────┘
      ▼ Stream<FrameResult>   (FakeFrameSource بيطلّع نفس الشكل من سيناريوهات مكتوبة)
┌──────────────────────────────────── GuardBrain ────────────────────────────────────────┐
│   4. measurements.dart    EAR, MAR, head pose (PnP)                                    │
│   5. drowsiness.dart      DrowsinessDetector (نسخة Step 6)                              │
│      phone_logic.dart     PhoneLogic (نسخة Step 7)                                      │
└─────┼──────────────────────────────────────────────────────────────────────────────────┘
      ▼
 Stream<GuardState> → الشاشات: Calibration / Live Monitoring / Alerts / Summary
                    → ai_bridge.dart (في التطبيق) → AlarmSound + الاهتزاز (موجودين بالفعل)
                                                  → TripTimerController.recordEvent (موجودة بالفعل)
                                                  → LocalTripStore.saveTrip (موجودة بالفعل) → API
```

`GuardBrain` شغال على الـ main isolate، لأن الحسابات بتاعته خفيفة (عمليات على 468 نقطة). الحاجة التقيلة هي الموديلات، وهي شغالة في الـ worker.

### مكان الكود: package اسمه `ai_engine` جوه ريبو تيم الفلاتر

شغل الـ AI كله في **package لوحده** جوه نفس ريبو التطبيق، مش في ريبو تاني ومش متلخبط مع `lib/` بتاع التطبيق:
- **`packages/ai_engine/`** بتاع فريق الـ AI، و **`lib/`** بتاع تيم الفلاتر.
- نسخة واحدة على GitHub، والتعديلات كلها بـ pull requests.
- الـ package بيتختبر لوحده: `cd packages/ai_engine && flutter test`.
- مينفعش نسميه `drive_guard_ai`، لأن ده اسم التطبيق نفسه في `pubspec.yaml`.
- الـ package **مش بيعمل import لأي حاجة من التطبيق**. التطبيق هو اللي بيعمل `import 'package:ai_engine/ai_engine.dart';`.

### الملفات الجديدة

```
packages/ai_engine/
 ├─ pubspec.yaml
 ├─ lib/ai_engine.dart        الملف اللي التطبيق بيعمله import (بيصدّر الـ classes العامة بس)
 └─ lib/src/
 ── متفق عليهم في Phase 0 (ممنوع يتغيروا غير بموافقة الاتنين) ──
 ├─ frame_result.dart        FrameResult: الأرقام اللي بتتنقل من "يشوف" لـ "يفهم"
 ├─ frame_source.dart        abstract class FrameSource
 ├─ guard_state.dart         GuardState, GuardLevel, GuardEvent

 ── "يشوف" ──
 ├─ camera_frames.dart       YUV420/BGRA → RGB، rotation، mirror، crop+resize
 ├─ face_landmarker.dart     BlazeFace + face_landmark + tracking
 ├─ phone_detector.dart      PhoneObjectDetector / PhoneClassifier
 ├─ guard_worker.dart        الكود اللي بيشتغل جوه الـ isolate
 ├─ camera_frame_source.dart CameraFrameSource implements FrameSource (بيملك الـ CameraController)

 ── "يفهم ويتصرف" ──
 ├─ guard_config.dart        كل الأرقام (thresholds والثواني)، بنفس أسماء Step 6/7
 ├─ geometry.dart            Point2/3, Box, دوال مسافة وزوايا
 ├─ measurements.dart        eyeAspectRatio, mouthAspectRatio, normalizeAngle, checkPosition
 ├─ head_pose.dart           solvePnP مبسط (Levenberg–Marquardt) + تحويل لـ pitch/yaw/roll
 ├─ sustained_timer.dart     SustainedTimer
 ├─ calibrator.dart          Calibrator
 ├─ drowsiness.dart          DrowsinessDetector (update, faceLost, events, profile)
 ├─ phone_logic.dart         PhoneLogic (smoothing 0.5s, 1s WARNING, 3s PHONE, PHONE_USE event)
 ├─ driver_profile.dart      DriverProfile + الحفظ (shared_preferences)
 ├─ guard_brain.dart         GuardBrain: FrameSource → Stream<GuardState> + Stream<GuardEvent>
 └─ fake_frame_source.dart   FakeFrameSource implements FrameSource (سيناريوهات للاختبار والشاشات)

packages/ai_engine/assets/models/
 ├─ face_detection_short_range.tflite   (~230 KB)
 ├─ face_landmark.tflite                (~1.2 MB)
 └─ efficientdet_lite0.tflite           (14 MB, من مجلد Python)
    (phone_model.tflite بيفضل برا الريبو لحد ما نقرر نستخدمه، عشان حجم الريبو)

packages/ai_engine/test/        الاختبارات (الجزء 9)
packages/ai_engine/tool/export_golden.py   بيطلّع قيم مرجعية من كود Python لاختبارات Dart

── في التطبيق (lib/ بتاع تيم الفلاتر) ──
lib/services/ai_bridge.dart     بيسمع لـ GuardBrain، وبيوصّله بحاجات التطبيق اللي الـ package مبيعرفهاش:
                                - shouldBeep  → AlarmSound والاهتزاز
                                - كل GuardEvent → TripTimerController.recordEvent(...)
                                - بعد كل event → حفظ الرحلة كـ draft بـ LocalTripStore.saveTrip
```

موديلات الوش بتتاخد من repo MediaPipe الرسمي (`mediapipe/modules/face_detection/` و `mediapipe/modules/face_landmark/`)، وهي نفس الموديلات اللي `mp.solutions.face_mesh` بيستخدمها من جوه.

### pubspec.yaml

```yaml
# packages/ai_engine/pubspec.yaml
name: ai_engine
description: Drive Guard AI engine (on-device drowsiness + phone detection).
publish_to: 'none'
environment:
  sdk: '>=3.3.0 <4.0.0'
  flutter: '>=3.19.0'
dependencies:
  flutter:
    sdk: flutter
  camera: ^0.11.0           # نفس النسخة اللي في التطبيق
  shared_preferences: ^2.3.2
  tflite_flutter: ^0.11.0   # أو أحدث نسخة
dev_dependencies:
  flutter_test:
    sdk: flutter
flutter:
  assets:
    - assets/models/
```

```yaml
# pubspec.yaml بتاع التطبيق: ده التعديل الوحيد فيه
dependencies:
  ai_engine:
    path: packages/ai_engine
```

الموديلات بتتقري من جوه الـ package بالمسار `packages/ai_engine/assets/models/<name>.tflite`.

---

## 3. نقل منطق Python لـ Dart (المرحلة 1)

الكود ده **حسابات بس**، ومش بيعتمد على كاميرا ولا Flutter، فبيتنقل سطر بسطر.

| Python | Dart | ملاحظات |
|---|---|---|
| الإعدادات في أول `step6_full_drowsiness.py` و `step7_drive_guard.py` | `GuardConfig` | نفس الأسماء بـ camelCase. `eyeClosedSec` و `phoneSec` يتقروا بعدين من `company_settings` |
| `LEFT_EYE`, `RIGHT_EYE`, `MOUTH`, `POSE_IDS`, `MODEL_POINTS_3D` | `measurements.dart`, `head_pose.dart` | نفس الأرقام بالظبط |
| `eye_aspect_ratio`, `mouth_aspect_ratio`, `normalize_angle` | `measurements.dart` | |
| `check_position` (الـ hints: Move closer و Raise your head ...) | `measurements.dart` | بيرجّع الرسايل **بالإنجليزي** زي ما هي في Python (`'Move closer'` ...). والشاشة بتعرضها بـ `tr(hint)`، وترجمتها بتتضاف في `lib/l10n/ar.dart` (قاعدة الريبو، والاختبار `test/l10n_test.dart` بيفشل لو نص ناقصه ترجمة) |
| `estimate_head_pose` (`cv2.solvePnP` + `decomposeProjectionMatrix`) | `head_pose.dart` | الجزء 4 |
| `SustainedTimer` (بما فيه إصلاح "العداد بيقف في فترة السماح") | `sustained_timer.dart` | |
| `Calibrator` (5s في الوضع الصح، median، شيل الـ frames اللي الـ pose فشل فيها) | `calibrator.dart` | |
| `DrowsinessDetector` (eye, PERCLOS مع hysteresis 30%/25%, yawns, head direction, `face_lost`, events, latencies) | `drowsiness.dart` | أكبر جزء، حوالي 300 سطر |
| `PhoneDetector` | `phone_logic.dart` | |
| `save_profile` / `load_profile` | `driver_profile.dart` | نفس شكل `driver_1.json`، ومفتاحه في `shared_preferences` هو `driver_profile_<userId>` |
| `FaceLock` (البوكس اللي بيصغر لحد ما يثبت) | widget في الشاشة | ده رسم بس |
| `make_alarm_wav`, `beep` | `AlarmSound` الموجود | الـ cooldown بيفضل 1.5s |

**الوقت:** كل حاجة بالثواني، من `CameraImage` timestamp أو `Stopwatch`. مفيش أي حاجة بتتحسب بعدد الـ frames، فالنتيجة واحدة سواء الموبايل شغال على 12 FPS أو 30 FPS.

---

## 4. Head pose من غير OpenCV

مفيش `cv2.solvePnP` في Dart، فهنكتب نسخة صغيرة (حوالي 150 سطر):

1. المجاهيل 6: rotation vector (3) و translation (3). القيمة الابتدائية: rotation = 0 و translation = (0, 0, 500).
2. **Levenberg–Marquardt** على الـ reprojection error بتاع الـ 6 نقط، بنفس الـ camera matrix (`focal = frame_w` والمركز في نص الصورة). ده نفس اللي `SOLVEPNP_ITERATIVE` بيعمله.
3. Rodrigues → rotation matrix → Euler angles، بنفس ترتيب `decomposeProjectionMatrix`، وبعدها `normalizeAngle`.
4. **التحقق:** `packages/ai_engine/tool/export_golden.py` بيلف الوش الـ 3D بزوايا معروفة (زي اختبار `test_step6.py`)، ويحفظ النقط ونتيجة OpenCV في JSON. اختبار Dart لازم يطلّع نفس الزوايا بفرق أقل من 0.5°.

بديل احتياطي لو طلعت مشكلة: `face_landmark.tflite` بيدي z لكل نقطة، فممكن نحسب pitch و roll من الـ 3D points على طول. لكن هنبدأ بـ PnP عشان الأرقام تطابق الـ profiles والـ thresholds اللي اتظبطت في Python.

---

## 5. الكاميرا وتحويل الصورة

- **كاميرا واحدة بس:** Android مش بيسمح بفتح الكاميرا مرتين. الـ `CameraFrameSource` هو اللي يملك الـ `CameraController`. فيه دلوقتي **3 أماكن** في التطبيق بتعمل `CameraController` لوحدها: `CalibrationScreen` (`register_permissions_calibration_flow.dart`)، و `TopTripCameraPreview` (`top_trip_camera_preview.dart`)، و `LiveCameraPreviewScreen` (`live_camera_preview_screen.dart`). التلاتة لازم يعرضوا الكاميرا بتاعة الـ source بس (`CameraPreview(source.controller!)`)، ومحدش فيهم يفتح كاميرا لوحده. ولما الـ source يبقى `FakeFrameSource`، الـ `controller` بيبقى null، والشاشة بتعرض مكانه placeholder.
- الإعدادات: الكاميرا الأمامية و `ResolutionPreset.medium` (حوالي 640x480، زي الـ webcam). `imageFormatGroup` بيبقى `yuv420` على Android و `bgra8888` على iOS.
- **Rotation:** الـ sensor بتاع الكاميرا الأمامية في Android غالباً `sensorOrientation = 270`. لازم نلف الصورة للوضع الطولي (portrait) قبل الموديل، وبعدها نعمل mirror زي `cv2.flip(frame, 1)`.
- **السرعة:** منحوّلش الصورة كلها لـ RGB. BlazeFace محتاج 128x128 بس، و face_landmark محتاج crop 192x192، و efficientdet محتاج 320x320. فكل موديل بياخد الـ pixels بتاعته من الـ YUV على طول (sample + crop + resize في خطوة واحدة).
- **الفرق الوحيد بين Android وiOS** موجود في `camera_frames.dart`: دالة لـ YUV420 ودالة لـ BGRA. وده الجزء الوحيد اللي محتاج يتجرب على iOS لوحده.

---

## 6. الموديلات

### الوش (`face_landmarker.dart`)
1. **BlazeFace short-range:** الـ input بتاعه 128x128، والـ output فيه 896 anchors. نعمل generate للـ anchors (strides 8 و 16 و 16 و 16)، وبعدين sigmoid و NMS، فيطلع box الوش ونقطتين العينين. **بيشتغل بس** أول مرة، أو لما الـ tracking يضيع.
2. **ROI:** box مربع بزيادة 1.5x، ومتلفوف بزاوية الخط اللي بين العينين (نفس طريقة MediaPipe).
3. **face_landmark:** الـ input بتاعه crop 192x192، والـ output عبارة عن 468×3 نقطة وscore إن فيه وش. النقط بترجع لإحداثيات الصورة عن طريق inverse بتاع الـ crop والـ rotation.
4. **Tracking:** الـ ROI بتاع الـ frame الجاية بيتحسب من نقط الـ frame دي، فمش محتاجين BlazeFace كل frame. لو الـ score نزل تحت 0.5، نعتبر الوش ضاع ونرجع لـ BlazeFace.
5. لو مفيش وش بنستدعي `detector.faceLost(t)`، ودي فيها نفس منطق `FACE_LOST_GRACE_SEC` و "face out of view".

### الموبايل (`phone_detector.dart`)
- **EfficientDet-Lite0** (الافتراضي): الـ input بتاعه 320x320 uint8، والـ outputs هي boxes و classes و scores و count، والـ NMS جوه الموديل. **رقم class "cell phone" بيتقري من الـ labelmap** اللي جوه الـ metadata بتاعة الموديل، ومش بيتكتب ثابت في الكود. الـ threshold المبدئي 0.30، وبيشتغل كل frame تانية.
- **phone_model.tflite** (classifier): الـ input بتاعه الصورة كلها 224x224 float من 0 لـ 255، والـ threshold بتاعه 0.3785 من `model_config.json`.
- الاتنين بيرجّعوا `(score, box?)` لـ `PhoneLogic.update(score, t)`.

---

## 7. السرعة

| الهدف | القيمة |
|---|---|
| الوش (landmarks) | 15 FPS أو أكتر على موبايل متوسط |
| الموبايل | كل frame تانية أو تالتة |
| latency الإنذار | أقل من 2000 ms (نفس هدف Python، ومحسوب بنفس الطريقة) |

لو السرعة طلعت أقل من كده، نعمل التحسينات دي بالترتيب:
1. نشغّل الـ phone detector كل 3 frames بدل 2.
2. نفعّل `GpuDelegateV2` على Android و `GpuDelegate` (Metal) على iOS. الاتنين موجودين في `tflite_flutter`.
3. نستخدم `XNNPack` بـ 2 أو 4 threads.
4. نقلل الـ resolution لـ `ResolutionPreset.low`.
5. آخر حل: MediaPipe native عن طريق Kotlin (الجزء 1).

**Isolate:** worker واحد بيفضل شغال طول الرحلة، والـ interpreters بتتحمّل فيه مرة واحدة. لو frame جت والـ worker لسه مشغول، بنسيبها. ده بيضمن إن الـ UI ميتأخرش، وإن الحالة اللي ظاهرة دايماً بتاعة آخر frame.

---

## 8. الربط بالشاشات الموجودة

### الـ API بتاع الشاشات
```dart
// frame_source.dart (متفق عليه في Phase 0)
abstract class FrameSource {
  CameraController? get controller;   // للـ CameraPreview. null في FakeFrameSource
  Stream<FrameResult> get frames;
  Future<void> start();
  Future<void> stop();
}

// guard_brain.dart: الشاشات بتكلّم ده بس
class GuardBrain {
  GuardBrain(this.source);            // CameraFrameSource أو FakeFrameSource
  final FrameSource source;
  CameraController? get controller => source.controller;
  Stream<GuardState> get states;

  Future<void> start({required DriverProfile? profile, GuardMode mode}); // calibration | monitoring
  Future<void> stop();
  void recalibrate();
}

// GuardBrain كمان بيطلّع:
//   Stream<GuardEvent> get events;   // event واحد لما الحالة تخلص (EYE_CLOSURE / HEAD_NOD / YAWN / PHONE_USE)
// والتطبيق (ai_bridge.dart) هو اللي بيحفظه. الـ package مبيحفظش رحلات.

class GuardState {
  final GuardLevel level;          // calibrating, safe, warning, drowsy, critical, phone
  final GuardReason reason;        // none, eyesClosed, headDown, headBack, headSide, yawn, manyYawns, perclos, faceLost, phone
  final bool shouldBeep, faceFound, faceOutOfView, inPosition;
  final double? ear, mar, pitch, roll, perclos;   // null لو مفيش وش
  final double eyeClosedSec, headTiltSec, phoneScore, phoneSec;
  final CalibrationStatus calibrationStatus;     // notNeeded, inProgress, succeeded, failed
  final double calibrationProgress;              // 0..1
  final List<String> positionHints;              // 'Move closer', 'Raise your head', ... (بالإنجليزي، والشاشة بتعمل tr())
  final Rect? faceBox, phoneBox;                 // للرسم
  ...
}
```

الشكل الكامل في الكود: [`packages/ai_engine/lib/src/guard_state.dart`](../packages/ai_engine/lib/src/guard_state.dart). الـ `DriverProfile` بيتحفظ جوه الـ package، والشاشة بتعرف النتيجة من `calibrationStatus` بس.

### الشاشات
| الشاشة | دلوقتي | بعد الربط |
|---|---|---|
| **07 Calibration** (`CalibrationScreen`) | أنيميشن وبعدين `setCalibrated(true)` | الإطار البيضاوي لونه أحمر أو أخضر حسب `inPosition`، والـ hints بتظهر بـ `tr()`، والـ progress بيتعد بس والسواق في الوضع الصح. لو نجحت: نحفظ الـ `DriverProfile` وبعدها `setCalibrated(true)`. لو فشلت (أقل من 30 عينة): رسالة "حاول تاني" ومفيش حاجة بتتحفظ |
| **09 Countdown** | "Face found · camera ready" نص ثابت | بيبقى حقيقي من `faceFound`. والـ engine بيبدأ هنا عشان الموديلات تكون جاهزة قبل ما الرحلة تبدأ |
| **10 / 11 Live Monitoring** | Safe و Warning منفصلين | شاشة واحدة بتسمع لـ `states`: `safe` تبقى خضرا، و `warning` تبقى صفرا ومعاها السبب |
| **12 Alert · Drowsiness** | بتتفتح من زرار | بتتفتح لوحدها لما الحالة تبقى `drowsy` أو `critical`، وبتتقفل لما الحالة ترجع `safe` أو `warning` |
| **13 Alert · Phone use** | بتتفتح من زرار | بتتفتح لوحدها لما الحالة تبقى `phone` |
| **14 / 15 Stop + Summary** | الـ events بتيجي من `TripTimerController.events`، وبتتحفظ بـ `LocalTripStore.saveTrip` في آخر الرحلة (موجود بالفعل) | زي ما هو. الفرق الوحيد إن الـ events بقت جاية من `GuardBrain` عن طريق `ai_bridge.dart` |
| **17 Settings → Recalibrate face** | بيفتح `CalibrationScreen(fromSettings: true)` | زي ما هو، بس بيكتب فوق الـ profile القديم |

### الإنذار
الصوت والاهتزاز والـ wakelock **موجودين في التطبيق بالفعل**. الـ package مبيعرفش `AlarmSound`، فـ `GuardBrain` بيقول بس "لازم إنذار" (`shouldBeep` و `level`). وملف صغير في التطبيق، `lib/services/ai_bridge.dart`، هو اللي بيسمع لـ `states` ويشغّل الإنذار لوحده بدل الزرار:
- `AlarmSound.play(AlarmKind.drowsy / phone)` في [alarm_sound.dart](../lib/services/alarm_sound.dart)، والملفات `assets/sounds/alarm_drowsy.wav` و `alarm_phone.wav`. بيتكرر كل 1.5s طول ما `shouldBeep` بـ true.
- الاهتزاز موجود في `_FullScreenAlert` (`HapticFeedback.heavyImpact()`).
- `WakelockPlus.enable()` موجود في `TripTimerController`، ولازم يفضل شغال، لأن لو الشاشة قفلت الكاميرا بتقف والمراقبة بتقف معاها.

### الـ Events والسيرفر
- كل event شكله `{type, start_time, duration_sec, direction?}`، والـ type **واحد من 4 بس**: `EYE_CLOSURE` و `HEAD_NOD` و `YAWN` و `PHONE_USE`. ده نفس شكل جدول `risk_events`، ونفس الأنواع اللي كود Python بيسجّلها. PERCLOS بيغيّر الحالة (WARNING أو DROWSY) بس، ومش بيتسجل كـ event.
- **التطبيق فيه بالفعل** مكان للـ events: `TripTimerController.recordEvent(type:, durationSec:, severity:)` بيضيفها لرحلة شغالة، و `LocalTripStore.saveTrip` بيحفظ الرحلة والـ events على الموبايل لما الرحلة تخلص، والملخص والـ history بيقروا منهم. وموديل `TripEvent` في `api_service.dart` مكتوب فيه نفس الـ 4 أنواع. **فمش هنعمل مخزن جديد:** `ai_bridge.dart` بيحوّل كل `GuardEvent` لـ `recordEvent`.
- **تعديلين صغيرين في التطبيق (بالتنسيق مع تيم الفلاتر):**
  1. `recordEvent` بيحط `time: DateTime.now()`، ودي لحظة ما الـ event **خلص**. محتاجين parameter اختياري `time` عشان نبعت وقت **بداية** الـ event، زي `start_time` في Python.
  2. الرحلة بتتحفظ في الآخر بس. عشان الـ events متضيعش لو التطبيق قفل في النص، `ai_bridge.dart` بيحفظ الرحلة كـ draft (`status: 'ACTIVE'` و id ثابت للرحلة) بعد كل event بـ `LocalTripStore.saveTrip`.
- **مهم:** `_FullScreenAlert` بيعمل `TripTimerController.recordEvent(...)` لما شاشة التنبيه تظهر (في `trip_and_monitoring_flow.dart`). بعد الربط، الـ events لازم تيجي من `GuardBrain` **بس**، وإلا كل تنبيه هيتسجل مرتين. السطر ده يتشال في Phase 3.
- **محتاجين من الباك إند endpoint**، زي `POST /trips` بالملخص والـ events. الـ `ApiService` دلوقتي فيه GET بس، والشاشة مكتوب فيها "Trip upload is coming soon".

---

## 9. الاختبارات

1. **Unit tests** (`cd packages/ai_engine && flutter test`، من غير كاميرا): نحوّل الـ 73 اختبار بتوع `test_step6.py` واختبارات `test_step7.py` بنفس البيانات الصناعية على 30 FPS. ده بيغطي: الرمشة، والعداد اللي بيقف في فترة السماح، و PERCLOS hysteresis، والتثاؤب، واتجاه الراس، والوش اللي بيضيع، والـ latency.
2. **Golden tests:** سكريبت `packages/ai_engine/tool/export_golden.py` بيشغّل كود Python الحقيقي على تسلسلات inputs ويحفظ الـ outputs (الحالة في كل frame والـ events) في JSON. Dart لازم يطلّع **نفس النتيجة بالظبط**. ده بيضمن إن النقل مظبوط مش بس "قريب".
3. **Head pose:** نقارن الزوايا مع OpenCV، والفرق المسموح أقل من 0.5° (الجزء 4).
4. **على الموبايل:** شاشة debug مخفية (من Settings) بتعرض FPS و EAR و MAR و pitch و roll و phone score، ومعاها latency الإنذار.

---

## 10. حاجات لازم تتظبط تاني على الموبايل

الأرقام دي اتظبطت على webcam اللابتوب. الموبايل مركّب على التابلوه، وزاويته وبُعده عن السواق مختلفين:

| الإعداد | ليه ممكن يتغير |
|---|---|
| `FACE_MIN_WIDTH` / `FACE_MAX_WIDTH` (0.25 لـ 0.50) | الصورة طولية والموبايل أبعد، فالوش هيبقى أصغر في الصورة |
| `GUIDE_CENTER` (0.5, 0.45) | الموبايل غالباً بيبقى تحت أو على جنب من وش السواق |
| `TARGET_PITCH` و `PITCH_TOL` | الكاميرا بتبص لفوق على الوش، فالـ pitch الطبيعي مش هيبقى 0 (والـ profile بيحفظ `baseline_pitch` عشان كده) |
| `HEAD_DOWN_SIGN` | لازم نتأكد مرة على الموبايل: بص لتحت والرقم المفروض يزيد |
| `MAR_THRESHOLD` (0.5) | نجربه وقت الكلام ووقت التثاؤب |
| phone threshold (0.30) | الكاميرا الأمامية للموبايل بتشوف الإيد من زاوية مختلفة |

---

## 11. iOS بعدين (Checklist)

- [ ] `ios/Runner/Info.plist`: نضيف `NSCameraUsageDescription` (وبتاع اللوكيشن لو مش موجود).
- [ ] `ios/Podfile`: `platform :ios, '13.0'` أو أعلى.
- [ ] نجرب `bgra8888` في `camera_frames.dart`، والـ rotation، والـ mirror.
- [ ] نفعّل `GpuDelegate` (Metal) لو السرعة محتاجة.
- [ ] نشغّل نفس شاشة الـ debug، ونقارن الأرقام مع Android.

مفيش أي ملف في `packages/ai_engine/` هيتغير غير `camera_frames.dart`.

---

## 12. المراحل

دي المراحل لو شخص واحد شغال. لو شخصين، التقسيمة والـ phases وإيه اللي يتسلّم في آخر كل phase موجودين في [TEAM_SPLIT.md](TEAM_SPLIT.md).

**قبل أي حاجة:** نشغّل الموديلين (الوش والموبايل) على موبايل Android حقيقي ونقيس الوقت، حتى لو الكود مش نضيف. لو طلع بطيء، نقرر GPU delegate أو Kotlin في الأول، مش في الآخر.

| المرحلة | الشغل | ينتهي لما | الوقت التقريبي |
|---|---|---|---|
| **1. المنطق** | `frame_result`, `frame_source`, `guard_state`, `guard_config`, `measurements`, `head_pose`, `sustained_timer`, `calibrator`, `drowsiness`, `phone_logic`, `driver_profile`, والاختبارات، و `export_golden.py` | كل الاختبارات PASS ونتايج Dart مطابقة لـ Python | 3-4 أيام |
| **2. الموديلات** | `camera_frames`, `face_landmarker`, `phone_detector`, `guard_worker`, `camera_frame_source`، وشاشة debug | على موبايل Android: نقط الوش متطابقة مع الصورة، والـ EAR بيقل لما العين تقفل، والموبايل بيتكشف، و FPS 15 أو أكتر | 4-6 أيام |
| **3. الربط** | `guard_brain`, `fake_frame_source`، و `ai_bridge.dart` في التطبيق، و Calibration الحقيقية، و Countdown، والمراقبة، والتنبيهات | رحلة كاملة من أول ما تبدأ لحد ما تخلص، والتنبيهات بتظهر لوحدها، والـ events بتظهر في الملخص مرة واحدة، ومش بتضيع لو التطبيق قفل | 3-4 أيام |
| **4. الضبط** | ضبط الأرقام في الجزء 10 على موبايلين أو تلاتة، وقياس الـ latency، وتجربة إن الإنذار الكاذب مش بيحصل | تجربة في عربية حقيقية من غير إنذار كاذب، ومن غير ما يفوّت حالة نعاس | 2-3 أيام |
| **5. الإرسال** | endpoint الـ events مع الباك إند | الـ events بتوصل جدول `risk_events` | يعتمد على الباك إند |
| **6. iOS** | الـ checklist اللي في الجزء 11 | نفس نتايج Android | 1-2 يوم |

---

## 13. المخاطر

| الخطر | الحل |
|---|---|
| موبايل ضعيف وال FPS قليل | التحسينات اللي في الجزء 7، وأسوأ حل هو Kotlin + MediaPipe native |
| الموبايل بيسخن في رحلة طويلة | نقلل الـ FPS لـ 10 لما الحالة تبقى `safe` لفترة، ونرجّعها 15 أو أكتر أول ما تظهر أي علامة |
| إضاءة الليل | ده نفس قيد نسخة Python. نجرب بالليل في المرحلة 4، وممكن نزود brightness الشاشة كمصدر نور |
| نضارة شمس | EAR مش هيشتغل. الـ head pose و `face_lost` بيفضلوا شغالين، ونعرض تنبيه للسواق وقت الـ Calibration |
| الموبايل نفسه اللي في الحامل يتكشف كـ "phone" | مش هيحصل، لأن الكاميرا الأمامية مش بتشوف الموبايل اللي هي فيه. لكن نتأكد إن موبايل تاني على التابلوه مش بيعمل إنذار كاذب، عن طريق شرط إن الـ box يكون قريب من الوش أو الإيد |
| التطبيق يروح background | الكاميرا بتقف. بنعرض تنبيه "المراقبة وقفت" ونسجّل event. ومن الأول بنطلب إن الشاشة تفضل مفتوحة |
