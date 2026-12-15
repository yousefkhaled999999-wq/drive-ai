import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'l10n/tr.dart';
import 'screens/onboarding_and_login_flow.dart';
import 'screens/splash_screen.dart';
import 'screens/trip_and_monitoring_flow.dart';
import 'services/alarm_sound.dart';
import 'services/api_service.dart';
import 'theme/app_colors.dart';
import 'theme/app_text_styles.dart';
import 'theme/motion.dart';

/// Lets code outside the widget tree (the session-expired handler) navigate.
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Monitoring is built for a phone standing upright on the dashboard.
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await AppLanguage.load();
  await AlarmSound.load();
  ApiService.onSessionExpired = _openLoginAfterExpiry;
  runApp(const DriveGuardApp());
}

/// The server refused the saved sign-in: go to Login. Never during a trip,
/// so a driver isn't pulled out of live monitoring; the first server call
/// after the trip comes back here.
bool _openLoginAfterExpiry() {
  final navigator = navigatorKey.currentState;
  if (navigator == null || TripTimerController.isRunning) return false;
  navigator.pushAndRemoveUntil(
    fadeRoute(const LoginScreen(notice: ApiService.sessionExpiredMessage)),
    (route) => false,
  );
  return true;
}

class DriveGuardApp extends StatefulWidget {
  const DriveGuardApp({super.key});

  @override
  State<DriveGuardApp> createState() => _DriveGuardAppState();
}

class _DriveGuardAppState extends State<DriveGuardApp> {
  @override
  void initState() {
    super.initState();
    AppLanguage.code.addListener(_onLanguageChanged);
  }

  @override
  void dispose() {
    AppLanguage.code.removeListener(_onLanguageChanged);
    super.dispose();
  }

  /// Texts come from `tr`, which no widget listens to, so every widget is
  /// rebuilt. Screens and their state (an open trip, typed text) stay.
  void _onLanguageChanged() {
    setState(() {});
    void rebuild(Element element) {
      element.markNeedsBuild();
      element.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Drive Guard',
      navigatorKey: navigatorKey,
      // Arabic also switches the whole layout to right-to-left.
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
      home: const SplashScreen(),
    );
  }
}
