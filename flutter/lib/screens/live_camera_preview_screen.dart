import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import 'main_dashboard_and_tabs.dart';
import 'verify_phone_screen.dart';
import 'onboarding_and_login_flow.dart';

// 05 Register Screen
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _nameController =
      TextEditingController(text: 'Omar Khaled');
  final TextEditingController _emailController =
      TextEditingController(text: 'omar.khaled@nilefleet.com');
  final TextEditingController _phoneController =
      TextEditingController(text: '+20 10 2345 6789');
  final TextEditingController _passwordController =
      TextEditingController(text: '•••••••••••');
  final TextEditingController _inviteController =
      TextEditingController(text: 'NILE-4821');
  bool _agreedToTerms = true;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _inviteController.dispose();
    super.dispose();
  }

  void _submitRegistration() {
    final isFormValid = _formKey.currentState?.validate() ?? false;
    if (!isFormValid) return;

    if (!_agreedToTerms) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please agree to the Terms and Privacy Policy first.'),
        ),
      );
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => VerifyPhoneScreen(
          phoneNumber: _phoneController.text.trim(),
          onVerified: () {
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(builder: (_) => const LoginScreen()),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
                  onTap: () => Navigator.of(context).pop(),
                  child: SvgPicture.asset(
                    'assets/icons/ic_chevron_left.svg',
                    width: 22,
                    height: 22,
                    colorFilter: const ColorFilter.mode(
                      AppColorsDark.textPrimary,
                      BlendMode.srcIn,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.spaceLg),
                Text('Create account', style: AppTextStyles.headingH1),
                const SizedBox(height: AppSpacing.spaceXs),
                GestureDetector(
                  onTap: () => Navigator.of(context).pushReplacement(
                    MaterialPageRoute(builder: (_) => const LoginScreen()),
                  ),
                  child: RichText(
                    text: TextSpan(
                      style: AppTextStyles.bodySmall,
                      children: const [
                        TextSpan(text: 'Already have an account? '),
                        TextSpan(
                          text: 'Sign in',
                          style: TextStyle(
                            color: AppColorsDark.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.spaceLg),
                _LabeledField(
                  label: 'Full name',
                  controller: _nameController,
                  iconAsset: 'assets/icons/ic_user.svg',
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter your full name';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: AppSpacing.spaceMd),
                _LabeledField(
                  label: 'Email',
                  controller: _emailController,
                  iconAsset: 'assets/icons/ic_mail.svg',
                  keyboardType: TextInputType.emailAddress,
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty) {
                      return 'Please enter your email';
                    }
                    if (!text.contains('@') || !text.contains('.')) {
                      return 'Enter a valid email address';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: AppSpacing.spaceMd),
                _LabeledField(
                  label: 'Phone',
                  controller: _phoneController,
                  iconAsset: 'assets/icons/ic_smartphone.svg',
                  keyboardType: TextInputType.phone,
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty) {
                      return 'Please enter your phone number';
                    }
                    final digitsOnly = text.replaceAll(RegExp(r'\D'), '');
                    if (digitsOnly.length < 8) {
                      return 'Enter a valid phone number';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: AppSpacing.spaceMd),
                _LabeledField(
                  label: 'Password',
                  controller: _passwordController,
                  iconAsset: 'assets/icons/ic_lock.svg',
                  obscureText: true,
                  validator: (value) {
                    final text = value ?? '';
                    if (text.trim().isEmpty) {
                      return 'Please enter your password';
                    }
                    if (text.length < 6) {
                      return 'Password must be at least 6 characters';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: AppSpacing.spaceMd),
                _LabeledField(
                  label: 'Company invite code (optional)',
                  controller: _inviteController,
                  iconAsset: 'assets/icons/ic_users.svg',
                ),
                const SizedBox(height: AppSpacing.spaceMd),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: Checkbox(
                        value: _agreedToTerms,
                        onChanged: (val) =>
                            setState(() => _agreedToTerms = val ?? false),
                        activeColor: AppColorsDark.accentDefault,
                        checkColor: AppColorsDark.textOnAccent,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.spaceSm),
                    Expanded(
                      child: Text(
                        'I agree to the Terms and Privacy Policy. Only trip summaries are shared, never video.',
                        style: AppTextStyles.caption,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.spaceLg),
                SizedBox(
                  height: AppSizes.tapMin + 4,
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColorsDark.accentDefault,
                      foregroundColor: AppColorsDark.textOnAccent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      elevation: 0,
                    ),
                    onPressed: _submitRegistration,
                    child: Text(
                      'Create account',
                      style: AppTextStyles.bodyStrong.copyWith(
                        color: AppColorsDark.textOnAccent,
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
          decoration: InputDecoration(
            filled: true,
            fillColor: AppColorsDark.bgSurface,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.spaceMd,
              vertical: AppSpacing.spaceSm + 2,
            ),
            prefixIcon: Padding(
              padding: const EdgeInsets.all(12),
              child: SvgPicture.asset(
                iconAsset,
                width: 16,
                height: 16,
                colorFilter: const ColorFilter.mode(
                  AppColorsDark.textSecondary,
                  BlendMode.srcIn,
                ),
              ),
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
              borderSide: const BorderSide(color: AppColorsDark.borderDefault),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
              borderSide: const BorderSide(color: AppColorsDark.borderDefault),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
              borderSide: const BorderSide(color: AppColorsDark.accentDefault),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
              borderSide: const BorderSide(color: AppColorsDark.dangerDefault),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
              borderSide: const BorderSide(color: AppColorsDark.dangerDefault),
            ),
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

class _PermissionsScreenState extends State<PermissionsScreen> {
  bool _locationAllowed = false;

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
              const SizedBox(height: AppSpacing.spaceXl),
              Text(
                'Two permissions to keep you safe',
                style: AppTextStyles.headingH1,
              ),
              const SizedBox(height: AppSpacing.spaceXs),
              Text(
                'We ask once. You can change this later in Settings.',
                style: AppTextStyles.bodySmall,
              ),
              const SizedBox(height: AppSpacing.spaceXl),
              GestureDetector(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const LiveCameraPreviewScreen(),
                    ),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.all(AppSpacing.spaceMd),
                  decoration: BoxDecoration(
                    color: AppColorsDark.bgSurface,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    border: Border.all(color: AppColorsDark.safeSolid),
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
                            Text('Camera', style: AppTextStyles.bodyStrong),
                            const SizedBox(height: 4),
                            Text(
                              'Watches your eyes and head to spot drowsiness and phone use. Video stays on this phone.',
                              style: AppTextStyles.caption,
                            ),
                            const SizedBox(height: AppSpacing.spaceSm),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColorsDark.safeSubtle,
                                borderRadius:
                                    BorderRadius.circular(AppRadius.full),
                                border:
                                    Border.all(color: AppColorsDark.safeSolid),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Allowed',
                                    style: AppTextStyles.caption.copyWith(
                                      color: AppColorsDark.safeDefault,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  SvgPicture.asset(
                                    'assets/icons/ic_check_circle.svg',
                                    width: 12,
                                    height: 12,
                                    colorFilter: const ColorFilter.mode(
                                      AppColorsDark.safeDefault,
                                      BlendMode.srcIn,
                                    ),
                                  ),
                                ],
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
              Container(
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
                            'Location (GPS)',
                            style: AppTextStyles.bodyStrong,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Records your route so your trip summary shows where each alert happened.',
                            style: AppTextStyles.caption,
                          ),
                          const SizedBox(height: AppSpacing.spaceSm),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: _locationAllowed
                                  ? AppColorsDark.safeSubtle
                                  : AppColorsDark.warningSubtle,
                              borderRadius: BorderRadius.circular(AppRadius.full),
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
                                  _locationAllowed ? 'Allowed' : 'Required',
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
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.spaceMd),
              GestureDetector(
                onTap: () => setState(() => _locationAllowed = true),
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
                      Text('Allow location', style: AppTextStyles.labelDefault),
                    ],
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
                    'Video never leaves this phone.',
                    style: AppTextStyles.caption,
                  ),
                ],
              ),
              const Spacer(),
              SizedBox(
                height: AppSizes.tapMin + 4,
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _locationAllowed
                        ? AppColorsDark.accentDefault
                        : AppColorsDark.bgRaised,
                    foregroundColor: _locationAllowed
                        ? AppColorsDark.textOnAccent
                        : AppColorsDark.textSecondary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    elevation: 0,
                  ),
                  onPressed: () {
                    if (!_locationAllowed) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Please enable location first to continue.',
                          ),
                        ),
                      );
                      return;
                    }

                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const CalibrationScreen(),
                      ),
                    );
                  },
                  child: Text(
                    'Continue',
                    style: AppTextStyles.bodyStrong.copyWith(
                      color: _locationAllowed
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
class CalibrationScreen extends StatelessWidget {
  const CalibrationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    const double progress = 0.60;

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
                    onTap: () => Navigator.of(context).pop(),
                    child: SvgPicture.asset(
                      'assets/icons/ic_chevron_left.svg',
                      width: 22,
                      height: 22,
                      colorFilter: const ColorFilter.mode(
                        AppColorsDark.textPrimary,
                        BlendMode.srcIn,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.spaceSm),
                  Text('Calibration', style: AppTextStyles.headingH2),
                ],
              ),
              const SizedBox(height: AppSpacing.spaceXs),
              Text(
                'Sit as you drive and look at the road for 10 seconds.',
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
                    Image.asset(
                      'assets/images/face_guide_aligned@3x.png',
                      height: 230,
                      fit: BoxFit.contain,
                    ),
                    const SizedBox(height: AppSpacing.spaceMd),
                    Text(
                      'Hold still · face found',
                      style: AppTextStyles.labelDefault.copyWith(
                        color: AppColorsDark.safeDefault,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.spaceLg),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Learning your face', style: AppTextStyles.labelDefault),
                  Text(
                    '60%',
                    style: AppTextStyles.labelDefault.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.spaceXs),
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.full),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 6,
                  backgroundColor: AppColorsDark.bgRaised,
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    AppColorsDark.accentDefault,
                  ),
                ),
              ),
              const Spacer(),
              SizedBox(
                height: AppSizes.tapMin + 4,
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color.fromARGB(255, 78, 76, 76),
                    foregroundColor: AppColorsDark.textSecondary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    elevation: 0,
                  ),
                  onPressed: () {
                    Navigator.of(context).pushAndRemoveUntil(
                      MaterialPageRoute(
                        builder: (_) => const MainDashboardShell(),
                      ),
                      (route) => false,
                    );
                  },
                  child: Text(
                    'Calibrating... 4 s left ',
                    style: AppTextStyles.bodyStrong.copyWith(
                      color: const Color.fromARGB(255, 7, 7, 7),
                    ),
                  ),
                ),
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

class LiveCameraPreviewScreen extends StatefulWidget {
  const LiveCameraPreviewScreen({super.key});

  @override
  State<LiveCameraPreviewScreen> createState() => _LiveCameraPreviewScreenState();
}

class _LiveCameraPreviewScreenState extends State<LiveCameraPreviewScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  List<CameraDescription> _cameras = const [];
  int _selectedCameraIndex = 0;
  bool _isInitializing = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final CameraController? cameraController = _controller;
    if (cameraController == null || !cameraController.value.isInitialized) {
      return;
    }

    if (state == AppLifecycleState.inactive) {
      cameraController.dispose();
    } else if (state == AppLifecycleState.resumed) {
      _startController(_cameras[_selectedCameraIndex]);
    }
  }

  Future<void> _initCamera() async {
    setState(() {
      _isInitializing = true;
      _errorMessage = null;
    });

    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        setState(() {
          _errorMessage = 'No camera found on this device.';
          _isInitializing = false;
        });
        return;
      }

      final frontIndex = _cameras.indexWhere(
        (cam) => cam.lensDirection == CameraLensDirection.front,
      );
      _selectedCameraIndex = frontIndex != -1 ? frontIndex : 0;

      await _startController(_cameras[_selectedCameraIndex]);
    } on CameraException catch (e) {
      setState(() {
        _errorMessage = e.description ?? 'Camera access error (${e.code}).';
        _isInitializing = false;
      });
    } catch (_) {
      setState(() {
        _errorMessage = 'Failed to initialize camera.';
        _isInitializing = false;
      });
    }
  }

  Future<void> _startController(CameraDescription description) async {
    final previousController = _controller;
    final nextController = CameraController(
      description,
      ResolutionPreset.medium,
      enableAudio: false,
    );

    _controller = nextController;
    await previousController?.dispose();

    try {
      await nextController.initialize();
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _errorMessage = null;
      });
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.description ?? 'Unable to open camera (${e.code}).';
        _isInitializing = false;
      });
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2) return;
    final nextIndex = (_selectedCameraIndex + 1) % _cameras.length;
    _selectedCameraIndex = nextIndex;
    setState(() => _isInitializing = true);
    await _startController(_cameras[_selectedCameraIndex]);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;

    return Scaffold(
      backgroundColor: AppColorsDark.bgCanvas,
      appBar: AppBar(
        backgroundColor: AppColorsDark.bgSurface,
        foregroundColor: AppColorsDark.textPrimary,
        title: Text('Camera Preview', style: AppTextStyles.headingH2),
        actions: [
          if (_cameras.length > 1)
            IconButton(
              onPressed: _switchCamera,
              icon: const Icon(Icons.cameraswitch_rounded),
              tooltip: 'Switch camera',
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: _isInitializing
              ? const CircularProgressIndicator(
                  color: AppColorsDark.accentDefault,
                )
              : _errorMessage != null
                  ? Padding(
                      padding: const EdgeInsets.all(AppSpacing.spaceLg),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _errorMessage!,
                            textAlign: TextAlign.center,
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColorsDark.dangerDefault,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.spaceMd),
                          ElevatedButton(
                            onPressed: _initCamera,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    )
                  : (controller != null && controller.value.isInitialized)
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          child: CameraPreview(controller),
                        )
                      : const SizedBox.shrink(),
        ),
      ),
    );
  }
}