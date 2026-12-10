import 'dart:ui' show ImageFilter;
import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/login_challenge.dart';
import '../models/models.dart';
import '../services/app_notification.dart';
import '../providers/providers.dart';
import '../utils/biometric_auth/biometric_auth.dart';
import '../utils/rate_limiter.dart';
import '../widgets/app_form_dialog.dart';
import '../widgets/otp_verification_panel.dart';
import '../widgets/system_logo.dart';
import '../widgets/terms_document_view.dart';

class LoginScreen extends ConsumerStatefulWidget {
  final bool locked;
  final BiometricAuthService? biometricAuth;

  const LoginScreen({super.key, this.locked = false, this.biometricAuth});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _pinController = TextEditingController();
  final _emailFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();
  final _pinFocusNode = FocusNode();
  bool _isPinLogin = false;
  bool _isLoading = false;
  OtpChallenge? _otpChallenge;
  String? _error;
  String? _lastUserEmail;
  bool _pinLoginAvailable = false;
  bool _sessionLocked = false;
  bool _obscurePassword = true;
  bool _obscurePin = true;
  bool _canCheckBiometrics = false;
  bool _rememberMe = true;
  bool _isCapsLockOn = false;
  String? _emailError;
  String? _passwordFieldError;
  String? _pinFieldError;
  String? _termsAcceptedEmail;
  String? _termsCheckedEmail;
  String? _termsLookupEmail;
  String? _termsLookupError;
  int _termsLookupGeneration = 0;
  bool _termsLookupLoading = false;
  late final BiometricAuthService _biometricAuth =
      widget.biometricAuth ?? createBiometricAuthService();

  String get _termsEmailForLogin =>
      (_sessionLocked ? _lastUserEmail : _emailController.text)
          ?.trim()
          .toLowerCase() ??
      '';

  bool get _hasCurrentTermsAcceptance =>
      _termsAcceptedEmail == _termsEmailForLogin;

  bool get _hasCheckedTerms =>
      _termsCheckedEmail == _termsEmailForLogin &&
      _termsEmailForLogin.isNotEmpty;

  @override
  void initState() {
    super.initState();
    ServicesBinding.instance.keyboard.addHandler(_handleKeyEvent);
    _ensureDefaultAccounts();
    _checkPinLoginAvailability();
    _checkBiometrics();
  }

  bool _handleKeyEvent(KeyEvent event) {
    final capsLockActive = HardwareKeyboard.instance.lockModesEnabled.contains(
      KeyboardLockMode.capsLock,
    );
    if (capsLockActive != _isCapsLockOn && mounted) {
      setState(() => _isCapsLockOn = capsLockActive);
    }
    return false;
  }

  Future<void> _ensureDefaultAccounts() async {
    await ref.read(authRepositoryProvider).ensureDefaultAccounts();
    await ref.read(databaseSeedServiceProvider).seedIfEmpty();
    if (mounted) {
      await _checkPinLoginAvailability();
    }
  }

  Future<void> _checkBiometrics() async {
    try {
      final canAuthenticate = await _biometricAuth.canCheckBiometrics();
      if (mounted) {
        setState(() {
          _canCheckBiometrics = canAuthenticate;
        });
      }
    } catch (e) {
      debugPrint('Error checking biometrics: $e');
    }
  }

  Future<void> _checkPinLoginAvailability() async {
    final authRepo = ref.read(authRepositoryProvider);
    final db = ref.read(databaseProvider);
    final locked = widget.locked || await authRepo.isSessionLocked();
    final rememberMe = await db.getRememberMe();
    final rememberedEmail = rememberMe ? await db.getRememberedEmail() : null;

    if (!mounted) return;

    if (locked) {
      final available = await authRepo.isPinLoginAvailable();
      final email = await authRepo.getLastLoggedInUserEmail();
      setState(() {
        _pinLoginAvailable = available;
        _lastUserEmail = email;
        _sessionLocked = true;
        _isPinLogin = available;
        _rememberMe = rememberMe;
        if (email != null) {
          _emailController.text = email;
        }
      });
      if (email != null) await _refreshTermsAcceptance(email);
      return;
    }

    setState(() {
      _pinLoginAvailable = false;
      _lastUserEmail = null;
      _sessionLocked = false;
      _isPinLogin = false;
      _rememberMe = rememberMe;
      _emailController.text = rememberedEmail ?? '';
      _passwordController.clear();
      _pinController.clear();
    });
  }

  Future<void> _refreshTermsAcceptance(String email) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (_termsLookupEmail == normalizedEmail) return;

    final generation = ++_termsLookupGeneration;
    _termsLookupEmail = normalizedEmail;
    _termsCheckedEmail = null;
    if (mounted) {
      setState(() {
        if (_termsAcceptedEmail != normalizedEmail) {
          _termsAcceptedEmail = null;
        }
        _termsLookupError = null;
        _termsLookupLoading = normalizedEmail.isNotEmpty;
      });
    }

    if (normalizedEmail.isEmpty) return;

    try {
      final accepted = await ref
          .read(termsAcceptanceServiceProvider)
          .hasAcceptedCurrentForEmail(normalizedEmail);
      if (!mounted || generation != _termsLookupGeneration) return;
      setState(() {
        _termsAcceptedEmail = accepted ? normalizedEmail : null;
        _termsLookupError = null;
        _termsLookupLoading = false;
      });
    } catch (error) {
      debugPrint('Terms acceptance lookup failed: $error');
      if (!mounted || generation != _termsLookupGeneration) return;
      setState(() {
        _termsAcceptedEmail = null;
        _termsLookupError =
            'Unable to verify your Terms and Conditions acceptance. '
            'You can accept the current terms to continue.';
        _termsLookupLoading = false;
      });
    }
  }

  bool _hasTermsConsentForEmail(String email) {
    final normalizedEmail = email.trim().toLowerCase();
    return normalizedEmail.isNotEmpty &&
        (_termsAcceptedEmail == normalizedEmail ||
            _termsCheckedEmail == normalizedEmail);
  }

  Future<bool> _ensureTermsConsent(String email) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.isEmpty) return false;
    if (_hasTermsConsentForEmail(normalizedEmail)) return true;

    try {
      final accepted = await ref
          .read(termsAcceptanceServiceProvider)
          .hasAcceptedCurrentForEmail(normalizedEmail);
      if (accepted && mounted) {
        setState(() {
          _termsAcceptedEmail = normalizedEmail;
          _termsLookupError = null;
          _termsLookupLoading = false;
        });
      }
      return accepted;
    } catch (error) {
      debugPrint('Terms acceptance check failed: $error');
      if (mounted) {
        setState(() {
          _termsLookupError =
              'Unable to verify your Terms and Conditions acceptance. '
              'You can accept the current terms to continue.';
          _termsLookupLoading = false;
        });
      }
      return false;
    }
  }

  Future<bool> _requireTermsConsent() async {
    if (await _ensureTermsConsent(_termsEmailForLogin)) return true;
    if (!mounted) return false;
    const message = 'Please accept the Terms and Conditions before continuing.';
    setState(() => _error = message);
    AppNotification.warning(title: 'Acceptance Required', message: message);
    return false;
  }

  void _setTermsChecked(bool? checked) {
    final email = _termsEmailForLogin;
    setState(() {
      _termsCheckedEmail = checked == true && email.isNotEmpty ? email : null;
      _error = null;
    });
  }

  Future<void> _showTermsDialog() async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Terms and Conditions'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 480),
          child: const SizedBox(
            width: 560,
            height: 480,
            child: TermsDocumentView(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _recordTermsAcceptance(User user) async {
    final service = ref.read(termsAcceptanceServiceProvider);
    if (await service.hasAcceptedCurrent(user.id)) {
      if (mounted) {
        setState(() {
          _termsAcceptedEmail = user.email.trim().toLowerCase();
          _termsCheckedEmail = null;
        });
      }
      return;
    }

    if (!_hasTermsConsentForEmail(_termsEmailForLogin)) {
      throw StateError('Terms and Conditions acceptance is required.');
    }
    await service.recordAcceptance(user.id);
    if (mounted) {
      setState(() {
        _termsAcceptedEmail = user.email.trim().toLowerCase();
        _termsCheckedEmail = null;
        _termsLookupError = null;
      });
    }
  }

  @override
  void dispose() {
    ServicesBinding.instance.keyboard.removeHandler(_handleKeyEvent);
    _emailController.dispose();
    _passwordController.dispose();
    _pinController.dispose();
    _emailFocusNode.dispose();
    _passwordFocusNode.dispose();
    _pinFocusNode.dispose();
    super.dispose();
  }

  void _submitFromEmailField() {
    if (_isPinLogin) return;
    if (!_sessionLocked) {
      _passwordFocusNode.requestFocus();
      return;
    }
    _login();
  }

  void _submitLogin() {
    if (_isLoading) return;
    _login();
  }

  /// Finishes a successful password or OTP login: remembers the email choice,
  /// publishes the user and navigates to their home.
  Future<void> _completeLogin(User user) async {
    try {
      await _recordTermsAcceptance(user);
    } catch (error) {
      debugPrint('Terms acceptance could not be saved: $error');
      AppNotification.error(
        title: 'Unable to Save Acceptance',
        message:
            'Your Terms and Conditions acceptance could not be saved. '
            'Please try again before signing in.',
      );
      if (mounted) {
        setState(() {
          _otpChallenge = null;
          _isLoading = false;
          _error =
              'Your Terms and Conditions acceptance could not be saved. '
              'Please try again.';
        });
      }
      return;
    }

    final db = ref.read(databaseProvider);
    await db.setRememberMe(_rememberMe);
    await db.setRememberedEmail(_rememberMe ? user.email : null);
    AppNotification.success(
      title: 'Welcome Back!',
      message: 'Login successful.',
    );
    if (mounted) {
      ref.read(currentUserProvider.notifier).state = user;
      context.go(user.homePath);
    }
  }

  void _cancelOtp({String? message}) {
    if (!mounted) return;
    setState(() {
      _otpChallenge = null;
      _isLoading = false;
      _passwordController.clear();
      _error = message;
    });
  }

  Future<void> _login() async {
    if (_isLoading) return;

    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final pin = _pinController.text.trim();
    final emailError =
        !_isPinLogin &&
            !_sessionLocked &&
            !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)
        ? (email.isEmpty
              ? 'Enter your Gmail address.'
              : 'Enter a valid Gmail address.')
        : null;
    final passwordError = !_isPinLogin && password.isEmpty
        ? 'Enter your password.'
        : null;
    final pinError = _isPinLogin && !RegExp(r'^\d{4}$').hasMatch(pin)
        ? 'Enter your 4-digit PIN.'
        : null;

    if (emailError != null || passwordError != null || pinError != null) {
      setState(() {
        _emailError = emailError;
        _passwordFieldError = passwordError;
        _pinFieldError = pinError;
        _error = null;
      });
      return;
    }

    if (!await _requireTermsConsent()) return;

    setState(() {
      _isLoading = true;
      _error = null;
      _emailError = null;
      _passwordFieldError = null;
      _pinFieldError = null;
    });

    try {
      final authRepo = ref.read(authRepositoryProvider);

      if (_isPinLogin) {
        if (!pinRateLimiter.canAttempt('pin_login')) {
          final wait = pinRateLimiter.remainingCooldown('pin_login');
          final message =
              'Too many PIN attempts. Please wait ${wait.inSeconds} seconds.';
          AppNotification.warning(title: 'Rate Limit', message: message);
          setState(() {
            _error = message;
            _isLoading = false;
          });
          return;
        }
        pinRateLimiter.recordAttempt('pin_login');

        final user = await authRepo.loginWithPin(pin);
        if (user != null) {
          pinRateLimiter.reset('pin_login');
          await _recordTermsAcceptance(user);
          AppNotification.success(
            title: 'Welcome Back!',
            message: 'Login successful.',
          );
          if (mounted) {
            ref.read(currentUserProvider.notifier).state = user;
            context.go(user.homePath);
          }
        } else {
          AppNotification.error(
            title: 'Authentication Failed',
            message: 'Invalid PIN. Please try again.',
          );
          if (mounted) {
            setState(() {
              _error = 'Invalid PIN. Please try again.';
              _isLoading = false;
            });
          }
        }
      } else {
        if (!loginRateLimiter.canAttempt(email)) {
          final wait = loginRateLimiter.remainingCooldown(email);
          final message =
              'Too many login attempts. Please wait ${wait.inSeconds} seconds.';
          AppNotification.warning(title: 'Rate Limit', message: message);
          setState(() {
            _error = message;
            _isLoading = false;
          });
          return;
        }
        loginRateLimiter.recordAttempt(email);

        final result = await authRepo.beginLogin(email, password);
        switch (result) {
          case LoginSuccess(:final user):
            loginRateLimiter.reset(email);
            await _completeLogin(user);
          case LoginOtpRequired(:final challenge):
            if (mounted) {
              setState(() {
                _otpChallenge = challenge;
                _passwordController.clear();
                _isLoading = false;
              });
            }
          case LoginFailure(:final message, :final isNetworkError):
            AppNotification.error(
              title: isNetworkError ? 'No Connection' : 'Authentication Failed',
              message: message,
            );
            if (mounted) {
              setState(() {
                _error = message;
                _isLoading = false;
              });
            }
        }
      }
    } catch (e) {
      AppNotification.error(title: 'Login Error', message: 'Login failed: $e');
      if (mounted) {
        setState(() {
          _error = 'Login failed: $e';
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _switchUser() async {
    await ref.read(authRepositoryProvider).logout();
    if (!mounted) return;
    context.go('/login');
    await _checkPinLoginAvailability();
    if (!mounted) return;
    setState(() {
      _error = null;
    });
  }

  Future<void> _loginWithBiometrics() async {
    if (!await _requireTermsConsent()) return;

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final authenticated = await _biometricAuth.authenticate(
        reason: 'Authenticate to access MedSentry',
      );

      if (authenticated) {
        final authRepo = ref.read(authRepositoryProvider);
        final user = await authRepo.loginWithBiometrics();
        if (user != null && mounted) {
          await _recordTermsAcceptance(user);
          if (!mounted) return;
          AppNotification.success(
            title: 'Welcome Back!',
            message: 'Biometric authentication successful.',
          );
          ref.read(currentUserProvider.notifier).state = user;
          context.go(user.homePath);
        } else if (mounted) {
          AppNotification.error(
            title: 'Biometric Login Failed',
            message: 'User not found or inactive.',
          );
          setState(() {
            _error = 'Biometric login failed. User not found or inactive.';
            _isLoading = false;
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      AppNotification.error(
        title: 'Authentication Error',
        message: 'Biometric authentication error: $e',
      );
      if (mounted) {
        setState(() {
          _error = 'Biometric authentication error: $e';
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = _LoginPalette.of(context);

    return Scaffold(
      backgroundColor: palette.surface,
      body: LayoutBuilder(
        builder: (context, constraints) =>
            _buildCenteredLayout(context, constraints, palette),
      ),
    );
  }

  Widget _buildCenteredLayout(
    BuildContext context,
    BoxConstraints constraints,
    _LoginPalette palette,
  ) {
    final isCompact = constraints.maxWidth < 900;
    final gutter = constraints.maxWidth < 360 ? 16.0 : 24.0;
    // An open soft keyboard leaves too little room for the footer, which would
    // otherwise float over the fields being typed in. Read the raw view: the
    // Scaffold consumes the inset, so MediaQuery reports zero in its body.
    final keyboardOpen = View.of(context).viewInsets.bottom > 0;
    const topClearance = 64.0;
    final bottomClearance = keyboardOpen ? 16.0 : 64.0;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Stack(
      children: [
        // Clinic Environmental Background Photo
        Positioned.fill(
          child: ExcludeSemantics(
            child: Image.asset(
              'assets/images/rhu_background.jpg',
              key: const ValueKey('login-background-image'),
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) =>
                  ColoredBox(color: palette.surface),
            ),
          ),
        ),

        // Contrast-Enhancing Vignette & Gradient Overlay
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: isDark
                    ? [const Color(0xCC0A0F1D), const Color(0xF2040711)]
                    : [const Color(0x730F172A), const Color(0xB30F172A)],
              ),
            ),
          ),
        ),

        SafeArea(
          child: LayoutBuilder(
            builder: (context, viewport) => SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(
                gutter,
                topClearance,
                gutter,
                bottomClearance,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight:
                      (viewport.maxHeight - topClearance - bottomClearance)
                          .clamp(0.0, double.infinity),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 430),
                    // Solid fill, no backdrop blur: the blur darkened the card
                    // edges on web renderers.
                    child: DecoratedBox(
                      key: const ValueKey('login-form-card'),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.96),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.90),
                          width: 1.2,
                        ),
                      ),
                      child: Padding(
                        padding: EdgeInsets.all(isCompact ? 20 : 32),
                        child: _entrance(
                          context,
                          _buildAuthForm(
                            context,
                            _LoginPalette.light,
                            isTall: !isCompact && viewport.maxHeight >= 760,
                            isMobile: isCompact,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),

        // PWA Install Button (Frosted Glass Pill)
        Align(
          alignment: Alignment.topRight,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(gutter, 12, gutter, 0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.22),
                        width: 1,
                      ),
                    ),
                    child: _buildPwaInstallButton(context, isMobile: isCompact),
                  ),
                ),
              ),
            ),
          ),
        ),

        // Footer Banner (Frosted Glass Pill)
        if (!keyboardOpen)
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 12),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppColors.lightTextPrimary.withValues(
                                  alpha: 0.70,
                                )
                              : Colors.black.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.18),
                            width: 1,
                          ),
                        ),
                        child: _buildFooter(context, palette),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// A single short fade-and-rise when the form first appears, so the eye
  /// lands on it. Skipped when the platform asks for reduced motion.
  Widget _entrance(BuildContext context, Widget child) {
    if (MediaQuery.of(context).disableAnimations) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 10),
          child: child,
        ),
      ),
      child: child,
    );
  }

  Widget _buildPwaInstallButton(BuildContext context, {bool isMobile = false}) {
    final installer = ref.watch(pwaInstallerProvider);
    if (!installer.isSupported || installer.isInstalled) {
      return const SizedBox.shrink();
    }

    return StreamBuilder<bool>(
      stream: installer.onInstallableChanged,
      initialData: installer.canInstall,
      builder: (context, snapshot) {
        final canInstall = snapshot.data ?? installer.canInstall;
        if (!canInstall) return const SizedBox.shrink();

        return FilledButton.tonalIcon(
          onPressed: () async {
            final installed = await installer.promptInstall();
            if (installed) {
              AppNotification.success(
                title: 'Installation Started',
                message: 'MedSentry is being installed to your device.',
              );
            }
          },
          style: FilledButton.styleFrom(
            visualDensity: isMobile ? VisualDensity.compact : null,
            padding: EdgeInsets.symmetric(
              horizontal: isMobile ? 10 : 14,
              vertical: isMobile ? 6 : 10,
            ),
            shape: const RoundedRectangleBorder(
              borderRadius: AppRadius.roundedMd,
            ),
            textStyle: TextStyle(
              fontFamily: AppType.family,
              fontSize: isMobile ? 13 : 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          icon: Icon(Icons.install_desktop_outlined, size: isMobile ? 16 : 18),
          label: Text(isMobile ? 'Install' : 'Install App'),
        );
      },
    );
  }

  InputDecoration _fieldDecoration(
    _LoginPalette palette, {
    required IconData icon,
    String? hint,
    String? error,
    Widget? suffix,
  }) {
    OutlineInputBorder outline(Color color, double width) => OutlineInputBorder(
      borderRadius: AppRadius.roundedMd,
      borderSide: BorderSide(color: color, width: width),
    );

    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: palette.hint),
      errorText: error,
      errorStyle: TextStyle(color: palette.error, fontSize: 14),
      prefixIcon: Icon(icon, size: 20, color: palette.muted),
      suffixIcon: suffix,
      filled: true,
      fillColor: palette.field,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: outline(palette.border, 1),
      enabledBorder: outline(palette.border, 1),
      focusedBorder: outline(palette.accent, 1.6),
      errorBorder: outline(palette.error, 1),
      focusedErrorBorder: outline(palette.error, 1.6),
    );
  }

  Widget _buildTermsAcceptance(_LoginPalette palette, ButtonStyle linkStyle) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_hasCurrentTermsAcceptance)
          Row(
            children: [
              Icon(Icons.check_circle_outline, color: palette.accent, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Current Terms and Conditions accepted',
                  style: TextStyle(color: palette.muted, fontSize: 14),
                ),
              ),
            ],
          )
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 32,
                height: 40,
                child: Checkbox(
                  key: const ValueKey('terms-acceptance-checkbox'),
                  value: _hasCheckedTerms,
                  activeColor: palette.accent,
                  checkColor: palette.onAccent,
                  side: BorderSide(color: palette.hint, width: 1.3),
                  onChanged: _isLoading ? null : _setTermsChecked,
                  shape: const RoundedRectangleBorder(
                    borderRadius: AppRadius.roundedXs,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    'I have read and accept the Terms and Conditions',
                    style: TextStyle(
                      color: palette.text,
                      fontSize: 14,
                      height: 1.35,
                    ),
                  ),
                ),
              ),
            ],
          ),
        if (_termsLookupLoading) ...[
          const SizedBox(height: 4),
          Text(
            'Checking saved acceptance...',
            style: TextStyle(color: palette.muted, fontSize: 12),
          ),
        ],
        if (_termsLookupError != null) ...[
          const SizedBox(height: 4),
          Text(
            _termsLookupError!,
            style: TextStyle(color: palette.error, fontSize: 13, height: 1.3),
          ),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: _showTermsDialog,
            style: linkStyle,
            child: const Text('View Terms and Conditions'),
          ),
        ),
      ],
    );
  }

  /// Label sits above its input so it stays readable while typing.
  Widget _labeledField(_LoginPalette palette, String label, Widget field) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            color: palette.text,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        field,
      ],
    );
  }

  Widget _buildAuthForm(
    BuildContext context,
    _LoginPalette palette, {
    bool isTall = false,
    bool isMobile = false,
  }) {
    final pendingChallenge = _otpChallenge;
    if (pendingChallenge != null) {
      final authRepo = ref.read(authRepositoryProvider);
      return OtpVerificationPanel(
        key: ValueKey(pendingChallenge.email),
        challenge: pendingChallenge,
        onVerify: authRepo.verifyLoginOtp,
        onResend: authRepo.resendLoginOtp,
        onVerified: _completeLogin,
        onCancel: _cancelOtp,
      );
    }

    final settings =
        ref.watch(systemSettingsProvider).valueOrNull ?? const SystemSettings();
    final inputStyle = TextStyle(
      color: palette.text,
      fontSize: 16,
      fontWeight: FontWeight.w500,
    );
    final linkStyle = TextButton.styleFrom(
      foregroundColor: palette.accent,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      minimumSize: Size.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: const TextStyle(
        fontFamily: AppType.family,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    );

    Future<void> toggleRememberMe([bool? val]) async {
      final next = val ?? !_rememberMe;
      setState(() {
        _rememberMe = next;
      });
      final db = ref.read(databaseProvider);
      await db.setRememberMe(next);
      if (!next) {
        await db.setRememberedEmail(null);
      }
    }

    final showAlternatives =
        _sessionLocked || ((_isPinLogin) && _canCheckBiometrics);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            SystemLogo(
              dataUri: ref.watch(brandLogoDataUriProvider).valueOrNull ?? '',
              size: 32,
              backgroundColor: palette.accent,
              iconColor: palette.onAccent,
              iconSize: 20,
              borderRadius: AppRadius.md,
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                settings.appName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: palette.text,
                  letterSpacing: -0.2,
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: isTall ? 40 : (isMobile ? 24 : 32)),

        Text(
          _sessionLocked ? 'Screen Locked' : 'Welcome back',
          style: TextStyle(
            fontSize: isMobile ? 26 : 30,
            fontWeight: FontWeight.w700,
            color: palette.text,
            letterSpacing: -0.6,
            height: 1.15,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _sessionLocked
              ? (_isPinLogin
                    ? 'Enter your 4-digit PIN to unlock your session.'
                    : 'Sign in again to unlock your session.')
              : 'Sign in to securely access your clinic workspace.',
          style: TextStyle(color: palette.muted, fontSize: 16, height: 1.45),
        ),
        SizedBox(height: isMobile ? 24 : 28),

        // Session locked banner if returning user
        if ((_isPinLogin || _sessionLocked) && _lastUserEmail != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: palette.accentSubtle,
              borderRadius: AppRadius.roundedMd,
            ),
            child: Row(
              children: [
                Icon(
                  _sessionLocked ? Icons.lock_outline : Icons.person_outline,
                  color: palette.accent,
                  size: 18,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _sessionLocked ? 'Locked session' : 'Current account',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: palette.accent,
                        ),
                      ),
                      Text(
                        _lastUserEmail!,
                        style: TextStyle(
                          color: palette.text,
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],

        if (!_isPinLogin) ...[
          if (!_sessionLocked) ...[
            _labeledField(
              palette,
              'Gmail Address',
              TextField(
                controller: _emailController,
                focusNode: _emailFocusNode,
                scrollPadding: const EdgeInsets.only(bottom: 120),
                style: inputStyle,
                cursorColor: palette.accent,
                decoration: _fieldDecoration(
                  palette,
                  icon: Icons.mail_outline_rounded,
                  hint: 'Enter your Gmail',
                  error: _emailError,
                ),
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [
                  AutofillHints.username,
                  AutofillHints.email,
                ],
                autocorrect: false,
                textCapitalization: TextCapitalization.none,
                textInputAction: TextInputAction.next,
                onChanged: (_) {
                  if (_emailError != null || _error != null) {
                    setState(() {
                      _emailError = null;
                      _error = null;
                    });
                  }
                  unawaited(_refreshTermsAcceptance(_emailController.text));
                },
                onSubmitted: (_) => _submitFromEmailField(),
              ),
            ),
            const SizedBox(height: 16),
          ],
          _labeledField(
            palette,
            'Password',
            TextField(
              controller: _passwordController,
              focusNode: _passwordFocusNode,
              scrollPadding: const EdgeInsets.only(bottom: 120),
              style: inputStyle,
              cursorColor: palette.accent,
              decoration: _fieldDecoration(
                palette,
                icon: Icons.lock_outline_rounded,
                hint: 'Enter your password',
                error: _passwordFieldError,
                suffix: IconButton(
                  tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 20,
                    color: palette.muted,
                  ),
                  onPressed: () {
                    setState(() {
                      _obscurePassword = !_obscurePassword;
                    });
                  },
                ),
              ),
              autofillHints: const [AutofillHints.password],
              autocorrect: false,
              enableSuggestions: false,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
              onChanged: (_) {
                if (_passwordFieldError != null || _error != null) {
                  setState(() {
                    _passwordFieldError = null;
                    _error = null;
                  });
                }
              },
              onSubmitted: (_) => _submitLogin(),
            ),
          ),
          if (_isCapsLockOn) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.keyboard_capslock, size: 16, color: palette.warning),
                const SizedBox(width: 6),
                Text(
                  'Caps Lock is on',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: palette.warning,
                  ),
                ),
              ],
            ),
          ],
          if (_sessionLocked && !_pinLoginAvailable) ...[
            const SizedBox(height: 8),
            Text(
              'Tip: Enable a PIN in Settings for faster unlock next time.',
              style: TextStyle(color: palette.muted, fontSize: 14),
            ),
          ],
        ] else ...[
          _labeledField(
            palette,
            '4-digit PIN',
            TextField(
              controller: _pinController,
              focusNode: _pinFocusNode,
              scrollPadding: const EdgeInsets.only(bottom: 120),
              style: inputStyle.copyWith(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                letterSpacing: 8,
              ),
              cursorColor: palette.accent,
              decoration: _fieldDecoration(
                palette,
                icon: Icons.pin_outlined,
                hint: 'Enter 4-digit PIN',
                error: _pinFieldError,
                suffix: IconButton(
                  tooltip: _obscurePin ? 'Show PIN' : 'Hide PIN',
                  icon: Icon(
                    _obscurePin
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 20,
                    color: palette.muted,
                  ),
                  onPressed: () {
                    setState(() {
                      _obscurePin = !_obscurePin;
                    });
                  },
                ),
              ).copyWith(counterText: ''),
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              keyboardType: TextInputType.number,
              maxLength: 4,
              obscureText: _obscurePin,
              textInputAction: TextInputAction.done,
              onChanged: (_) {
                if (_pinFieldError != null || _error != null) {
                  setState(() {
                    _pinFieldError = null;
                    _error = null;
                  });
                }
              },
              onSubmitted: (_) => _submitLogin(),
            ),
          ),
        ],

        const SizedBox(height: 14),

        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            InkWell(
              borderRadius: AppRadius.roundedSm,
              onTap: () => toggleRememberMe(),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: Checkbox(
                        key: const ValueKey('remember-me-checkbox'),
                        value: _rememberMe,
                        activeColor: palette.accent,
                        checkColor: palette.onAccent,
                        side: BorderSide(color: palette.hint, width: 1.3),
                        onChanged: toggleRememberMe,
                        shape: const RoundedRectangleBorder(
                          borderRadius: AppRadius.roundedXs,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Remember Me',
                      style: TextStyle(
                        color: palette.text,
                        fontWeight: FontWeight.w500,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            TextButton(
              onPressed: () => _showForgotPasswordDialog(context),
              style: linkStyle,
              child: const Text('Forgot Password?'),
            ),
          ],
        ),

        const SizedBox(height: 10),
        _buildTermsAcceptance(palette, linkStyle),

        if (_error != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: palette.errorBg,
              borderRadius: AppRadius.roundedMd,
              border: Border.all(color: palette.errorBorder),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  color: palette.error,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: palette.error,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 20),

        SizedBox(
          height: 48,
          child: FilledButton(
            onPressed: _isLoading ? null : _login,
            style: FilledButton.styleFrom(
              backgroundColor: palette.accent,
              foregroundColor: palette.onAccent,
              disabledBackgroundColor: palette.accent.withValues(alpha: 0.55),
              disabledForegroundColor: palette.onAccent,
              shape: const RoundedRectangleBorder(
                borderRadius: AppRadius.roundedMd,
              ),
              textStyle: const TextStyle(
                fontFamily: AppType.family,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_isLoading) ...[
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: palette.onAccent,
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Flexible(
                  child: Text(
                    _isLoading
                        ? 'Signing in...'
                        : _sessionLocked
                        ? (_isPinLogin ? 'Unlock with PIN' : 'Unlock session')
                        : (_isPinLogin
                              ? 'Continue with PIN'
                              : 'Sign in securely'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),

        if (showAlternatives) ...[
          SizedBox(height: isTall ? 24 : 18),
          Row(
            children: [
              Expanded(child: Divider(color: palette.border)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'Other ways to sign in',
                  style: TextStyle(color: palette.muted, fontSize: 14),
                ),
              ),
              Expanded(child: Divider(color: palette.border)),
            ],
          ),
          const SizedBox(height: 14),
          if (_pinLoginAvailable) ...[
            _buildAlternativeButton(
              palette,
              icon: _isPinLogin ? Icons.password_rounded : Icons.pin_outlined,
              label: _isPinLogin ? 'Use Password' : 'Use PIN',
              onPressed: _isLoading
                  ? null
                  : () {
                      setState(() {
                        _isPinLogin = !_isPinLogin;
                        _error = null;
                        _emailError = null;
                        _passwordFieldError = null;
                        _pinFieldError = null;
                      });
                    },
            ),
            const SizedBox(height: 8),
          ],
          if (_canCheckBiometrics) ...[
            _buildAlternativeButton(
              palette,
              icon: Icons.fingerprint_rounded,
              label: 'Use Biometrics / Windows Hello',
              onPressed: _isLoading ? null : _loginWithBiometrics,
            ),
            const SizedBox(height: 8),
          ],
          if (_sessionLocked)
            TextButton.icon(
              onPressed: _isLoading ? null : _switchUser,
              style: linkStyle.copyWith(
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(vertical: 10),
                ),
              ),
              icon: const Icon(Icons.switch_account_outlined, size: 18),
              label: const Text('Sign in as a different user'),
            ),
        ],

        SizedBox(height: isTall ? 28 : 20),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Trouble signing in?',
              style: TextStyle(color: palette.muted, fontSize: 14),
            ),
            TextButton(
              onPressed: () => _showNeedHelpDialog(context),
              style: linkStyle,
              child: const Text('Need Help?'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAlternativeButton(
    _LoginPalette palette, {
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      style: OutlinedButton.styleFrom(
        foregroundColor: palette.text,
        minimumSize: const Size.fromHeight(46),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.roundedMd),
        side: BorderSide(color: palette.border),
        textStyle: const TextStyle(
          fontFamily: AppType.family,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildFooter(BuildContext context, _LoginPalette palette) {
    final settings =
        ref.watch(systemSettingsProvider).valueOrNull ?? const SystemSettings();
    final orgName = settings.organizationName.isNotEmpty
        ? settings.organizationName
        : 'Madrid Rural Health Unit';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark
        ? AppColors.textSecondary
        : Colors.white.withValues(alpha: 0.92);
    final iconColor = isDark
        ? AppColors.textSecondary
        : Colors.white.withValues(alpha: 0.85);
    final style = TextStyle(color: textColor, fontSize: 13, height: 1.4);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.verified_user_outlined, size: 14, color: iconColor),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'RA 10173 compliant. Access is role-restricted and audited.',
                textAlign: TextAlign.center,
                style: style,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          '© 2026 $orgName. All Rights Reserved.',
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
      ],
    );
  }

  void _showNeedHelpDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AppFormDialog(
        title: 'Login Assistance',
        subtitle: 'Healthcare Provider Security',
        icon: Icons.help_outline,
        maxWidth: 460,
        content: const Text(
          'Contact your Rural Health Unit administrator to create, unlock, or reset an account. '
          'For security, MedSentry does not display account credentials in the application.',
          style: TextStyle(height: 1.5),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Understood'),
          ),
        ],
      ),
    );
  }

  void _showForgotPasswordDialog(BuildContext context) {
    final emailController = TextEditingController(
      text: _emailController.text.trim(),
    );
    final formKey = GlobalKey<FormState>();
    var isLoading = false;
    var emailSent = false;
    String? errorMessage;

    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AppFormDialog(
          title: emailSent ? 'Check your email' : 'Reset your password',
          subtitle: 'Account recovery',
          icon: Icons.lock_reset_rounded,
          maxWidth: 460,
          isLoading: isLoading,
          content: emailSent
              ? const Text(
                  'If an account exists, a reset link has been sent.',
                  style: TextStyle(height: 1.5),
                )
              : Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Enter the email address linked to your account.',
                        style: TextStyle(height: 1.5),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        key: const ValueKey('password-reset-email'),
                        controller: emailController,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.done,
                        autofillHints: const [AutofillHints.email],
                        decoration: const InputDecoration(
                          labelText: 'Gmail address',
                          hintText: 'Enter your Gmail address',
                          prefixIcon: Icon(Icons.email_outlined),
                        ),
                        validator: (value) {
                          final email = value?.trim() ?? '';
                          if (!RegExp(
                            r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                          ).hasMatch(email)) {
                            return 'Enter a valid email address.';
                          }
                          return null;
                        },
                      ),
                      if (errorMessage != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          errorMessage!,
                          style: TextStyle(
                            color: Theme.of(dialogContext).colorScheme.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
          actions: emailSent
              ? [
                  FilledButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('Done'),
                  ),
                ]
              : [
                  TextButton(
                    onPressed: isLoading
                        ? null
                        : () => Navigator.pop(dialogContext),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: isLoading
                        ? null
                        : () async {
                            if (!formKey.currentState!.validate()) return;
                            setDialogState(() {
                              isLoading = true;
                              errorMessage = null;
                            });
                            try {
                              await ref
                                  .read(authRepositoryProvider)
                                  .requestPasswordReset(
                                    emailController.text.trim().toLowerCase(),
                                    redirectTo: Uri.base
                                        .resolve('/reset-password')
                                        .toString(),
                                  );
                              if (!dialogContext.mounted) return;
                              setDialogState(() => emailSent = true);
                            } catch (error) {
                              debugPrint(
                                'Password reset email request failed: $error',
                              );
                              if (!dialogContext.mounted) return;
                              setDialogState(() {
                                errorMessage =
                                    'Could not send the reset link. Please try again.';
                              });
                            } finally {
                              if (dialogContext.mounted) {
                                setDialogState(() => isLoading = false);
                              }
                            }
                          },
                    child: isLoading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Send reset link'),
                  ),
                ],
        ),
      ),
    ).whenComplete(emailController.dispose);
  }
}

/// Light and dark colors for the sign-in screen, built on the app's design
/// tokens. Every text/background pair meets WCAG AA.
class _LoginPalette {
  const _LoginPalette({
    required this.surface,
    required this.card,
    required this.field,
    required this.border,
    required this.text,
    required this.muted,
    required this.hint,
    required this.accent,
    required this.onAccent,
    required this.accentSubtle,
    required this.error,
    required this.errorBg,
    required this.errorBorder,
    required this.warning,
  });

  final Color surface;
  final Color card;
  final Color field;
  final Color border;
  final Color text;
  final Color muted;
  final Color hint;
  final Color accent;
  final Color onAccent;
  final Color accentSubtle;
  final Color error;
  final Color errorBg;
  final Color errorBorder;
  final Color warning;

  static const light = _LoginPalette(
    surface: AppColors.lightAppBackground,
    card: AppColors.lightCardSurface,
    field: AppColors.lightCardSurface,
    border: AppColors.lightBorderActive,
    text: AppColors.lightTextPrimary,
    muted: AppColors.lightTextSecondary,
    hint: AppColors.lightTextSecondary,
    accent: AppColors.primaryEmeraldDark,
    onAccent: AppColors.lightAppBackground,
    accentSubtle: Color(0x141D5C45),
    error: Color(0xFFA12C22),
    errorBg: Color(0xFFF8E1DD),
    errorBorder: Color(0xFFE2A79F),
    warning: Color(0xFF8A5A00),
  );

  static const dark = _LoginPalette(
    surface: AppColors.appBackground,
    card: AppColors.cardSurface,
    field: AppColors.inputSurface,
    border: AppColors.borderActive,
    text: AppColors.textPrimary,
    muted: Color(0xFFB4B8C0),
    hint: AppColors.textSecondary,
    accent: AppColors.primaryEmerald,
    onAccent: AppColors.textOnEmerald,
    accentSubtle: AppColors.primaryEmeraldSubtle,
    error: AppColors.critical,
    errorBg: AppColors.criticalBg,
    errorBorder: AppColors.criticalBorder,
    warning: Color(0xFFFBBF24),
  );

  static _LoginPalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}
