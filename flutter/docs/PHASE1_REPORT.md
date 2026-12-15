# Drive Guard: تقرير Phase 1، والمطلوب في Phase 2

آخر تحديث: 14 ديسمبر 2026. الكود كله في `main` (PR #3 و PR #4).

الخطة: [TEAM_SPLIT.md](TEAM_SPLIT.md) و [ON_DEVICE_ENGINE.md](ON_DEVICE_ENGINE.md).

---

## الخلاصة

- **Phase 1 خلصت للشخصين.** الشخص الأول (الكاميرا وموديل الوش) والشخص التاني (منطق Python بـ Dart).
- **على الموبايل الحقيقي:** الوش لوحده **30 FPS**. مع موديل الموبايل **11 FPS**، وده أقل من المطلوب (15). الحل في Phase 2: موديل الموبايل يشتغل في isolate لوحده.
- **القرار:** نكمل بـ `tflite_flutter` على الـ CPU. الـ GPU ما فرقش، ومش محتاجين Kotlin.
- **فاضل من Phase 1:** فيديو 30 ثانية للشاشة، وإن تيم الفلاتر يبص على تعديل الـ Android (تحت).

---

## 1. اللي اتعمل

كل الملفات في `packages/ai_engine/`.

### الشخص الأول: "يشوف"

| الملف | بيعمل إيه |
|---|---|
| `lib/src/camera_frames.dart` | بياخد صورة الكاميرا (YUV420 على Android، و BGRA على iOS) ويحوّلها RGB، ويلفها للوضع الطولي، ويعمل mirror للكاميرا الأمامية |
| `lib/src/face_landmarker.dart` | BlazeFace (يلاقي الوش) + `face_landmark.tflite` (يطلّع الـ 468 نقطة). بعد ما يلاقي الوش مرة، بيتابعه من النقط نفسها، ومش بيشغّل BlazeFace تاني غير لو الوش ضاع |
| `lib/src/phone_detector.dart` | بيشغّل `efficientdet_lite0.tflite` لقياس السرعة بس. فك المخرجات لسه (Phase 2) |
| `lib/src/face_debug_screen.dart` | شاشة debug: النقط على الوش (العين بالأحمر)، و FPS، ووقت كل موديل، و EAR مؤقت |
| `assets/models/` | الـ 3 موديلات: `face_detection_short_range.tflite` (0.2 MB)، و `face_landmark.tflite` (1.2 MB)، و `efficientdet_lite0.tflite` (14 MB) |
| `tool/face_debug_main.dart` | تطبيق صغير بيفتح شاشة الـ debug بس |
| `tool/face_check.py` + `tool/face_check_test.dart` | بيقارن نقط Dart بنقط MediaPipe في Python على نفس الصورة |

**الـ EAR المؤقت** في شاشة الـ debug بيتمسح في Phase 3. الحساب الحقيقي في `measurements.dart`.

### الشخص التاني: "يفهم ويتصرف"

نقل حرفي لـ `step6_full_drowsiness.py` و `step7_drive_guard.py`:

| الملف | بيعمل إيه |
|---|---|
| `lib/src/guard_config.dart` | كل الأرقام اللي في Python، و `withCompanySettings` لإعدادات الشركة (ثواني قفل العين، وثواني الموبايل) |
| `lib/src/measurements.dart` | EAR، و MAR، وبوكس الوش، وكلام الـ Calibration ("قرّب"، "ابعد"...) |
| `lib/src/head_pose.dart` | `solvePnP` وزوايا الراس، بنفس طريقة OpenCV بالظبط |
| `lib/src/sustained_timer.dart` | عدّاد "الحالة مستمرة بقالها كام ثانية" |
| `lib/src/calibrator.dart` | المعايرة: بيجمع EAR والزوايا ويحسب الـ baseline والحد |
| `lib/src/drowsiness.dart` | `DrowsinessDetector`: الحالات (ALERT ... CRITICAL)، و PERCLOS، والتثاؤب، والـ events |
| `lib/src/phone_logic.dart` | `PhoneLogic`: متوسط الاحتمال، و OK / WARNING / ALARM |
| `lib/src/driver_profile.dart` | حفظ نتيجة المعايرة لكل سواق بـ `shared_preferences` |
| `tool/export_golden.py` | بيشغّل كود Python الحقيقي ويطلّع النتايج في `test/golden/*.json` عشان Dart يتقارن بيها |
| `tool/demo_test.dart` | رحلة متخيلة بتطبع الحالات، للتجربة من غير موبايل: `flutter test tool/demo_test.dart` |

---

## 2. نتايج الاختبارات على الكمبيوتر

| الاختبار | النتيجة |
|---|---|
| `cd packages/ai_engine && flutter test` | **439 PASS** |
| `cd packages/ai_engine && flutter analyze` | No issues |
| `flutter test` في التطبيق | **26 PASS** |
| `flutter analyze lib test` في التطبيق | 50 ملاحظة، كلها كانت موجودة قبل Phase 1، ومفيش ولا واحدة في `ai_engine` |
| Golden: Dart مقابل Python الحقيقي | مطابق في كل frame (الحالة، والسبب، والعدادات، والـ events) في 16 سيناريو نعاس وسيناريوهات الموبايل |
| Head pose مقابل OpenCV (300 وش) | أقصى فرق **0.038°** (المطلوب أقل من 0.5°) |
| نقط الوش من Dart مقابل MediaPipe في Python (صورة اختبار) | متوسط الفرق **1.06 px** (أقصى 2.6 px) بعد لف 270 + mirror، و **1.22 px** من BGRA |

**ملاحظات من النقل** (عشان محدش يتلخبط لو شاف الكود):
- OpenCV أحياناً بيرجّع حل "مقلوب" للـ head pose (المسافة سالبة). Dart بيعمل زيه بالظبط، عشان الزوايا تطابق Python.
- Python 3.12 بيجمع الأرقام بطريقة أدق من الجمع العادي (Neumaier)، فـ `pythonSum` بيعمل زيه. من غيرها، حالات قريبة من الحد كانت بتختلف.
- التقريب في Python بيقرّب الـ .5 للرقم الزوجي، و `pyRound` / `pyFixed` بيعملوا زيه.

---

## 3. نتايج الموبايل الحقيقي

**الموبايل:** realme RMX3741، معالج MediaTek Dimensity 1080، Android 15.
**الإعداد:** release build، CPU بـ 4 threads، الكاميرا الأمامية 480×720، لف 270 + mirror (اتأكدنا إنه الصح).

### السرعة

| الموديل / الخطوة | الوقت |
|---|---|
| تجهيز الصورة (YUV → RGB + لف + قص) | 7–9 ms |
| `face_landmark` (الـ 468 نقطة) | ~8.5 ms (8.2–10) |
| BlazeFace (بيشتغل بس لما الوش يضيع) | ~10 ms (أول مرة 418 ms) |
| `efficientdet_lite0` (الموبايل) | **~110 ms** (107–115) |

| الحالة | FPS | وقت الفريم |
|---|---|---|
| الوش لوحده، إضاءة كويسة | **30** (أقصى حاجة الكاميرا بتطلعها) | 17.5 ms |
| الوش لوحده، أوضة ضلمة | 20 (الكاميرا هي اللي بطيئة في الضلمة، مش الموديل) | |
| الوش + موديل الموبايل (كل فريمين) | **11–13** ❌ | 72–77 ms |

- **GPU delegate:** الموبايل مفيهوش OpenCL، فبيرجع لـ OpenGL، وما فرقش (موديل الموبايل فضل ~107 ms). **القرار: CPU.**
- موديل الموبايل لوحده بياخد 7 أضعاف وقت الوش كله، وبيوقف تتبع الوش وهو شغال. ده سبب الـ 11 FPS.

### الدقة

| الاختبار | النتيجة |
|---|---|
| النقط على الوش | ✅ لازقة على العين والبق والأنف |
| النقط مع الحركة (لف يمين وشمال، ميل، بص لتحت، فتح البق، قرب وبعد) | ✅ ماشية مع الوش. الوش ضاع حوالي ثانية واحدة في المجموع وسط الحركات الكبيرة، ورجع لوحده |
| الخروج من الكادر وتغطية الكاميرا | ✅ مكتوب "no face" والنقط بتختفي، ولما الوش يرجع، النقط بترجع في أقل من ثانية |
| EAR عين مفتوحة | **0.247** |
| EAR عين مقفولة | **0.170** (نزل 31%) ✅ |

**ملاحظة على الـ EAR:** النزول أقل من المتوقع (كنا مستنيين 0.12 أو أقل). السبب إن `face_landmark.tflite` مش نسخة الـ attention اللي Python بيستخدمها (`refine_landmarks=True`)، فنقط الجفن مش بتقفل للآخر. على صورة الاختبار، Dart طلّع 0.25 و Python طلّع 0.27.
بعد المعايرة الحد بيبقى 0.75 × 0.247 ≈ **0.185**، و 0.170 تحته، فالعين المقفولة بتتحسب صح. بس الهامش صغير. **لو ظهرت إنذارات غلط أو غمضات مش بتتلقط في Phase 3، نجرب `face_landmark_with_attention.tflite`.**

**عداد الـ detector** في شاشة الـ debug (مثلاً `detector 10.0 (298x)`) بيعد **كام فريم اشتغل فيه BlazeFace**، مش كام مرة الوش ضاع. وانت برا الكادر بيشتغل في كل فريم، فلو قعدت برا 3 ثواني هيزيد حوالي 100.

### متعملش لسه
- فيديو 30 ثانية لشاشة الـ debug.
- اختبار النضارة (عادية وشمس). اختياري.

---

## 4. تشغيل شاشة الـ debug على الموبايل

1. على الموبايل: Settings ← About phone ← دوس على Build number 7 مرات. بعدين Developer options ← فعّل USB debugging.
2. وصّل الموبايل بالكابل، ووافق على "Allow USB debugging" على الموبايل.
3. من فولدر التطبيق:
   ```
   flutter devices
   flutter run --release -t packages/ai_engine/tool/face_debug_main.dart
   ```
   استخدم `--release` دايماً. الـ debug build أبطأ كتير، وأرقامه متنفعش.

**أزرار الشاشة:** `Use GPU` / `Use CPU`، و `Phone model ON/OFF`، و `Rotate +90` و `Mirror` و `Flip dots` (لو النقط مش على الوش في موبايل تاني).

---

## 5. حاجات لازم تبقى عارفها

- **تعديل في ملفات تيم الفلاتر** (عشان `tflite_flutter` 0.11.0 يتبني). دخل في PR #4، **ولازم تيم الفلاتر يعرف**:
  - `android/build.gradle.kts`: بلوك `subprojects` بيثبّت `org.tensorflow:tensorflow-lite*` على 2.16.1 في كل الموديولات (من غيره: namespace مكرر مع AGP 9). ولموديول `tflite_flutter` بس: `compileSdk = 35`، و Kotlin `jvmTarget` 1.8.
  - ملف جديد `android/app/proguard-rules.pro`: `-dontwarn` لكلاسين من الـ GPU delegate (من غيره الـ release build بيقع في R8).
- **`flutter pub get` على Windows** بيغيّر نهايات السطور في ملفات `linux/` و `macos/` و `windows/` المتولدة. **متعملوش commit للتغيير ده.**
- **الـ 3 interfaces** (`frame_result.dart` و `frame_source.dart` و `guard_state.dart`) ممنوع تتغير غير لو الاتنين اتفقوا.

---

## 6. المطلوب في Phase 2

ابدأ من `main`:
```
git checkout main
git pull
git checkout -b ai/phase2-eyes      # أو ai/phase2-brain
```

### الشخص الأول: موديل الموبايل و `CameraFrameSource`

**1. موديل الموبايل في isolate لوحده (أهم حاجة، ابدأ بيها).**
- ده الحاجة الوحيدة اللي واقعة في الاختبار دلوقتي (11 FPS والمطلوب 15).
- الهدف: الوش يفضل 30 FPS، وموديل الموبايل يشتغل جنبه بسرعته (~7–8 مرات في الثانية)، ودي كفاية لأن إنذار الموبايل مبني على ثواني.
- `tflite_flutter` فيه `IsolateInterpreter`، ابدأ بيه. ولو frame جت والـ isolate لسه مشغول، يسيبها، ويبعت `phoneScore: null` في الـ `FrameResult` بتاعها.
- لو لسه تقيل: جرّب نسخة int8 من efficientdet_lite0، أو input أصغر.

**2. فك مخرجات efficientdet** (`phone_detector.dart`).
- الموديل ده **مفيهوش NMS جواه**: المدخل 1×320×320×3 float، والمخرجات `0` = 1×19206×90 scores و `1` = 1×19206×4 boxes خام. يعني محتاج anchors، وفك الـ boxes، و NMS في Dart.
- "cell phone" = label **76** من الـ 90 اللي في `labels.txt`.
- لسه متأكدناش إن المدخل -1..1 هو الصح، وإن الـ scores محتاجة sigmoid. **اتأكد منهم قصاد MediaPipe ObjectDetector في Python** بنفس طريقة `tool/face_check.py`: صورة فيها موبايل، والـ score والـ box من الاتنين لازم يطابقوا.
- الناتج: `phoneScore` (0..1) و `phoneBox`. وطريقة تحويل الـ detections لاحتمال لازم تكون زي `step7_drive_guard.py` بالظبط، لأن `PhoneLogic.update(prob, t)` مستني نفس الرقم. الحد `GuardConfig.phoneThreshold` = 0.30.
- **نتأكد إزاي:** امسك موبايل قدام الكاميرا: الـ score يعلى والـ box يترسم. شيله: الـ score ينزل.

**3. `CameraFrameSource implements FrameSource`.**
- بيفتح الكاميرا، ولكل frame بيطلّع `FrameResult(t, width, height, landmarks, phoneScore, phoneBox)`.
- `t` بالثواني من ساعة بتمشي لقدام بس (زي `time.monotonic()`)، و `width`/`height` بعد اللف والـ mirror. اللوجيك ده كله موجود في `face_debug_screen.dart`، انقله منها.
- `CameraController` واحد بس في التطبيق كله (`CameraFrameSource.controller`)، وشاشة الرحلة والـ Calibration يعرضوه.
- شاشة الـ debug تاخد أرقامها من `CameraFrameSource.frames` نفسه.

**4. الثبات.** 10 دقايق متواصلة من غير crash، والموبايل ما يسخنش جامد، والـ UI ما يهنّجش.

### الشخص التاني: `GuardBrain` والشاشات بأرقام وهمية

**1. `FakeFrameSource implements FrameSource`** بـ 5 سيناريوهات على الأقل: عين مقفولة، وراس واقعة، و 3 تثاؤبات، وموبايل، ووش برا الكاميرا.
- أسهل طريقة: تاخد نقط وش حقيقية ثابتة، وتحرّك نقط الجفن (`leftEyeIds` و `rightEyeIds` في `measurements.dart`) عشان الـ EAR يقل، ونقط البق عشان الـ MAR يزيد.
- سيناريوهات `test/golden/drowsiness_golden.json` ممكن تساعدك تختار الأرقام.

**2. `GuardBrain`:** بياخد `FrameSource`، ولكل `FrameResult`:
- فيه وش: `bothEyesAspectRatio` و `mouthAspectRatioOf` و `headPoseOf` ← `DrowsinessDetector.update(ear, mar, pitch, t, roll:, inPosition:)`. وأثناء المعايرة `inPosition` بتيجي من `checkPosition`.
- مفيش وش: `DrowsinessDetector.faceLost(t)`.
- فيه `phoneScore`: `PhoneLogic.update(prob, t)`.
- بيطلّع `Stream<GuardState>` و `Stream<GuardEvent>` (الـ events الجديدة من `DrowsinessDetector.events` و `PhoneLogic.events`).
- `shouldBeep` موجود في الاتنين.
- **نتأكد إزاي:** اختبار بياخد `FakeFrameSource` ويتأكد إن `GuardState` بتطلع صح في كل سيناريو.

**3. `lib/services/ai_bridge.dart`** (في `lib/` بتاع تيم الفلاتر، فبيدخل بـ PR هم يراجعوه):
- الإنذار: `AlarmSound.play(...)` والاهتزاز يشتغلوا لوحدهم لما `shouldBeep` تبقى true، ويتكرروا كل 1.5 ثانية، ويقفوا لما الحالة ترجع.
- الـ events: `TripTimerController.recordEvent(type:, durationSec:, severity:)`، مع parameter اختياري `time` جديد.
- حفظ الرحلة كـ draft بعد كل event (`LocalTripStore.saveTrip`، `status: 'ACTIVE'`).

**4. ربط الشاشات** (Calibration، و Countdown، والمراقبة، والتنبيهات). اتفقوا الأول مع تيم الفلاتر: إحنا نعمل PR، ولا هما يربطوا؟
- الـ Calibration: الإطار أحمر أو أخضر، والـ hints، والعد يمشي بس والسواق في الوضع الصح، وحفظ الـ profile (`DriverProfileStore`). ولو قفلت التطبيق وفتحته، ما يطلبش Calibration تاني.

**5. الترجمة:** كل نص جديد في `lib/l10n/ar.dart`، و `flutter test` في التطبيق (بما فيه `l10n_test.dart`) PASS.

### آخر Phase 2 (من TEAM_SPLIT)
- الأول: كشف الموبايل شغال، و `CameraFrameSource`، و **15 FPS أو أكتر مع الموديلين**، و 10 دقايق من غير crash.
- التاني: `FakeFrameSource`، و `GuardBrain` واختباراته، والإنذار لوحده، والـ events في الملخص، والـ Calibration بأرقام وهمية، وفيديو لكل سيناريو.
