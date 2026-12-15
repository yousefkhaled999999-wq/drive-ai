# Drive Guard: تقسيم الشغل على شخصين

الخطة التقنية الكاملة موجودة في [ON_DEVICE_ENGINE.md](ON_DEVICE_ENGINE.md). الملف ده بيقول **مين يعمل إيه، وإمتى، ولازم يسلّم إيه**.

## الفكرة

التطبيق بيعمل حاجتين بس:

```
الكاميرا  ──►  [1] يشوف  ──►  [2] يفهم ويتصرف  ──►  الشاشة والصوت
              FrameSource      GuardBrain
              FrameResult  ──►             ──►  GuardState
```

| | الشخص الأول: **"يشوف"** | الشخص التاني: **"يفهم ويتصرف"** |
|---|---|---|
| شغله | ياخد الصورة من الكاميرا، ويطلّع منها **أرقام** (`FrameResult`): نقط الوش (468 نقطة)، ونسبة إن فيه موبايل في الصورة | ياخد الأرقام دي ويقرر (`GuardState`): نعسان؟ ماسك موبايل؟ وبعدها يشغّل الإنذار ويفتح شاشة التنبيه |
| بيشتغل على | الكاميرا والموديلات (`.tflite`) | كود Python (`step6` و`step7`) بعد ما يتنقل لـ Dart، والشاشات الموجودة |
| ملفاته (في `packages/ai_engine/lib/src/`) | `camera_frames.dart`، `face_landmarker.dart`، `phone_detector.dart`، `guard_worker.dart`، `camera_frame_source.dart` (`CameraFrameSource`)، شاشة الـ debug | `guard_config.dart`، `measurements.dart`، `head_pose.dart`، `sustained_timer.dart`، `calibrator.dart`، `drowsiness.dart`، `phone_logic.dart`، `driver_profile.dart`، **`guard_brain.dart`** (`GuardBrain`)، `fake_frame_source.dart` (`FakeFrameSource`)، والاختبارات. وبرا الـ package: `lib/services/ai_bridge.dart` والربط بالشاشات (بالتنسيق مع تيم الفلاتر) |

**قاعدة:** محدش يعدّل في ملف بتاع التاني من غير ما يقوله.

### مكان الشغل: package اسمه `ai_engine` جوه ريبو تيم الفلاتر

إحنا شغالين **في نفس ريبو الفلاتر اللي تيم الفلاتر شغال عليه**، بس كل شغل الـ AI في فولدر لوحده:

```
drive_guard_ai/                 ← ريبو تيم الفلاتر
 ├─ lib/                        ← بتاع تيم الفلاتر (الشاشات والـ services)
 ├─ packages/
 │   └─ ai_engine/              ← بتاعنا: كل شغل الـ AI هنا
 │       ├─ lib/ai_engine.dart     الملف اللي التطبيق بيعمله import
 │       ├─ lib/src/               الكود (الملفات اللي في الجدول فوق)
 │       ├─ assets/models/         الـ .tflite
 │       ├─ test/                  اختباراتنا
 │       ├─ tool/export_golden.py
 │       └─ pubspec.yaml           tflite_flutter بيتحط هنا، مش في pubspec بتاع التطبيق
 └─ pubspec.yaml                ← سطر واحد بس بيتضاف:  ai_engine: { path: packages/ai_engine }
```

- **ليه مش ريبو لوحدنا؟** شغلنا في الآخر لازم يدخل جوه شاشاتهم. لو كل فريق في ريبو، يوم الدمج هيبقى فيه conflicts كتير.
- **ليه مش في `lib/` بتاعهم على طول؟** عشان يبان مين مسؤول عن إيه، وعشان نختبر شغلنا لوحده: `cd packages/ai_engine && flutter test`.
- **الـ package مش بيعمل import لأي حاجة من التطبيق.** التطبيق هو اللي بيعمل `import 'package:ai_engine/ai_engine.dart';`.

### مين بيعمل إيه في التشغيل

```
CameraFrameSource (الأول)  ─┐
                            ├─ implements FrameSource ──► GuardBrain (التاني) ──► Stream<GuardState> ──► الشاشات
FakeFrameSource  (التاني)  ─┘                               │                          │
                                                             │                          └─► ai_bridge.dart (في التطبيق)
                                                             │                                → AlarmSound + الاهتزاز
                                                             └─► Stream<GuardEvent> ──► ai_bridge.dart
                                                                                         → TripTimerController.recordEvent
                                                                                         → LocalTripStore.saveTrip (موجودين بالفعل)
```

- **`FrameSource`:** الـ interface اللي الحقيقي والوهمي الاتنين بيطبّقوه. ده اللي بيخلي التبديل في Phase 3 سطر واحد.
- **`GuardBrain`:** بياخد أي `FrameSource`، وبيشغّل عليه `DrowsinessDetector` و `PhoneLogic`، وبيطلّع `Stream<GuardState>` (وفيه `shouldBeep`). وهو كمان اللي بيحفظ الـ events. الشاشات بتكلّم `GuardBrain` بس، ومش بتعرف الـ `FrameSource` اللي وراه حقيقي ولا وهمي.
- **`ai_bridge.dart`:** ملف صغير في التطبيق نفسه، بيوصّل `GuardBrain` بحاجات التطبيق اللي الـ package ميعرفهاش: بيشغّل `AlarmSound` والاهتزاز، وبيسجّل الـ events بـ `TripTimerController.recordEvent`، وبيحفظ الرحلة بـ `LocalTripStore`. التلاتة دول **موجودين في التطبيق بالفعل**، فمش هنعمل مخزن events جديد.

### قواعد ريبو الفلاتر (من `HANDOFF.md`)
- **أي نص بيظهر للمستخدم** بيتكتب `tr('English text')`، وترجمته بتتضاف في `lib/l10n/ar.dart`. والاختبار `test/l10n_test.dart` بيفشل لو نص ناقصه ترجمة. ده بيشمل الـ hints بتاعة الـ Calibration (`Move closer` و `Raise your head` ...).
- **الاتجاه من اليمين للشمال:** `AlignmentDirectional` و `EdgeInsetsDirectional` بدل left/right.
- قبل أي PR: `flutter test` و `flutter analyze lib test` في التطبيق لازم يعدّوا.

---

## Phase 0: الاتفاق (يوم واحد، مع بعض)

بيتعمل **مع بعض** في نفس القعدة.

| المهمة | التفاصيل |
|---|---|
| الريبو | [github.com/goudamahmoud584-afk/Drive_Guard_AI_Flutter_Complete_Project-v2](https://github.com/goudamahmoud584-afk/Drive_Guard_AI_Flutter_Complete_Project-v2). اتأكدنا يوم 13 ديسمبر إن فولدر `drive_guard_flutter_fixed` اللي على اللابتوب **مطابق لـ `main`** (الفرق الوحيد نهايات السطور، وفولدر `docs/`). بس الفولدر ده **مش متوصّل بـ git**، فمحدش يشتغل فيه تاني. كل واحد يعمل `git clone` للريبو ويشتغل من النسخة دي |
| الاتفاق مع تيم الفلاتر | (1) `packages/ai_engine/` بتاعنا و `lib/` بتاعهم. (2) الملفات المشتركة: `pubspec.yaml` (سطر الـ package بس)، و `lib/services/ai_bridge.dart` (جديد)، و `TripTimerController.recordEvent` (parameter `time` اختياري)، والسطر اللي بيسجّل event في `_FullScreenAlert` (بيتشال في Phase 3)، والشاشات اللي هتتربط (Calibration، و Countdown، والمراقبة، والتنبيهات، والملخص). نتفق مين هيعدّل فيهم وإمتى، يا إما الشخص التاني ويبعت PR هم يراجعوه، يا إما هم يربطوا. (3) موديل واحد بس للموبايل في الريبو (`efficientdet_lite0.tflite`، 14 MB) عشان حجم الريبو |
| git | من `main` بعد ما الـ PR يدخل: branch اسمه `ai/eyes` للأول، و `ai/brain` للتاني. كل حاجة بتدخل `main` بـ pull request |
| الـ package | `flutter create --template=package packages/ai_engine`، وسطر `ai_engine: { path: packages/ai_engine }` في `pubspec.yaml` بتاع التطبيق |
| شكل الأرقام اللي بتتنقل من الأول للتاني | ملف `packages/ai_engine/lib/src/frame_result.dart` (تحت) |
| الـ interface المشترك بين الحقيقي والوهمي | ملف `packages/ai_engine/lib/src/frame_source.dart` (تحت) |
| شكل اللي الشاشات بتسمعه | ملف `packages/ai_engine/lib/src/guard_state.dart` (`GuardState` و `GuardLevel` و `GuardEvent`)، زي الجزء 8 في الخطة |
| الموبايل اللي هتجربوا عليه | موبايل Android واحد على الأقل، و USB debugging شغال |

### أوامر Phase 0 بالترتيب

**1. Clone ورفع الوثايق** (واحد بس يعملها):
```bash
git clone https://github.com/goudamahmoud584-afk/Drive_Guard_AI_Flutter_Complete_Project-v2.git
cd Drive_Guard_AI_Flutter_Complete_Project-v2
git checkout -b ai/docs
# انسخوا فولدر docs/ من drive_guard_flutter_fixed لهنا
git add docs
git commit -m "Add AI engine plan and team split"
git push -u origin ai/docs
# افتحوا Pull Request من ai/docs لـ main على GitHub، وتيم الفلاتر يراجعه
```

**2. بعد ما الـ PR يدخل: الـ package والـ 3 ملفات المتفق عليهم** (الاتنين قاعدين مع بعض):
```bash
git checkout main && git pull
git checkout -b ai/setup
flutter create --template=package packages/ai_engine
# في pubspec.yaml بتاع التطبيق، تحت dependencies:
#   ai_engine:
#     path: packages/ai_engine
# اكتبوا frame_result.dart و frame_source.dart و guard_state.dart في packages/ai_engine/lib/src/
# وصدّروهم من packages/ai_engine/lib/ai_engine.dart
flutter pub get
flutter analyze lib test packages/ai_engine
flutter test
git add packages/ai_engine pubspec.yaml pubspec.lock
git commit -m "Add ai_engine package with shared interfaces"
git push -u origin ai/setup
# Pull Request من ai/setup لـ main
```

**3. بعد ما `ai/setup` يدخل: كل واحد ياخد الـ branch بتاعه:**
```bash
git checkout main && git pull
git checkout -b ai/eyes     # الشخص الأول
git checkout -b ai/brain    # الشخص التاني
```

```dart
// packages/ai_engine/lib/src/frame_result.dart
class FrameResult {
  final double t;                    // الوقت بالثواني
  final int width, height;           // مقاس الصورة بعد ما اتلفت للوضع الطولي
  final List<Offset>? landmarks;     // 468 نقطة بالـ pixels، أو null لو مفيش وش
  final double? phoneScore;          // من 0 لـ 1، أو null لو موديل الموبايل مشتغلش في الـ frame دي
  final Rect? phoneBox;              // مكان الموبايل في الصورة (لو موجود)
}
```

```dart
// packages/ai_engine/lib/src/frame_source.dart
abstract class FrameSource {
  CameraController? get controller;   // للـ CameraPreview. null في FakeFrameSource
  Stream<FrameResult> get frames;
  Future<void> start();
  Future<void> stop();
}
```

### يتسلّم في آخر Phase 0
| مين | يسلّم إيه | نتأكد إزاي |
|---|---|---|
| الاتنين | كل واحد عنده clone من الريبو، والوثايق (`docs/`) دخلت `main` بـ PR | `git status` في الـ clone شغال، و `docs/ON_DEVICE_ENGINE.md` و `docs/TEAM_SPLIT.md` موجودين على GitHub |
| الاتنين | اتفاق مكتوب مع تيم الفلاتر (مين بيعدّل في الملفات المشتركة) | رسالة في جروب الفريق، أو issue على GitHub، والكل موافق عليها |
| الاتنين | `packages/ai_engine/` موجود ومتوصّل بالتطبيق | `flutter pub get` في التطبيق بيشتغل، والتطبيق بيعمل `import 'package:ai_engine/ai_engine.dart'` من غير errors |
| الاتنين | الـ branches `ai/eyes` و `ai/brain` | `git branch -a` فيه الاتنين |
| الاتنين | `frame_result.dart` و `frame_source.dart` و `guard_state.dart` في `main` | الـ 3 ملفات موجودين و `flutter analyze` من غير errors |

بعد Phase 0، **الـ 3 ملفات دول ممنوع يتغيروا** غير لو الاتنين اتفقوا.

---

## Phase 1: كل واحد يبني الأساس بتاعه (أسبوع)

كل واحد شغال **لوحده**، ومحدش مستني التاني.

### الشخص الأول: الكاميرا وموديل الوش

**أول يومين: اختبار السرعة.** قبل أي حاجة تانية، يشغّل **الموديلين** (الوش والموبايل) على الموبايل الحقيقي ويقيس الوقت بس، حتى لو الكود مش نضيف ومفيش أي UI:
- بياخد صورة من الكاميرا، ويشغّل عليها `face_landmark.tflite` و `efficientdet_lite0.tflite`، ويطبع الوقت (ms) لكل واحد.
- **لو الوش لوحده أقل من 15 FPS، أو الاتنين مع بعض أبطأ بشكل واضح:** يقرروا مع بعض **دلوقتي**. يا إما يجربوا GPU delegate، يا إما يروحوا لـ Kotlin + MediaPipe native (الجزء 1 في الخطة). ميستنوش لآخر Phase 2.

**باقي الأسبوع:**
- يشغّل الكاميرا الأمامية جوه التطبيق، ويستقبل الصور (`startImageStream`).
- يحوّل الصورة (YUV → RGB، ويلفها للوضع الطولي، ويعمل mirror).
- يشغّل موديل الوش (`face_detection_short_range.tflite` و `face_landmark.tflite`)، ويطلّع الـ 468 نقطة.
- يعمل **شاشة debug** بترسم النقط على الوش، وبتعرض FPS.
- يعرض **EAR مؤقت** على شاشة الـ debug عشان يتأكد إن نقط العين مظبوطة. ده حساب مؤقت مكانه شاشة الـ debug بس، لأن الحساب الحقيقي عند التاني في `measurements.dart`. **بيتمسح في Phase 3.**

### الشخص التاني: نقل منطق Python
- ينقل الإعدادات، والـ EAR والـ MAR، والـ `SustainedTimer`، والـ `Calibrator`، والـ `DrowsinessDetector`، والـ `PhoneDetector` من Python لـ Dart.
- ينقل الـ head pose (`solvePnP`) لـ Dart.
- ينقل الاختبارات (`test_step6.py` و `test_step7.py`) لـ `flutter test` في `packages/ai_engine/test/`.
- يكتب `packages/ai_engine/tool/export_golden.py`: سكريبت Python بيطلّع نتايج كود Python الحقيقي في ملف JSON، عشان نقارن بيها نتايج Dart.

### يتسلّم في آخر Phase 1
| مين | يسلّم إيه | نتأكد إزاي |
|---|---|---|
| الأول | **(بعد يومين)** أرقام السرعة: كام ms لموديل الوش، وكام لموديل الموبايل، على الموبايل الحقيقي، واسم الموبايل | رسالة للتاني فيها الأرقام والقرار: هنكمل بـ `tflite_flutter`، ولا GPU delegate، ولا Kotlin |
| الأول | شاشة debug بترسم الـ 468 نقطة على الوش | يفتح التطبيق على الموبايل: النقط لازقة على العين والبق والأنف، وماشية مع الوش لما يتحرك |
| الأول | رقم الـ FPS | الرقم بيظهر على الشاشة، والمطلوب **15 أو أكتر** |
| الأول | EAR المؤقت معروض على الشاشة | الرقم بيقل بشكل واضح لما يقفل عينه |
| الأول | فيديو قصير (30 ثانية) للشاشة | عشان التاني يشوفه من غير ما يشغّل الكود |
| التاني | كل منطق Step 6 و 7 بـ Dart في `packages/ai_engine/lib/src/` | `flutter analyze` من غير errors |
| التاني | الاختبارات | `cd packages/ai_engine && flutter test` كله **PASS**، وعددهم يكون زي اختبارات Python أو أكتر |
| التاني | نتايج Dart مطابقة لـ Python | اختبار الـ golden **PASS**: نفس الحالة ونفس الـ events لكل frame |
| التاني | head pose | الزوايا من Dart بتفرق عن OpenCV **أقل من 0.5 درجة** |

---

## Phase 2: كل واحد يكمّل الجزء بتاعه (أسبوع)

### الشخص الأول: موديل الموبايل و `CameraFrameSource`
- يشغّل موديل الموبايل (`efficientdet_lite0.tflite`)، ويطلّع score و box.
- ينقل الشغل كله لـ isolate (thread لوحده)، عشان التطبيق ميهنّجش. ولو frame جت والـ isolate لسه مشغول، يسيبها.
- يعمل `CameraFrameSource implements FrameSource`: بيفتح الكاميرا، وبيطلّع `FrameResult` لكل frame.
- يخلي `CameraController` واحد بس في التطبيق كله (`CameraFrameSource.controller`)، وشاشة الرحلة والـ Calibration يعرضوه.

### الشخص التاني: `GuardBrain` والشاشات بأرقام وهمية
- يعمل `FakeFrameSource implements FrameSource`: بيطلّع `FrameResult` وهمية من سيناريوهات مكتوبة، زي "عين مفتوحة 5 ثواني، وبعدين مقفولة 3 ثواني"، أو "موبايل 4 ثواني".
- يعمل **`GuardBrain`**: بياخد `FrameSource`، ولكل `FrameResult` بيحسب EAR و MAR و head pose، ويشغّل `DrowsinessDetector` و `PhoneLogic`، وبيطلّع `Stream<GuardState>`.
- يخلي `GuardBrain` يطلّع كمان `Stream<GuardEvent>`: event واحد لما الحالة تخلص (`EYE_CLOSURE` و `HEAD_NOD` و `YAWN` و `PHONE_USE`)، بنفس شروط Python.
- يعمل **`lib/services/ai_bridge.dart`** في التطبيق. ده بيوصّل `GuardBrain` بحاجات موجودة في التطبيق بالفعل:
  - **الإنذار:** [alarm_sound.dart](../lib/services/alarm_sound.dart) فيه `AlarmSound.play(AlarmKind.drowsy / phone)`، والملفات في `assets/sounds/`، والاهتزاز في `_FullScreenAlert`، و `WakelockPlus.enable()` في [trip_and_monitoring_flow.dart](../lib/screens/trip_and_monitoring_flow.dart). لما `shouldBeep` يبقى true، الصوت والاهتزاز يشتغلوا **لوحدهم** ويتكرروا كل 1.5 ثانية، بدل ما يشتغلوا من زرار.
  - **الـ events:** كل `GuardEvent` يتسجل بـ `TripTimerController.recordEvent(type:, durationSec:, severity:)`. ده نفس المكان اللي الملخص والـ history بيقروا منه. ومحتاج parameter اختياري `time` في `recordEvent` عشان يتبعت وقت بداية الـ event.
  - **الحفظ أثناء الرحلة:** بعد كل event، يحفظ الرحلة كـ draft بـ `LocalTripStore.saveTrip` (`status: 'ACTIVE'` و id ثابت للرحلة). كده لو التطبيق قفل في النص، الـ events متضيعش. ده موجود في التطبيق، بس دلوقتي بيتعمل في آخر الرحلة بس.
  - الملف ده والتعديل في `recordEvent` في `lib/` بتاع تيم الفلاتر، فبيدخلوا بـ PR هم يراجعوه.
- يربط الشاشات بـ `GuardBrain`. الشاشات في `lib/screens/` بتاعة تيم الفلاتر، فالربط بيمشي على اللي اتفقنا عليه معاهم في Phase 0: يا إما هو يعمله ويبعت PR، يا إما يسلّمهم `GuardBrain` و `FakeFrameSource` وهم يربطوا:
  - **Calibration:** الإطار البيضاوي (أحمر أو أخضر)، والـ hints، والعد اللي بيمشي بس والسواق في الوضع الصح، وحفظ الـ profile.
  - **Countdown:** "Face found" بتبقى حقيقية.
  - **المراقبة:** شاشة واحدة بتتغير بين Safe و Warning.
  - **التنبيهات:** شاشة النعاس وشاشة الموبايل بيفتحوا لوحدهم، وبيتقفلوا لما الحالة ترجع عادية.
  - **الملخص:** مش محتاج تعديل. بيقرا من `TripTimerController.events` زي ما هو.

### يتسلّم في آخر Phase 2
| مين | يسلّم إيه | نتأكد إزاي |
|---|---|---|
| الأول | كشف الموبايل | يمسك موبايل قدام الكاميرا: شاشة الـ debug بتعرض score عالي وبترسم box حواليه. ولما يشيله، الـ score بينزل |
| الأول | `CameraFrameSource implements FrameSource` بيطلّع `FrameResult` | شاشة الـ debug بتاخد أرقامها من `CameraFrameSource.frames` نفسه |
| الأول | السرعة مع الموديلين شغالين مع بعض | FPS **15 أو أكتر**، والـ UI مش بيهنّج (الأزرار والأنيميشن ناعمين) |
| الأول | التطبيق بيفضل شغال | 10 دقايق متواصلة من غير crash، والموبايل مش بيسخن جامد |
| التاني | `FakeFrameSource` و 5 سيناريوهات على الأقل | عين مقفولة، وراس واقعة، و 3 تثاؤبات، وموبايل، ووش برا الكاميرا |
| التاني | `GuardBrain` | اختبار بياخد `FakeFrameSource` ويتأكد إن `GuardState` بتطلع صح في كل سيناريو |
| التاني | الإنذار لوحده | في سيناريو "عين مقفولة": الصوت والاهتزاز بيشتغلوا لوحدهم بعد ثانيتين، وبيتكرروا كل 1.5 ثانية، وبيقفوا لما العين تتفتح |
| التاني | `ai_bridge.dart` والـ events | سيناريو فيه عين مقفولة مرتين وموبايل مرة: الملخص بيعرض 3 events بالأنواع والأوقات الصح. ولو قفل التطبيق في النص وفتحه، الرحلة موجودة في الـ history ومعاها الـ events اللي حصلت قبل ما يقفل |
| التاني | الترجمة | كل نص جديد (hints الـ Calibration، ورسايل الحالة) متضاف في `lib/l10n/ar.dart`، و `flutter test` في التطبيق كله **PASS** (بما فيه `l10n_test.dart`) |
| التاني | الـ Calibration بأرقام وهمية | السيناريو بيوصل 100%، والـ profile بيتحفظ. ولو قفلت التطبيق وفتحته، مش بيطلب Calibration تاني |
| التاني | المراقبة والتنبيهات | كل سيناريو بيفتح الشاشة الصح في الوقت الصح: النعاس بعد ثانيتين قفل عين، والموبايل بعد 3 ثواني |
| التاني | ملخص الرحلة | العدد والـ timeline مطابقين للسيناريو |
| التاني | فيديو قصير لكل سيناريو | عشان الأول يشوفه |

---

## Phase 3: التركيب (أسبوع، مع بعض)

| المهمة | مين |
|---|---|
| تبديل `FakeFrameSource` بـ `CameraFrameSource` في المكان اللي بيتعمل فيه `GuardBrain` (سطر واحد، لأن الاتنين `implements FrameSource`) | الاتنين |
| مسح الـ EAR المؤقت من شاشة الـ debug، وتخليها تعرض الـ EAR الحقيقي من `GuardState` | الأول |
| أي مشكلة في النقط، أو الصورة، أو السرعة | الأول |
| أي مشكلة في القرارات، أو الشاشات، أو الأرقام | التاني |
| ضبط الأرقام على الموبايل (الجزء 10 في الخطة): حجم الوش، والـ pitch، والـ MAR، والـ phone threshold | التاني يغيّر الأرقام، والأول يجرب معاه |
| تجربة رحلة كاملة | الاتنين |

### يتسلّم في آخر Phase 3
| مين | يسلّم إيه | نتأكد إزاي |
|---|---|---|
| الاتنين | `FakeFrameSource` مش مستخدم في التطبيق (بيفضل للاختبارات بس) | التطبيق بيشتغل على الكاميرا الحقيقية |
| الأول | مفيش حساب EAR غير اللي في `measurements.dart` | البحث عن `eyeAspectRatio` في `lib/` و `packages/ai_engine/lib/` بيلاقيه في `measurements.dart` بس |
| الاتنين | رحلة كاملة على الموبايل: Calibration، وبعدها رحلة، وبعدها ملخص | يقفل عينه ثانيتين: الإنذار يضرب. يمسك موبايل 3 ثواني: شاشة الموبايل تفتح. وفي الملخص، العدد مظبوط |
| الاتنين | latency الإنذار | أقل من **2000 ms** (بيتعرض في شاشة الـ debug) |
| التاني | الأرقام الجديدة بعد الضبط | متسجلة في `guard_config.dart`، وجنب كل رقم اتغير سبب التغيير |
| الاتنين | `ai/eyes` و `ai/brain` اتدمجوا في `main` بـ pull requests | `main` فيه كل الشغل، واختبارات `packages/ai_engine` واختبارات التطبيق كلها **PASS** |
| الاتنين | APK | ملف `app-release.apk` بيتسطب على موبايل تاني ويشتغل |

---

## Phase 4: بعد ما يشتغل

| المهمة | مين | يتسلّم إيه |
|---|---|---|
| تجربة في عربية حقيقية (بالنهار وبالليل) | الاتنين | ملاحظات مكتوبة: أي إنذار كاذب، وأي حالة نعاس الإنذار مضربش فيها |
| إرسال الـ events للسيرفر (لما الباك إند يعمل الـ endpoint) | التاني | الـ events بتوصل جدول `risk_events`. وهي **4 أنواع بس**: `EYE_CLOSURE` و `HEAD_NOD` و `YAWN` و `PHONE_USE`. PERCLOS بيغيّر الحالة بس، ومش بيتسجل كـ event (زي كود Python) |
| iOS (الجزء 11 في الخطة) | الأول | التطبيق شغال على آيفون بنفس النتايج |
| السرعة على موبايلات ضعيفة (GPU delegate) | الأول | 15 FPS أو أكتر على أضعف موبايل عندكم |

---

## ملخص الجدول

| | الشخص الأول: "يشوف" | الشخص التاني: "يفهم ويتصرف" |
|---|---|---|
| **Phase 0** (يوم) | مع بعض: clone للريبو، ورفع `docs/`، والاتفاق مع تيم الفلاتر، وعمل `packages/ai_engine`، والاتفاق على `frame_result.dart` و `frame_source.dart` و `guard_state.dart` | |
| **Phase 1** (أسبوع) | أول يومين: قياس سرعة الموديلين على الموبايل، والقرار. بعدها الكاميرا وموديل الوش، وشاشة debug فيها النقط | منطق Python بـ Dart، والاختبارات PASS |
| **Phase 2** (أسبوع) | موديل الموبايل، والـ isolate، و `CameraFrameSource` | `FakeFrameSource`، و `GuardBrain`، و `ai_bridge.dart` (الإنذار والـ events)، وكل الشاشات شغالة بأرقام وهمية |
| **Phase 3** (أسبوع) | مع بعض: التبديل للكاميرا الحقيقية، ومسح الـ EAR المؤقت، والضبط، ورحلة كاملة، و APK | |
| **Phase 4** | iOS والسرعة | السيرفر والـ events (4 أنواع) |
