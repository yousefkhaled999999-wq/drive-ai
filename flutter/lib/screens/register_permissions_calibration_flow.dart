import 'dart:async';
import 'package:ai_engine/ai_engine.dart' show CalibrationStatus;
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/ai_session.dart';
import '../services/api_service.dart';
import '../services/local_prefs.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../theme/motion.dart';
import 'main_dashboard_and_tabs.dart';
import 'onboarding_and_login_flow.dart';
import '../l10n/tr.dart';
import '../widgets/flip_in_rtl.dart';

// 05 Register Screen
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();
  final TextEditingController _inviteController = TextEditingController();
  bool _agreedToTerms = false;
  SubmitState _submit = SubmitState.idle;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    _inviteController.dispose();
    super.dispose();
  }

  Future<void> _submitRegistration() async {
    if (!_agreedToTerms || _submit != SubmitState.idle) return;
    final isFormValid = _formKey.currentState?.validate() ?? false;
    if (!isFormValid) return;

    setState(() => _submit = SubmitState.loading);
    try {
      // A code from the company's dashboard joins that company. Without one,
      // this is a private driver with no company.
      final inviteCode = _inviteController.text.trim();
      final user = await withMinSpin(
        inviteCode.isEmpty
            ? ApiService.register(
                name: _nameController.text,
                email: _emailController.text,
                password: _passwordController.text,
              )
            : ApiService.acceptInvite(
                code: inviteCode,
                email: _emailController.text,
                password: _passwordController.text,
              ),
      );
      final next = await screenAfterSignIn(user);
      if (!mounted) return;
      setState(() => _submit = SubmitState.success);
      HapticFeedback.mediumImpact();
      await Future.delayed(ms(600));
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(fadeRoute(next), (_) => false);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _submit = SubmitState.idle);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: AppColorsDark.dangerSolid,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Fields rise one after another: 220 ms + i x 70 ms.
    Widget field(int i, Widget child) =>
        Entrance(delay: ms(220 + 70 * i), child: child);

    return Scaffold(
      backgroundColor: AppColorsDark.bgCanvas,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.spaceLg),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: AppSpacing.spaceMd),
                GestureDetector(
                  onTap: () {
                    if (Navigator.of(context).canPop()) {
                      Navigator.of(context).pop();
                    } else {
                      Navigator.of(context).pushReplacement(
                        fadeRoute(const OnboardingFlowScreen()),
                      );
                    }
                  },
                  child: FlipInRtl(child: SvgPicture.asset(
                    'assets/icons/ic_chevron_left.svg',
                    width: 22,
                    height: 22,
                    colorFilter: const ColorFilter.mode(
                      AppColorsDark.textPrimary,
                      BlendMode.srcIn,
                    ),
                  )),
                ),
                const SizedBox(height: AppSpacing.spaceLg),
                Entrance(
                  delay: ms(80),
                  child: Text(tr('Create account'), style: AppTextStyles.headingH1),
                ),
                const SizedBox(height: AppSpacing.spaceXs),
                Entrance(
                  delay: ms(150),
                  child: GestureDetector(
                    onTap: () => Navigator.of(context).pushReplacement(
                      fadeRoute(const LoginScreen()),
                    ),
                    child: RichText(
                      text: TextSpan(
                        style: AppTextStyles.bodySmall,
                        children: [
                          TextSpan(text: tr('Already have an account? ')),
                          TextSpan(
                            text: tr('Sign in'),
                            style: TextStyle(
                              color: AppColorsDark.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.spaceLg),
                field(
                  0,
                  _LabeledField(
                    label: tr('Full name'),
                    controller: _nameController,
                    iconAsset: 'assets/icons/ic_user.svg',
                    validator: (value) {
                      // The invite already carries the name.
                      if (_inviteController.text.trim().isNotEmpty) return null;
                      if (value == null || value.trim().isEmpty) {
                        return tr('Please enter your full name');
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(height: AppSpacing.spaceMd),
                field(
                  1,
                  _LabeledField(
                    label: tr('Email'),
                    controller: _emailController,
                    iconAsset: 'assets/icons/ic_mail.svg',
                    keyboardType: TextInputType.emailAddress,
                    validator: (value) {
                      final text = value?.trim() ?? '';
                      if (text.isEmpty) {
                        return tr('Please enter your email');
                      }
                      if (!text.contains('@') || !text.contains('.')) {
                        return tr('Enter a valid email address');
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(height: AppSpacing.spaceMd),
                field(
                  2,
                  _LabeledField(
                    label: tr('Password'),
                    controller: _passwordController,
                    iconAsset: 'assets/icons/ic_lock.svg',
                    obscureText: true,
                    validator: (value) {
                      final text = value ?? '';
                      if (text.trim().isEmpty) {
                        return tr('Please enter your password');
                      }
                      // Same rule as the backend (min_length=8).
                      if (text.length < 8) {
                        return tr('Password must be at least 8 characters');
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(height: AppSpacing.spaceMd),
                field(
                  3,
                  _LabeledField(
                    label: tr('Confirm password'),
                    controller: _confirmController,
                    iconAsset: 'assets/icons/ic_lock.svg',
                    obscureText: true,
                    validator: (value) {
                      if ((value ?? '').isEmpty) {
                        return tr('Please confirm your password');
                      }
                      if (value != _passwordController.text) {
                        return tr('Passwords do not match');
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(height: AppSpacing.spaceMd),
                field(
                  3,
                  _LabeledField(
                    label: tr('Invite code (optional)'),
                    controller: _inviteController,
                    iconAsset: 'assets/icons/ic_users.svg',
                  ),
                ),
                const SizedBox(height: AppSpacing.spaceMd),
                field(
                  4,
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _agreedToTerms = !_agreedToTerms),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _AnimatedCheckbox(value: _agreedToTerms),
                        const SizedBox(width: AppSpacing.spaceSm),
                        Expanded(
                          child: Text(
                            tr('I agree to the Terms and Privacy Policy. Only trip summaries are shared, never video.'),
                            style: AppTextStyles.caption,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.spaceLg),
                field(
                  5,
                  PressScale(
                    child: SizedBox(
                      height: AppSizes.tapMin + 4,
                      width: double.infinity,
                      child: TweenAnimationBuilder<Color?>(
                        // Disabled #525252 -> white once the box is checked.
                        tween: ColorTween(
                          end: _agreedToTerms
                              ? AppColorsDark.accentDefault
                              : const Color(0xFF525252),
                        ),
                        duration: ms(300),
                        builder: (context, color, _) => ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: color,
                            disabledBackgroundColor: color,
                            foregroundColor: AppColorsDark.textOnAccent,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppRadius.md),
                            ),
                            elevation: 0,
                          ),
                          onPressed: _agreedToTerms && _submit == SubmitState.idle
                              ? _submitRegistration
                              : null,
                          child: SubmitButtonContent(
                            state: _submit,
                            color: AppColorsDark.textOnAccent,
                            label: Text(
                              tr('Create account'),
                              style: AppTextStyles.bodyStrong.copyWith(
                                color: AppColorsDark.textOnAccent,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.spaceLg),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The box fills white and the check draws itself (300 ms).
/// It scales to 0.88 while pressed.
class _AnimatedCheckbox extends StatelessWidget {
  const _AnimatedCheckbox({required this.value});

  final bool value;

  @override
  Widget build(BuildContext context) {
    return PressScale(
      pressedScale: 0.88,
      child: AnimatedContainer(
        duration: ms(300),
        curve: Motion.easeOutSoft,
        width: 20,
        height: 20,
        decoration: BoxDecoration(
          color: value ? AppColorsDark.accentDefault : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.sm - 2),
          border: Border.all(
            color: value ? AppColorsDark.accentDefault : AppColorsDark.borderStrong,
            width: 1.5,
          ),
        ),
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: value ? 1 : 0),
          duration: ms(300),
          curve: Motion.easeOutSoft,
          builder: (context, t, _) => CustomPaint(
            painter: CheckPainter(progress: t, color: AppColorsDark.textOnAccent),
          ),
        ),
      ),
    );
  }
}

/// A check mark that draws itself as [progress] goes 0 -> 1.
class CheckPainter extends CustomPainter {
  CheckPainter({required this.progress, required this.color, this.strokeWidth = 2});

  final double progress;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final path = Path()
      ..moveTo(size.width * 0.22, size.height * 0.52)
      ..lineTo(size.width * 0.42, size.height * 0.72)
      ..lineTo(size.width * 0.78, size.height * 0.30);
    final metric = path.computeMetrics().first;
    final partial = metric.extractPath(0, metric.length * progress);
    canvas.drawPath(
      partial,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant CheckPainter old) =>
      old.progress != progress || old.color != color;
}

class _LabeledField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final String iconAsset;
  final bool obscureText;
  final TextInputType? keyboardType;
  final String? Function(String?)? validator;

  const _LabeledField({
    required this.label,
    required this.controller,
    required this.iconAsset,
    this.obscureText = false,
    this.keyboardType,
    this.validator,
  });
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTextStyles.labelDefault),
        const SizedBox(height: AppSpacing.spaceXs),
        TextFormField(
          controller: controller,
          obscureText: obscureText,
          keyboardType: keyboardType,
          validator: validator,
          style: AppTextStyles.bodySmall.copyWith(
            color: AppColorsDark.textPrimary,
          ),
          decoration: appInputDecoration(
            prefixIconAsset: iconAsset,
            fillColor: AppColorsDark.bgSurface,
          ),
        ),
      ],
    );
  }
}

// 06 Permissions Screen
class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key});

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen>
    with WidgetsBindingObserver {
  bool _cameraAllowed = false;
  bool _locationAllowed = false;
  bool _isRequesting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkAndRequestInitialPermissions();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshPermissionStatuses();
    }
  }

  Future<void> _refreshPermissionStatuses() async {
    final camStatus = await Permission.camera.status;
    final locStatus = await Permission.locationWhenInUse.status;

    if (!mounted) return;
    setState(() {
      _cameraAllowed = camStatus.isGranted;
      _locationAllowed = locStatus.isGranted;
    });
  }

  Future<void> _checkAndRequestInitialPermissions() async {
    await _refreshPermissionStatuses();

    if (!_cameraAllowed && mounted) {
      final camResult = await Permission.camera.request();
      if (!mounted) return;
      setState(() {
        _cameraAllowed = camResult.isGranted;
      });
    }
  }

  Future<void> _requestCameraPermission() async {
    if (_isRequesting) return;
    setState(() => _isRequesting = true);

    try {
      var status = await Permission.camera.status;
      if (!status.isGranted) {
        status = await Permission.camera.request();
      }

      if (!mounted) return;
      if (status.isPermanentlyDenied) {
        setState(() => _cameraAllowed = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('Camera permission is permanently denied. Enable it in Settings.'),
            ),
            action: SnackBarAction(
              label: tr('Settings'),
              onPressed: openAppSettings,
            ),
          ),
        );
      } else {
        setState(() => _cameraAllowed = status.isGranted);
      }
    } finally {
      if (mounted) {
        setState(() => _isRequesting = false);
      }
    }
  }

  Future<void> _requestLocationPermission() async {
    if (_isRequesting) return;
    setState(() => _isRequesting = true);

    try {
      var status = await Permission.locationWhenInUse.status;
      if (!status.isGranted) {
        status = await Permission.locationWhenInUse.request();
      }

      if (!mounted) return;

      if (status.isGranted) {
        setState(() => _locationAllowed = true);
      } else if (status.isPermanentlyDenied) {
        setState(() => _locationAllowed = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('Location permission is permanently denied. Please enable it in App Settings.'),
            ),
            action: SnackBarAction(
              label: tr('Settings'),
              onPressed: openAppSettings,
            ),
          ),
        );
      } else {
        setState(() => _locationAllowed = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('Location permission is required to continue.')),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isRequesting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool canContinue = _cameraAllowed && _locationAllowed;

    return Scaffold(
      backgroundColor: AppColorsDark.bgCanvas,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.spaceLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: AppSpacing.spaceXl),
              Entrance(
                delay: ms(100),
                child: Text(
                  tr('Two permissions to keep you safe'),
                  style: AppTextStyles.headingH1,
                ),
              ),
              const SizedBox(height: AppSpacing.spaceXs),
              Entrance(
                delay: ms(180),
                child: Text(
                  tr('We ask once. You can change this later in Settings.'),
                  style: AppTextStyles.bodySmall,
                ),
              ),
              const SizedBox(height: AppSpacing.spaceXl),
              Entrance(
                delay: ms(280),
                child: AnimatedContainer(
                duration: ms(500),
                curve: Motion.easeOutSoft,
                padding: const EdgeInsets.all(AppSpacing.spaceMd),
                decoration: BoxDecoration(
                  color: AppColorsDark.bgSurface,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  border: Border.all(
                    color: _cameraAllowed
                        ? AppColorsDark.safeSolid
                        : AppColorsDark.borderDefault,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SvgPicture.asset(
                      'assets/icons/ic_camera.svg',
                      width: 20,
                      height: 20,
                      colorFilter: const ColorFilter.mode(
                        AppColorsDark.textSecondary,
                        BlendMode.srcIn,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.spaceSm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('Camera'), style: AppTextStyles.bodyStrong),
                          const SizedBox(height: 4),
                          Text(
                            tr('Watches your eyes and head to spot drowsiness and phone use. Video stays on this phone.'),
                            style: AppTextStyles.caption,
                          ),
                          const SizedBox(height: AppSpacing.spaceSm),
                          PopOnChange(
                            value: _cameraAllowed,
                            delay: ms(700),
                            child: GestureDetector(
                            onTap: _cameraAllowed ? null : _requestCameraPermission,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: _cameraAllowed
                                    ? AppColorsDark.safeSubtle
                                    : AppColorsDark.warningSubtle,
                                borderRadius:
                                    BorderRadius.circular(AppRadius.full),
                                border: Border.all(
                                  color: _cameraAllowed
                                      ? AppColorsDark.safeSolid
                                      : AppColorsDark.warningSolid,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _cameraAllowed ? tr('Allowed') : tr('Allow camera'),
                                    style: AppTextStyles.caption.copyWith(
                                      color: _cameraAllowed
                                          ? AppColorsDark.safeDefault
                                          : AppColorsDark.warningDefault,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  SvgPicture.asset(
                                    _cameraAllowed
                                        ? 'assets/icons/ic_check_circle.svg'
                                        : 'assets/icons/ic_alert_triangle.svg',
                                    width: 12,
                                    height: 12,
                                    colorFilter: ColorFilter.mode(
                                      _cameraAllowed
                                          ? AppColorsDark.safeDefault
                                          : AppColorsDark.warningDefault,
                                      BlendMode.srcIn,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              ),
              const SizedBox(height: AppSpacing.spaceMd),
              Entrance(
                delay: ms(360),
                child: AnimatedContainer(
                duration: ms(500),
                curve: Motion.easeOutSoft,
                padding: const EdgeInsets.all(AppSpacing.spaceMd),
                decoration: BoxDecoration(
                  color: AppColorsDark.bgSurface,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  border: Border.all(
                    color: _locationAllowed
                        ? AppColorsDark.safeSolid
                        : AppColorsDark.borderDefault,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SvgPicture.asset(
                      'assets/icons/ic_map_pin.svg',
                      width: 20,
                      height: 20,
                      colorFilter: const ColorFilter.mode(
                        AppColorsDark.textSecondary,
                        BlendMode.srcIn,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.spaceSm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('Location (GPS)'),
                            style: AppTextStyles.bodyStrong,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            tr('Records your route so your trip summary shows where each alert happened.'),
                            style: AppTextStyles.caption,
                          ),
                          const SizedBox(height: AppSpacing.spaceSm),
                          PopOnChange(
                            value: _locationAllowed,
                            child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: _locationAllowed
                                  ? AppColorsDark.safeSubtle
                                  : AppColorsDark.warningSubtle,
                              borderRadius:
                                  BorderRadius.circular(AppRadius.full),
                              border: Border.all(
                                color: _locationAllowed
                                    ? AppColorsDark.safeSolid
                                    : AppColorsDark.warningSolid,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _locationAllowed ? tr('Allowed') : tr('Required'),
                                  style: AppTextStyles.caption.copyWith(
                                    color: _locationAllowed
                                        ? AppColorsDark.safeDefault
                                        : AppColorsDark.warningDefault,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                SvgPicture.asset(
                                  _locationAllowed
                                      ? 'assets/icons/ic_check_circle.svg'
                                      : 'assets/icons/ic_alert_triangle.svg',
                                  width: 12,
                                  height: 12,
                                  colorFilter: ColorFilter.mode(
                                    _locationAllowed
                                        ? AppColorsDark.safeDefault
                                        : AppColorsDark.warningDefault,
                                    BlendMode.srcIn,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              ),
              // "Allow location" collapses once location is allowed (450 ms).
              AnimatedSize(
                duration: ms(450),
                curve: Motion.easeOutSoft,
                child: _locationAllowed
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                padding: const EdgeInsets.only(top: AppSpacing.spaceMd),
                child: PressScale(
                child: GestureDetector(
                onTap: _requestLocationPermission,
                child: Container(
                  height: AppSizes.tapMin,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: AppColorsDark.bgRaised,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: AppColorsDark.borderDefault),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SvgPicture.asset(
                        'assets/icons/ic_map_pin.svg',
                        width: 16,
                        height: 16,
                        colorFilter: const ColorFilter.mode(
                          AppColorsDark.textPrimary,
                          BlendMode.srcIn,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.spaceXs),
                      Text(
                        _isRequesting ? tr('Requesting...') : tr('Allow location'),
                        style: AppTextStyles.labelDefault,
                      ),
                    ],
                  ),
                ),
              ),
              ),
              ),
              ),
              const SizedBox(height: AppSpacing.spaceMd),
              Row(
                children: [
                  SvgPicture.asset(
                    'assets/icons/ic_lock.svg',
                    width: 13,
                    height: 13,
                    colorFilter: const ColorFilter.mode(
                      AppColorsDark.safeDefault,
                      BlendMode.srcIn,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    tr('Video never leaves this phone.'),
                    style: AppTextStyles.caption,
                  ),
                ],
              ),
              const Spacer(),
              AnimatedContainer(
                duration: ms(400),
                curve: Motion.easeOutSoft,
                height: AppSizes.tapMin + 4,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: canContinue
                      ? AppColorsDark.accentDefault
                      : AppColorsDark.bgRaised,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    foregroundColor: canContinue
                        ? AppColorsDark.textOnAccent
                        : AppColorsDark.textSecondary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    elevation: 0,
                  ),
                  onPressed: () async {
                    if (!_cameraAllowed) {
                      await _requestCameraPermission();
                      if (!_cameraAllowed) return;
                    }

                    if (!_locationAllowed) {
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            tr('Please enable location first to continue.'),
                          ),
                        ),
                      );
                      return;
                    }

                    if (!context.mounted) return;
                    Navigator.of(context).push(
                      slideRoute(const CalibrationScreen()),
                    );
                  },
                  child: Text(
                    tr('Continue'),
                    style: AppTextStyles.bodyStrong.copyWith(
                      color: canContinue
                          ? AppColorsDark.textOnAccent
                          : const Color.fromARGB(255, 175, 182, 176),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.spaceLg),
            ],
          ),
        ),
      ),
    );
  }
}

// 07 Calibration Screen
// With the AI engine on (AiSession.enabled) the engine drives it: the oval is
// red while the face is out of position, the hint says what to fix, and the
// progress only counts while the driver is in position. Without the engine
// it is the old timed demo: "searching" for 1.6 s, then 5 s of progress.
class CalibrationScreen extends StatefulWidget {
  const CalibrationScreen({super.key, this.fromSettings = false});

  /// Opened from Settings ("Recalibrate face"): go back when done.
  final bool fromSettings;

  @override
  State<CalibrationScreen> createState() => _CalibrationScreenState();
}

enum _CalibPhase { searching, learning, done, failed }

class _CalibrationScreenState extends State<CalibrationScreen>
    with SingleTickerProviderStateMixin {
  static const Duration _searchTime = Duration(milliseconds: 1600);
  static const Duration _learnTime = Duration(seconds: 5);

  CameraController? _cameraController;
  Future<void>? _initializeCameraFuture;
  String? _cameraError;

  late final AnimationController _progress;
  Timer? _searchTimer;
  _CalibPhase _phase = _CalibPhase.searching;
  bool _navigated = false;

  // ---- AI engine (AiSession.enabled) ----
  bool get _engine => AiSession.enabled;
  List<String> _hints = const [];
  bool _faceFound = false;

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(vsync: this, duration: _learnTime)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && !_engine) _onCalibrated();
      });
    _initializeCameraFuture = _initFrontCamera();
    if (_engine) {
      AiSession.state.addListener(_onAiState);
      unawaited(AiSession.start(calibration: true));
      return;
    }
    _searchTimer = Timer(_searchTime, () {
      if (!mounted) return;
      setState(() => _phase = _CalibPhase.learning);
      _progress.forward();
    });
  }

  Future<void> _initFrontCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (!mounted) return;
        setState(() {
          _cameraError = tr('No camera available on this device.');
        });
        return;
      }

      final frontCamera = cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );

      final controller = CameraController(
        frontCamera,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );

      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() {
        _cameraController = controller;
      });
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() {
        _cameraError = e.description ?? tr('Unable to access front camera.');
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cameraError = tr('Failed to initialize camera.');
      });
    }
  }
  void _onAiState() {
    final s = AiSession.state.value;
    if (!mounted || s == null || _phase == _CalibPhase.done) return;
    switch (s.calibrationStatus) {
      case CalibrationStatus.succeeded:
      case CalibrationStatus.notNeeded:
        _progress.value = 1.0;
        unawaited(_onCalibrated());
      case CalibrationStatus.failed:
        if (_phase != _CalibPhase.failed) {
          setState(() => _phase = _CalibPhase.failed);
        }
      case CalibrationStatus.inProgress:
        _progress.value = s.calibrationProgress;
        setState(() {
          _hints = s.positionHints;
          _faceFound = s.faceFound;
          _phase = s.inPosition ? _CalibPhase.learning : _CalibPhase.searching;
        });
    }
  }

  /// Calibration failed (too few good frames): nothing was saved; start over.
  void _retry() {
    setState(() {
      _phase = _CalibPhase.searching;
      _hints = const [];
    });
    _progress.value = 0;
    unawaited(AiSession.start(calibration: true));
  }

  Future<void> _onCalibrated() async {
    if (!mounted || _phase == _CalibPhase.done) return;
    setState(() => _phase = _CalibPhase.done);
    HapticFeedback.mediumImpact();
    if (_engine) await AiSession.profileSaved; // the driver profile is on the phone
    await LocalPrefs.setCalibrated(
      true,
      userId: ApiService.currentUser?.id,
    );
    await Future.delayed(ms(900));
    _goToDashboard();
  }
 

  void _goToDashboard() {
    if (_navigated || !mounted || _phase != _CalibPhase.done) return;
    _navigated = true;

    // Opened from Settings ("Recalibrate face"): just go back.
    if (widget.fromSettings && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
      return;
    }
    Navigator.of(context).pushAndRemoveUntil(
      fadeRoute(const MainDashboardShell()),
      (route) => false,
    );
  }

  @override
  void dispose() {
    if (_engine) {
      AiSession.state.removeListener(_onAiState);
      unawaited(AiSession.stop());
    }
    _searchTimer?.cancel();
    _progress.dispose();
    _cameraController?.dispose();
    super.dispose();
  }

  Color get _phaseColor => switch (_phase) {
        _CalibPhase.searching =>
          _outOfPosition ? AppColorsDark.dangerDefault : const Color(0xFF737373),
        _CalibPhase.failed => AppColorsDark.dangerDefault,
        _ => AppColorsDark.safeDefault,
      };

  /// The engine sees the face, but not in the right place or angle.
  bool get _outOfPosition => _engine && _faceFound && _phase == _CalibPhase.searching;

  String get _instruction {
    if (_cameraError != null) return tr('Camera unavailable');
    switch (_phase) {
      case _CalibPhase.searching:
        // Engine hints are English keys, translated in lib/l10n/ar.dart.
        if (_engine && _hints.isNotEmpty) return tr(_hints.first);
        return tr('Looking for your face…');
      case _CalibPhase.failed:
        return tr('Calibration failed. Try again.');
      case _CalibPhase.learning:
        return tr('Hold still · face found');
      case _CalibPhase.done:
        return tr('Calibrated');
    }
  }

  Widget _buildCameraPreviewBox() {
    return FutureBuilder<void>(
      future: _initializeCameraFuture,
      builder: (context, snapshot) {
        final isReady = _cameraController != null &&
            _cameraController!.value.isInitialized &&
            snapshot.connectionState == ConnectionState.done;

        Widget content;
        if (isReady) {
          content = ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            child: SizedBox(
              height: 230,
              width: double.infinity,
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: _cameraController!.value.previewSize?.height ?? 1,
                  height: _cameraController!.value.previewSize?.width ?? 1,
                  child: CameraPreview(_cameraController!),
                ),
              ),
            ),
          );
        } else if (_cameraError != null) {
          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Image.asset(
                'assets/images/face_guide_aligned@3x.png',
                height: 170,
                fit: BoxFit.contain,
              ),
              const SizedBox(height: AppSpacing.spaceXs),
              Text(
                _cameraError!,
                textAlign: TextAlign.center,
                style: AppTextStyles.caption.copyWith(
                  color: AppColorsDark.dangerDefault,
                ),
              ),
            ],
          );
        } else {
          content = SizedBox(
            height: 230,
            child: Center(
              child: Loop(
                // Person icon breathes while searching.
                duration: ms(1200),
                reverse: true,
                child: Image.asset(
                  'assets/images/face_guide_searching@3x.png',
                  height: 190,
                  fit: BoxFit.contain,
                ),
                builder: (context, t, child) =>
                    Opacity(opacity: 1 - 0.45 * t, child: child),
              ),
            ),
          );
        }

        return Stack(
          alignment: Alignment.center,
          children: [
            content,
            IgnorePointer(child: _FaceOval(phase: _phase, outOfPosition: _outOfPosition)),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColorsDark.bgCanvas,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.spaceLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: AppSpacing.spaceMd),
              Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.of(context).maybePop(),
                    child: FlipInRtl(child: SvgPicture.asset(
                      'assets/icons/ic_chevron_left.svg',
                      width: 22,
                      height: 22,
                      colorFilter: const ColorFilter.mode(
                        AppColorsDark.textPrimary,
                        BlendMode.srcIn,
                      ),
                    )),
                  ),
                  const SizedBox(width: AppSpacing.spaceSm),
                  Text(tr('Calibration'), style: AppTextStyles.headingH2),
                ],
              ),
              const SizedBox(height: AppSpacing.spaceXs),
              Text(
                tr('Sit as you drive and look at the road for 5 seconds.'),
                style: AppTextStyles.bodySmall,
              ),
              const SizedBox(height: AppSpacing.spaceLg),
              Container(
                height: 360,
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacing.spaceLg),
                decoration: BoxDecoration(
                  color: AppColorsDark.bgSurface,
                  borderRadius: BorderRadius.circular(AppRadius.xl),
                  border: Border.all(color: AppColorsDark.borderDefault),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _buildCameraPreviewBox(),
                    const SizedBox(height: AppSpacing.spaceMd),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if ((_phase == _CalibPhase.learning || _phase == _CalibPhase.done) &&
                            _cameraError == null) ...[
                          Entrance(
                            type: EntranceType.pop,
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: TweenAnimationBuilder<double>(
                                tween: Tween(begin: 0, end: 1),
                                duration: ms(400),
                                builder: (context, t, _) => CustomPaint(
                                  painter: CheckPainter(
                                    progress: t,
                                    color: AppColorsDark.safeDefault,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        AnimatedDefaultTextStyle(
                          duration: ms(300),
                          style: AppTextStyles.labelDefault.copyWith(
                            color: _cameraError != null
                                ? AppColorsDark.warningDefault
                                : _phaseColor,
                          ),
                          child: Text(_instruction),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.spaceLg),
              AnimatedBuilder(
                animation: _progress,
                builder: (context, _) {
                  final percent = (_progress.value * 100).round();
                  return Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(tr('Learning your face'), style: AppTextStyles.labelDefault),
                          Text(
                            '$percent%',
                            style: AppTextStyles.labelDefault.copyWith(
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.spaceXs),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadius.full),
                        child: LinearProgressIndicator(
                          value: _progress.value,
                          minHeight: 6,
                          backgroundColor: AppColorsDark.bgRaised,
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            AppColorsDark.accentDefault,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
              const Spacer(),
              AnimatedBuilder(
                animation: _progress,
                builder: (context, _) {
                  final done = _phase == _CalibPhase.done;
                  final failed = _phase == _CalibPhase.failed;
                  final secondsLeft =
                      (_learnTime.inSeconds * (1 - _progress.value)).ceil();
                  return PressScale(
                    child: SizedBox(
                      height: AppSizes.tapMin + 4,
                      width: double.infinity,
                      child: TweenAnimationBuilder<Color?>(
                        tween: ColorTween(
                          end: done || failed
                              ? AppColorsDark.accentDefault
                              : const Color.fromARGB(255, 78, 76, 76),
                        ),
                        duration: ms(300),
                        builder: (context, color, _) => ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: color,
                            disabledBackgroundColor: color,
                            foregroundColor: AppColorsDark.textOnAccent,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppRadius.md),
                            ),
                            elevation: 0,
                          ),
                          onPressed: done ? _goToDashboard : (failed ? _retry : null),
                          child: Text(
                            done
                                ? tr('Done')
                                : failed
                                    ? tr('Try again')
                                    : tr('Calibrating… {n} s left', {'n': secondsLeft}),
                            style: AppTextStyles.bodyStrong.copyWith(
                              color: const Color.fromARGB(255, 7, 7, 7),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: AppSpacing.spaceLg),
              const SizedBox(height: 50),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dashed oval that rotates while searching (one turn every 6 s), then turns
/// green, pulses an outer glow (1600 ms) and shows a scan band (1800 ms).
class _FaceOval extends StatelessWidget {
  const _FaceOval({required this.phase, this.outOfPosition = false});

  final _CalibPhase phase;

  /// Face seen but out of position (AI engine): the dashed oval is red.
  final bool outOfPosition;

  @override
  Widget build(BuildContext context) {
    const size = Size(150, 190);
    if (phase == _CalibPhase.searching || phase == _CalibPhase.failed) {
      return Loop(
        duration: const Duration(seconds: 6),
        builder: (context, t, _) => CustomPaint(
          size: size,
          painter: _OvalPainter(
            color: outOfPosition || phase == _CalibPhase.failed
                ? AppColorsDark.dangerDefault
                : const Color(0xFF737373),
            dashed: true,
            rotation: t,
          ),
        ),
      );
    }
    return Loop(
      duration: ms(1800),
      reverse: true,
      builder: (context, t, _) {
        final glow = 10 * (t < 0.5 ? t * 2 : (1 - t) * 2);
        return Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: size.width,
              height: size.height,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.all(Radius.elliptical(size.width / 2, size.height / 2)),
                boxShadow: [
                  BoxShadow(
                    color: AppColorsDark.safeDefault.withValues(alpha: 0.35),
                    spreadRadius: glow,
                    blurRadius: glow,
                  ),
                ],
              ),
            ),
            CustomPaint(
              size: size,
              painter: _OvalPainter(
                color: AppColorsDark.safeDefault,
                dashed: false,
                scan: phase == _CalibPhase.learning ? t : null,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _OvalPainter extends CustomPainter {
  _OvalPainter({
    required this.color,
    required this.dashed,
    this.rotation = 0,
    this.scan,
  });

  final Color color;
  final bool dashed;
  final double rotation;
  final double? scan;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    if (dashed) {
      canvas.save();
      canvas.translate(size.width / 2, size.height / 2);
      canvas.rotate(rotation * 2 * 3.141592653589793);
      canvas.translate(-size.width / 2, -size.height / 2);
      const n = 36;
      const sweep = 2 * 3.141592653589793 / n;
      for (var i = 0; i < n; i++) {
        canvas.drawArc(rect, i * sweep, sweep * 0.55, false, paint);
      }
      canvas.restore();
    } else {
      canvas.drawOval(rect, paint);
    }
    if (scan != null) {
      canvas.save();
      canvas.clipPath(Path()..addOval(rect));
      final y = size.height * scan!;
      canvas.drawRect(
        Rect.fromLTWH(0, y - 10, size.width, 20),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              color.withValues(alpha: 0),
              color.withValues(alpha: 0.35),
              color.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromLTWH(0, y - 10, size.width, 20)),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _OvalPainter old) =>
      old.rotation != rotation || old.scan != scan || old.color != color;
}

/// Pops its child in (450 ms) when [value] changes, like the
/// "Required" -> "Allowed" pill swap.
class PopOnChange extends StatelessWidget {
  const PopOnChange({
    super.key,
    required this.value,
    required this.child,
    this.delay = Duration.zero,
  });

  final bool value;
  final Widget child;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    return Entrance(
      key: ValueKey(value),
      type: EntranceType.pop,
      delay: delay,
      duration: ms(450),
      child: child,
    );
  }
}
