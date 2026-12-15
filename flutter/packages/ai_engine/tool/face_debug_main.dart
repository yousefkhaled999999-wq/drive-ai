// Opens only the face debug screen (the speed test), without the rest of the app.
// Run on a phone, from the APP folder (it uses the app's Android settings):
//   flutter run -t packages/ai_engine/tool/face_debug_main.dart
import 'package:ai_engine/ai_engine.dart';
import 'package:flutter/widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(WidgetsApp(
    color: const Color(0xFF000000),
    debugShowCheckedModeBanner: false,
    builder: (context, _) => const FaceDebugScreen(),
  ));
}
