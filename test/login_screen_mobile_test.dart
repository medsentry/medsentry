import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:medsentry/src/database/simple_database.dart';
import 'package:medsentry/src/database/storage/storage_interface.dart';
import 'package:medsentry/src/models/login_challenge.dart';
import 'package:medsentry/src/models/system_settings.dart';
import 'package:medsentry/src/models/user.dart';
import 'package:medsentry/src/providers/providers.dart';
import 'package:medsentry/src/repositories/auth_repository.dart';
import 'package:medsentry/src/screens/login_screen.dart';
import 'package:medsentry/src/services/audit_service.dart';
import 'package:medsentry/src/services/terms_acceptance_service.dart';
import 'package:medsentry/src/utils/biometric_auth/biometric_auth_interface.dart';
import 'package:medsentry/src/widgets/system_logo.dart';
import 'package:medsentry/src/widgets/terms_document_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toastification/toastification.dart';

class _TestAuthRepository extends AuthRepository {
  _TestAuthRepository(SimpleDatabase db) : super(db, AuditService(db));

  User? user;
  bool locked = false;
  bool pinAvailable = false;
  bool otpRequired = false;
  int passwordAttempts = 0;
  int pinAttempts = 0;
  int biometricAttempts = 0;
  int otpAttempts = 0;
  final passwordResetRequests = <({String email, String redirectTo})>[];

  @override
  Future<void> ensureDefaultAccounts({bool force = false}) async {}

  @override
  Future<bool> isSessionLocked() async => locked;

  @override
  Future<bool> isPinLoginAvailable() async => pinAvailable;

  @override
  Future<String?> getLastLoggedInUserEmail() async => user?.email;

  @override
  Future<LoginResult> beginLogin(String email, String password) async {
    passwordAttempts++;
    final currentUser = user;
    if (currentUser == null) return const LoginFailure('Unknown test account.');
    if (otpRequired) {
      final now = DateTime.now();
      return LoginOtpRequired(
        OtpChallenge(
          email: currentUser.email,
          maskedEmail: OtpChallenge.maskEmail(currentUser.email),
          expiresAt: now.add(const Duration(minutes: 5)),
          resendAvailableAt: now,
        ),
      );
    }
    return LoginSuccess(currentUser);
  }

  @override
  Future<void> requestPasswordReset(
    String email, {
    required String redirectTo,
  }) async {
    passwordResetRequests.add((email: email, redirectTo: redirectTo));
  }

  @override
  Future<OtpVerifyResult> verifyLoginOtp(
    OtpChallenge challenge,
    String code,
  ) async {
    otpAttempts++;
    final currentUser = user;
    return currentUser == null
        ? const OtpRejected('Unknown test account.')
        : OtpVerified(currentUser);
  }

  @override
  Future<User?> loginWithPin(String pin) async {
    pinAttempts++;
    return user;
  }

  @override
  Future<User?> loginWithBiometrics() async {
    biometricAttempts++;
    return user;
  }

  @override
  Future<void> logout() async {}
}

class _MemoryTermsAcceptanceService extends TermsAcceptanceService {
  _MemoryTermsAcceptanceService(super.database);

  final acceptedUserIds = <String>{};
  int recordAcceptanceCalls = 0;

  @override
  Future<bool> hasAcceptedCurrent(String userId) async =>
      acceptedUserIds.contains(userId);

  @override
  Future<void> recordAcceptance(String userId) async {
    recordAcceptanceCalls++;
    acceptedUserIds.add(userId);
  }
}

class _FailingTermsAcceptanceService extends _MemoryTermsAcceptanceService {
  _FailingTermsAcceptanceService(super.database);

  int failedWritesRemaining = 1;

  @override
  Future<void> recordAcceptance(String userId) async {
    recordAcceptanceCalls++;
    if (failedWritesRemaining > 0) {
      failedWritesRemaining--;
      throw StateError('Local acceptance write failed.');
    }
    acceptedUserIds.add(userId);
  }
}

class _AcceptedTermsService extends _MemoryTermsAcceptanceService {
  _AcceptedTermsService(super.database);

  @override
  Future<bool> hasAcceptedCurrentForEmail(String email) async => true;
}

class _TestBiometricAuthService implements BiometricAuthService {
  int authenticateCalls = 0;

  @override
  Future<bool> canCheckBiometrics() async => true;

  @override
  Future<bool> authenticate({required String reason}) async {
    authenticateCalls++;
    return true;
  }
}

class _MemoryDatabaseStorage implements DatabaseStorage {
  String? _store;

  @override
  Future<String?> readStore() async => _store;

  @override
  Future<void> writeStore(String jsonString) async {
    _store = jsonString;
  }

  @override
  Future<String> createBackup(String jsonString, {String? passphrase}) async =>
      jsonString;

  @override
  void setCustomStoreFile(dynamic file) {}
}

final _testSystemSettingsProvider = StateProvider<SystemSettings>(
  (ref) => const SystemSettings(),
);

double _contrastRatio(Color first, Color second) {
  final firstLuminance = first.computeLuminance();
  final secondLuminance = second.computeLuminance();
  final lighter = firstLuminance > secondLuminance
      ? firstLuminance
      : secondLuminance;
  final darker = firstLuminance > secondLuminance
      ? secondLuminance
      : firstLuminance;
  return (lighter + 0.05) / (darker + 0.05);
}

void _useMobileViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() => tester.view.resetPhysicalSize());
}

void main() {
  late SimpleDatabase db;
  late _TestAuthRepository authRepo;
  GoRouter? testRouter;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    db = SimpleDatabase.withStorageForTesting(_MemoryDatabaseStorage());
    await db.getRememberMe();
    await db.getRememberedEmail();
    authRepo = _TestAuthRepository(db);
  });

  tearDown(() async {
    testRouter?.dispose();
    testRouter = null;
  });

  Widget createSubject({
    SystemSettings? systemSettings,
    bool locked = false,
    bool routed = false,
    TermsAcceptanceService? termsService,
    BiometricAuthService? biometricAuth,
  }) {
    final acceptanceService = termsService ?? TermsAcceptanceService(db);
    final loginScreen = LoginScreen(
      locked: locked,
      biometricAuth: biometricAuth,
    );
    final Widget app;
    if (routed) {
      testRouter = GoRouter(
        initialLocation: '/login',
        routes: [
          GoRoute(path: '/login', builder: (context, state) => loginScreen),
          GoRoute(
            path: '/dashboard',
            builder: (context, state) {
              final userId = authRepo.user?.id;
              return FutureBuilder<bool>(
                future: userId == null
                    ? Future.value(false)
                    : acceptanceService.hasAcceptedCurrent(userId),
                builder: (context, snapshot) => Scaffold(
                  body: Text(
                    snapshot.data == true
                        ? 'Signed-in home'
                        : 'Missing terms acceptance',
                  ),
                ),
              );
            },
          ),
        ],
      );
      app = MaterialApp.router(routerConfig: testRouter);
    } else {
      app = MaterialApp(home: loginScreen);
    }

    return ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        authRepositoryProvider.overrideWithValue(authRepo),
        termsAcceptanceServiceProvider.overrideWithValue(
          termsService ?? TermsAcceptanceService(db),
        ),
        _testSystemSettingsProvider.overrideWith(
          (ref) =>
              systemSettings ??
              const SystemSettings(
                appName: 'MedSentry RHU',
                organizationName: 'Rural Health Unit',
              ),
        ),
        systemSettingsProvider.overrideWith(
          (ref) => Future.value(ref.watch(_testSystemSettingsProvider)),
        ),
      ],
      child: ToastificationWrapper(child: app),
    );
  }

  User staffUser() => User(
    id: 'staff-terms-test',
    email: 'staff.terms@example.com',
    firstName: 'Maria',
    lastName: 'Santos',
    role: UserRole.staff,
    clinicId: 'clinic-terms-test',
    isActive: true,
    pinEnabled: false,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );

  User pinUser() => User(
    id: 'admin-terms-test',
    email: 'admin.terms@example.com',
    firstName: 'RHU',
    lastName: 'Admin',
    role: UserRole.superAdmin,
    isActive: true,
    pinEnabled: true,
    pinHash: 'test-hash',
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );

  testWidgets(
    'renders cleanly on standard mobile portrait (390x844) without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(createSubject());
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('MedSentry RHU'), findsOneWidget);
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Gmail Address'), findsOneWidget);
      expect(find.text('Password'), findsOneWidget);
      expect(find.text('Remember Me'), findsOneWidget);
      expect(find.text('Sign in securely'), findsOneWidget);
      expect(find.textContaining('All Rights Reserved'), findsOneWidget);

      final loginCard = tester.getRect(
        find.byKey(const ValueKey('login-form-card')),
      );
      expect(loginCard.center.dx, closeTo(195, 1));
      expect(loginCard.top, greaterThan(0));
    },
  );

  testWidgets('forgot password asks for an email to send a reset link', (
    tester,
  ) async {
    await tester.pumpWidget(createSubject());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Forgot Password?'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('password-reset-email')), findsOneWidget);
    expect(find.text('Send reset link'), findsOneWidget);
  });

  testWidgets(
    'forgot password sends a recovery link without exposing account existence',
    (tester) async {
      await tester.pumpWidget(createSubject());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Forgot Password?'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('password-reset-email')),
        '  Manager@Example.com ',
      );
      await tester.tap(find.text('Send reset link'));
      await tester.pumpAndSettle();

      expect(authRepo.passwordResetRequests, hasLength(1));
      expect(
        authRepo.passwordResetRequests.single.email,
        'manager@example.com',
      );
      expect(
        authRepo.passwordResetRequests.single.redirectTo,
        endsWith('/reset-password'),
      );
      expect(
        find.text('If an account exists, a reset link has been sent.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'forgot password rejects an invalid email before requesting a link',
    (tester) async {
      await tester.pumpWidget(createSubject());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Forgot Password?'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('password-reset-email')),
        'not-an-email',
      );
      await tester.tap(find.text('Send reset link'));
      await tester.pumpAndSettle();

      expect(find.text('Enter a valid email address.'), findsOneWidget);
      expect(authRepo.passwordResetRequests, isEmpty);
    },
  );

  testWidgets('centers sign-in fields in the whole desktop window', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(createSubject());
    await tester.pumpAndSettle();

    final loginCard = tester.getRect(
      find.byKey(const ValueKey('login-form-card')),
    );
    expect(loginCard.center.dx, closeTo(720, 1));
    expect(loginCard.center.dy, closeTo(450, 1));
  });

  testWidgets('shows the clinic photo as a full-screen login background', (
    tester,
  ) async {
    await tester.pumpWidget(createSubject());
    await tester.pumpAndSettle();

    final background = tester.widget<Image>(
      find.byKey(const ValueKey('login-background-image')),
    );

    expect(
      (background.image as AssetImage).assetName,
      'assets/images/rhu_background.jpg',
    );
    expect(background.fit, BoxFit.cover);
  });

  testWidgets('uses high-contrast supporting text in light mode', (
    tester,
  ) async {
    await tester.pumpWidget(createSubject());
    await tester.pumpAndSettle();

    final supportingText = tester.widget<Text>(
      find.text('Sign in to securely access your clinic workspace.'),
    );
    final emailField = tester.widget<TextField>(find.byType(TextField).first);
    final supportingTextColor = supportingText.style!.color!;
    final hintColor = emailField.decoration!.hintStyle!.color!;

    expect(
      _contrastRatio(supportingTextColor, Colors.white),
      greaterThanOrEqualTo(7),
    );
    expect(_contrastRatio(hintColor, Colors.white), greaterThanOrEqualTo(7));
  });

  testWidgets('shows the updated system logo on the login screen immediately', (
    tester,
  ) async {
    const initialSettings = SystemSettings(
      appName: 'MedSentry RHU',
      organizationName: 'Rural Health Unit',
      logoDataUri: 'data:image/png;base64,aGVsbG8=',
    );
    const updatedLogo = 'data:image/png;base64,dXBkYXRlZA==';

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(createSubject(systemSettings: initialSettings));
    await tester.pump();
    await tester.pump();

    expect(
      tester.widget<SystemLogo>(find.byType(SystemLogo)).dataUri,
      initialSettings.logoDataUri,
    );

    final container = ProviderScope.containerOf(
      tester.element(find.byType(LoginScreen)),
    );
    container.read(_testSystemSettingsProvider.notifier).state = initialSettings
        .copyWith(logoDataUri: updatedLogo);
    await tester.pump();
    await tester.pump();

    expect(
      tester.widget<SystemLogo>(find.byType(SystemLogo)).dataUri,
      updatedLogo,
    );
  });

  testWidgets(
    'renders cleanly on narrow mobile portrait (320x568) without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(createSubject());
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Sign in securely'), findsOneWidget);
    },
  );

  testWidgets('renders cleanly when mobile soft keyboard opens (390x420)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 420);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(createSubject());
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);

    // Scrollable content should be present and scroll without issue
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -100),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('hides the footer while the soft keyboard is open', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());
    addTearDown(() => tester.view.resetViewInsets());

    await tester.pumpWidget(createSubject());
    await tester.pumpAndSettle();
    expect(find.textContaining('All Rights Reserved'), findsOneWidget);

    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    expect(find.textContaining('All Rights Reserved'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping Remember Me label toggles checkbox on mobile', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(createSubject());
    await tester.pumpAndSettle();

    final checkboxFinder = find.byKey(const ValueKey('remember-me-checkbox'));
    expect(checkboxFinder, findsOneWidget);
    Checkbox checkbox = tester.widget(checkboxFinder);
    // SimpleDatabase defaults remember_me to true
    expect(checkbox.value, isTrue);

    // Tap on the label text to uncheck
    await tester.tap(find.text('Remember Me'));
    await tester.pumpAndSettle();

    checkbox = tester.widget(checkboxFinder);
    expect(checkbox.value, isFalse);

    // Tap again to re-check
    await tester.tap(find.text('Remember Me'));
    await tester.pumpAndSettle();

    checkbox = tester.widget(checkboxFinder);
    expect(checkbox.value, isTrue);
  });

  testWidgets('password_login_requires_terms_acceptance', (tester) async {
    _useMobileViewport(tester);
    final user = staffUser();
    authRepo.user = user;

    await tester.pumpWidget(createSubject(routed: true));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), user.email);
    await tester.enterText(find.byType(TextField).at(1), 'Secret123!');
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Sign in securely'));
    await tester.tap(find.text('Sign in securely'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(authRepo.passwordAttempts, 0);
    expect(
      find.byKey(const ValueKey('terms-acceptance-checkbox')),
      findsOneWidget,
    );
  });

  testWidgets(
    'password_login_write_failure_does_not_publish_user_or_navigate',
    (tester) async {
      _useMobileViewport(tester);
      final user = staffUser();
      final termsService = _FailingTermsAcceptanceService(db);
      authRepo.user = user;

      await tester.pumpWidget(
        createSubject(routed: true, termsService: termsService),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), user.email);
      await tester.enterText(find.byType(TextField).at(1), 'Secret123!');
      await tester.pumpAndSettle();

      final consentCheckbox = find.byKey(
        const ValueKey('terms-acceptance-checkbox'),
      );
      await tester.ensureVisible(consentCheckbox);
      await tester.tap(consentCheckbox);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Sign in securely'));
      await tester.tap(find.text('Sign in securely'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(LoginScreen)),
      );
      expect(termsService.recordAcceptanceCalls, 1);
      expect(container.read(currentUserProvider), isNull);
      expect(find.text('Signed-in home'), findsNothing);
      expect(find.text('Sign in securely'), findsOneWidget);
      expect(
        find.text(
          'Your Terms and Conditions acceptance could not be saved. '
          'Please try again.',
        ),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets('pin_login_requires_terms_acceptance', (tester) async {
    tester.view.physicalSize = const Size(700, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());
    final user = pinUser();
    authRepo
      ..user = user
      ..locked = true
      ..pinAvailable = true;

    await tester.pumpWidget(createSubject(locked: true));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<LoginScreen>(find.byType(LoginScreen)).locked, isTrue);
    expect(find.text('Screen Locked'), findsOneWidget);
    expect(find.text('4-digit PIN'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '1234');
    await tester.tap(find.text('Unlock with PIN'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(authRepo.pinAttempts, 0);
    expect(
      find.byKey(const ValueKey('terms-acceptance-checkbox')),
      findsOneWidget,
    );
  });

  testWidgets('pin_login_write_failure_does_not_publish_user_or_navigate', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(700, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());
    final user = pinUser();
    final termsService = _FailingTermsAcceptanceService(db);
    authRepo
      ..user = user
      ..locked = true
      ..pinAvailable = true;

    await tester.pumpWidget(
      createSubject(locked: true, routed: true, termsService: termsService),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    final consentCheckbox = find.byKey(
      const ValueKey('terms-acceptance-checkbox'),
    );
    await tester.ensureVisible(consentCheckbox);
    await tester.tap(consentCheckbox);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '1234');
    await tester.tap(find.text('Unlock with PIN'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(LoginScreen)),
    );
    expect(authRepo.pinAttempts, 1);
    expect(termsService.recordAcceptanceCalls, 1);
    expect(container.read(currentUserProvider), isNull);
    expect(find.text('Signed-in home'), findsNothing);
    expect(find.textContaining('Login failed:'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('biometric_login_requires_terms_acceptance', (tester) async {
    tester.view.physicalSize = const Size(700, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());
    authRepo
      ..user = pinUser()
      ..locked = true
      ..pinAvailable = true;
    final biometric = _TestBiometricAuthService();

    await tester.pumpWidget(
      createSubject(locked: true, biometricAuth: biometric),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use Biometrics / Windows Hello'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(
      find.byKey(const ValueKey('terms-acceptance-checkbox')),
      findsOneWidget,
    );
    expect(biometric.authenticateCalls, 0);
    expect(authRepo.biometricAttempts, 0);
  });

  testWidgets(
    'biometric_login_write_failure_does_not_publish_user_or_navigate',
    (tester) async {
      tester.view.physicalSize = const Size(700, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());
      final user = pinUser();
      final termsService = _FailingTermsAcceptanceService(db);
      final biometric = _TestBiometricAuthService();
      authRepo
        ..user = user
        ..locked = true
        ..pinAvailable = true;

      await tester.pumpWidget(
        createSubject(
          locked: true,
          routed: true,
          termsService: termsService,
          biometricAuth: biometric,
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      final consentCheckbox = find.byKey(
        const ValueKey('terms-acceptance-checkbox'),
      );
      await tester.ensureVisible(consentCheckbox);
      await tester.tap(consentCheckbox);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use Biometrics / Windows Hello'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(LoginScreen)),
      );
      expect(biometric.authenticateCalls, 1);
      expect(authRepo.biometricAttempts, 1);
      expect(termsService.recordAcceptanceCalls, 1);
      expect(container.read(currentUserProvider), isNull);
      expect(find.text('Signed-in home'), findsNothing);
      expect(
        find.textContaining('Biometric authentication error:'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets('otp_login_records_acceptance_before_completing_sign_in', (
    tester,
  ) async {
    _useMobileViewport(tester);
    final termsService = _MemoryTermsAcceptanceService(db);
    authRepo
      ..user = staffUser()
      ..otpRequired = true;
    await tester.runAsync(() => db.setRememberMe(false));

    await tester.pumpWidget(
      createSubject(routed: true, termsService: termsService),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Remember Me'));
    await tester.tap(find.text('Remember Me'));
    await tester.pump();
    await tester.pump();
    await tester.enterText(find.byType(TextField).at(0), authRepo.user!.email);
    await tester.enterText(find.byType(TextField).at(1), 'Secret123!');
    expect(
      tester
          .widget<Checkbox>(find.byKey(const ValueKey('remember-me-checkbox')))
          .value,
      isFalse,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('terms-acceptance-checkbox')),
    );
    await tester.tap(find.byKey(const ValueKey('terms-acceptance-checkbox')));
    await tester.pump();
    expect(
      tester
          .widget<Checkbox>(
            find.byKey(const ValueKey('terms-acceptance-checkbox')),
          )
          .value,
      isTrue,
    );
    await tester.ensureVisible(find.text('Sign in securely'));
    await tester.tap(find.text('Sign in securely'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Check your email'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '123456');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    final otpAttempts = authRepo.otpAttempts;
    final accepted = termsService.acceptedUserIds.contains(authRepo.user!.id);
    final acceptanceCalls = termsService.recordAcceptanceCalls;
    final homeVisible = find.text('Signed-in home').evaluate().isNotEmpty;
    expect(otpAttempts, 1);
    expect(acceptanceCalls, 1);
    expect(accepted, isTrue);
    expect(homeVisible, isTrue);
  });

  testWidgets('otp_login_write_failure_does_not_publish_user_or_navigate', (
    tester,
  ) async {
    _useMobileViewport(tester);
    final user = staffUser();
    final termsService = _FailingTermsAcceptanceService(db);
    authRepo
      ..user = user
      ..otpRequired = true;
    await tester.runAsync(() => db.setRememberMe(false));

    await tester.pumpWidget(
      createSubject(routed: true, termsService: termsService),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), user.email);
    await tester.enterText(find.byType(TextField).at(1), 'Secret123!');
    await tester.pumpAndSettle();
    final consentCheckbox = find.byKey(
      const ValueKey('terms-acceptance-checkbox'),
    );
    await tester.ensureVisible(consentCheckbox);
    await tester.tap(consentCheckbox);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Sign in securely'));
    await tester.tap(find.text('Sign in securely'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Check your email'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '123456');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(LoginScreen)),
    );
    expect(authRepo.otpAttempts, 1);
    expect(termsService.recordAcceptanceCalls, 1);
    expect(container.read(currentUserProvider), isNull);
    expect(find.text('Signed-in home'), findsNothing);
    expect(find.text('Sign in securely'), findsOneWidget);
    expect(
      find.text(
        'Your Terms and Conditions acceptance could not be saved. '
        'Please try again.',
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('accepted_current_version_does_not_prompt_again', (tester) async {
    await tester.pumpWidget(
      createSubject(termsService: _AcceptedTermsService(db)),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), staffUser().email);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('terms-acceptance-checkbox')),
      findsNothing,
    );
  });

  testWidgets('terms_link_opens_the_current_policy', (tester) async {
    _useMobileViewport(tester);
    await tester.pumpWidget(createSubject());
    await tester.pumpAndSettle();

    await tester.tap(find.text('View Terms and Conditions'));
    await tester.pumpAndSettle();

    expect(find.text('Draft for RHU review — not approved'), findsOneWidget);
    expect(find.byType(TermsDocumentView), findsOneWidget);
  });
}
