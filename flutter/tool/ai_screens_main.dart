// The real app, opened straight on the dashboard (no sign-in), with the AI
// engine on FakeFrameSource. For trying the AI screens when the server is
// not reachable. Not part of the app. Run from the APP folder:
//   flutter run -t tool/ai_screens_main.dart --dart-define=AI_SOURCE=fake
import 'package:drive_guard_ai/l10n/tr.dart';
import 'package:drive_guard_ai/screens/main_dashboard_and_tabs.dart';
import 'package:drive_guard_ai/services/alarm_sound.dart';
import 'package:drive_guard_ai/theme/app_colors.dart';
import 'package:drive_guard_ai/theme/app_text_styles.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await AppLanguage.load();
  await AlarmSound.load();
  runApp(ValueListenableBuilder<String>(
    valueListenable: AppLanguage.code,
    builder: (context, lang, child) => MaterialApp(
      title: 'Drive Guard (AI test)',
      locale: AppLanguage.locale,
      supportedLocales: const [Locale('en'), Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: AppColorsDark.bgCanvas,
        fontFamily: AppTextStyles.fontFamily,
        fontFamilyFallback: AppTextStyles.fontFamilyFallback,
        colorScheme: const ColorScheme.dark(
          primary: AppColorsDark.accentDefault,
          secondary: AppColorsDark.safeDefault,
          surface: AppColorsDark.bgSurface,
          error: AppColorsDark.dangerDefault,
        ),
      ),
      home: const MainDashboardShell(),
    ),
  ));
}
