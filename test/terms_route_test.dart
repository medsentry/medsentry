import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:medsentry/src/database/simple_database.dart';
import 'package:medsentry/src/database/storage/storage_interface.dart';
import 'package:medsentry/src/models/certificate_verification.dart';
import 'package:medsentry/src/models/system_settings.dart';
import 'package:medsentry/src/models/user.dart';
import 'package:medsentry/src/navigation/navigation_memory.dart';
import 'package:medsentry/src/providers/providers.dart';
import 'package:medsentry/src/repositories/auth_repository.dart';
import 'package:medsentry/src/routing/app_router.dart';
import 'package:medsentry/src/services/audit_service.dart';
import 'package:medsentry/src/services/certificate_verification_service.dart';
import 'package:medsentry/src/services/terms_acceptance_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;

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

class _RouteAuthRepository extends AuthRepository {
  _RouteAuthRepository(SimpleDatabase database, this.restoredUser)
    : super(database, AuditService(database));

  final User restoredUser;
  bool signedOut = false;
  bool recoverySession = false;
  int logoutCalls = 0;
  String? updatedPassword;

  @override
  Future<User?> getCurrentUser() async => signedOut ? null : restoredUser;

  @override
  Future<void> logout() async {
    signedOut = true;
    logoutCalls++;
  }

  @override
  bool get hasPasswordRecoverySession => recoverySession;

  @override
  Future<void> completePasswordRecovery(String newPassword) async {
    updatedPassword = newPassword;
    recoverySession = false;
  }

  @override
  Future<void> ensureDefaultAccounts({bool force = false}) async {}

  @override
  Future<bool> isSessionLocked() async => false;

  @override
  Future<bool> isPinLoginAvailable() async => false;

  @override
  Future<String?> getLastLoggedInUserEmail() async => restoredUser.email;
}

class _RouteTermsAcceptanceService extends TermsAcceptanceService {
  _RouteTermsAcceptanceService(super.database);

  bool accepted = false;
  bool failChecks = false;
  int failedWritesRemaining = 0;

  @override
  Future<bool> hasAcceptedCurrent(String userId) async {
    if (failChecks) throw StateError('Unable to read local acceptance');
    return accepted;
  }

  @override
  Future<void> recordAcceptance(String userId) async {
    if (failedWritesRemaining > 0) {
      failedWritesRemaining--;
      throw StateError('Unable to save local acceptance');
    }
    accepted = true;
  }
}

class _RouteVerificationService extends CertificateVerificationService {
  _RouteVerificationService._(this.httpClient, SupabaseClient client)
    : super(client);

  factory _RouteVerificationService() {
    final httpClient = MockClient((_) async => http.Response('{}', 200));
    return _RouteVerificationService._(
      httpClient,
      SupabaseClient(
        'http://localhost:54321',
        'test-key',
        httpClient: httpClient,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      ),
    );
  }

  final MockClient httpClient;
  final verifiedTokens = <String>[];

  void dispose() => httpClient.close();

  @override
  Future<CertificateVerificationResult> verify(String token) async {
    verifiedTokens.add(token);
    return const CertificateVerificationResult(
      status: CertificateVerificationStatus.notFound,
    );
  }
}

void main() {
  late SimpleDatabase database;
  late User user;
  late _RouteAuthRepository authRepository;
  late _RouteTermsAcceptanceService termsService;
  ProviderContainer? container;
  GoRouter? router;

  setUp(() {
    NavigationMemory.debugReset();
    database = SimpleDatabase.withStorageForTesting(_MemoryDatabaseStorage());
    user = User(
      id: 'restored-staff',
      email: 'staff@example.com',
      firstName: 'Maria',
      lastName: 'Santos',
      role: UserRole.staff,
      clinicId: 'clinic-1',
      isActive: true,
      pinEnabled: false,
    );
    authRepository = _RouteAuthRepository(database, user);
    termsService = _RouteTermsAcceptanceService(database);
  });

  test('web certificate verification startup preserves its query token', () {
    final initialLocation = appInitialLocationForUri(
      Uri.parse(
        'https://www.medsentryrhu.com/verify?token=22222222-2222-4222-8222-222222222222',
      ),
      isWeb: true,
    );

    expect(
      initialLocation,
      '/verify?token=22222222-2222-4222-8222-222222222222',
    );
  });

  tearDown(() {
    router?.dispose();
    router = null;
    container?.dispose();
    container = null;
    NavigationMemory.debugReset();
  });

  test('web password recovery startup preserves the callback URL', () {
    final initialLocation = appInitialLocationForUri(
      Uri.parse(
        'https://www.medsentryrhu.com/reset-password?code=callback-code#type=recovery',
      ),
      isWeb: true,
    );

    expect(initialLocation, '/reset-password?code=callback-code#type=recovery');
  });

  test('web password recovery startup normalizes a trailing slash', () {
    final initialLocation = appInitialLocationForUri(
      Uri.parse(
        'https://www.medsentryrhu.com/reset-password/?code=callback-code',
      ),
      isWeb: true,
    );

    expect(initialLocation, '/reset-password?code=callback-code');
  });

  test('web startup keeps the login route for other paths', () {
    final initialLocation = appInitialLocationForUri(
      Uri.parse('https://www.medsentryrhu.com/patients'),
      isWeb: true,
    );

    expect(initialLocation, '/login');
  });

  Future<void> mountRouter(
    WidgetTester tester, {
    bool withVerificationService = false,
  }) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() => tester.view.resetPhysicalSize());
    addTearDown(() => tester.view.resetDevicePixelRatio());

    final verificationService = withVerificationService
        ? _RouteVerificationService()
        : null;
    if (verificationService != null) addTearDown(verificationService.dispose);
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(database),
        authRepositoryProvider.overrideWithValue(authRepository),
        termsAcceptanceServiceProvider.overrideWithValue(termsService),
        currentUserProvider.overrideWith((ref) => user),
        syncStatusProvider.overrideWithValue(SyncStatus.offline),
        if (verificationService != null)
          certificateVerificationServiceProvider.overrideWithValue(
            verificationService,
          ),
        systemSettingsProvider.overrideWith(
          (ref) => Future.value(const SystemSettings()),
        ),
      ],
    );
    router = container!.read(appRouterProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container!,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  String currentPath() => router!.routerDelegate.currentConfiguration.uri.path;

  testWidgets('unauthenticated users can open the public verify route', (
    tester,
  ) async {
    await mountRouter(tester, withVerificationService: true);

    authRepository.signedOut = true;
    container!.read(currentUserProvider.notifier).state = null;
    router!.go('/verify?token=22222222-2222-4222-8222-222222222222');
    await tester.pumpAndSettle();

    expect(currentPath(), '/verify');
    expect(
      router!.routerDelegate.currentConfiguration.uri.queryParameters['token'],
      '22222222-2222-4222-8222-222222222222',
    );
    expect(
      find.byKey(const ValueKey('certificate-verification-screen')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('terms-acceptance-screen')), findsNothing);
    expect(find.text('Sign in to MedSentry'), findsNothing);
  });

  testWidgets('restored_session_redirects_to_terms', (tester) async {
    NavigationMemory.debugReset({'nav.last.restored-staff': '/patients'});

    await mountRouter(tester);

    expect(currentPath(), '/terms');
    expect(
      find.byKey(const ValueKey('terms-acceptance-screen')),
      findsOneWidget,
    );
    expect(find.text('Patients'), findsNothing);
  });

  testWidgets('accepting_terms_opens_authorized_home', (tester) async {
    await mountRouter(tester);

    await tester.tap(find.byKey(const ValueKey('terms-acceptance-checkbox')));
    await tester.pump();
    await tester.tap(find.text('Accept and Continue'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(termsService.accepted, isTrue);
    expect(currentPath(), '/dashboard');
  });

  testWidgets('accepted_terms_resume_an_authorized_remembered_location', (
    tester,
  ) async {
    NavigationMemory.debugReset({
      'nav.last.restored-staff': '/dashboard?tab=remembered',
    });
    await mountRouter(tester);

    expect(
      router!
          .routerDelegate
          .currentConfiguration
          .uri
          .queryParameters['continue'],
      '/dashboard?tab=remembered',
    );
    await tester.tap(find.byKey(const ValueKey('terms-acceptance-checkbox')));
    await tester.pump();
    await tester.tap(find.text('Accept and Continue'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(currentPath(), '/dashboard');
    expect(
      router!.routerDelegate.currentConfiguration.uri.queryParameters['tab'],
      'remembered',
    );
  });

  testWidgets('declining_terms_logs_out_and_returns_to_login', (tester) async {
    await mountRouter(tester);

    await tester.tap(find.text('Decline and Sign Out'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(authRepository.logoutCalls, 1);
    expect(container!.read(currentUserProvider), isNull);
    expect(currentPath(), '/login');
    expect(find.byKey(const ValueKey('terms-acceptance-screen')), findsNothing);
  });

  testWidgets('terms_persistence_error_keeps_protected_route_blocked', (
    tester,
  ) async {
    termsService.failedWritesRemaining = 1;
    await mountRouter(tester);

    await tester.tap(find.byKey(const ValueKey('terms-acceptance-checkbox')));
    await tester.pump();
    await tester.tap(find.text('Accept and Continue'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(
      find.textContaining('Unable to save local acceptance'),
      findsOneWidget,
    );
    expect(currentPath(), '/terms');
    expect(termsService.accepted, isFalse);

    await tester.tap(find.text('Retry'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(termsService.accepted, isTrue);
    expect(currentPath(), '/dashboard');
  });

  testWidgets('terms_lookup_error_stays_blocked_until_retry_succeeds', (
    tester,
  ) async {
    termsService.failChecks = true;
    await mountRouter(tester);

    expect(currentPath(), '/terms');
    expect(find.textContaining('Unable to verify'), findsOneWidget);

    termsService.failChecks = false;
    await tester.tap(find.text('Retry'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(currentPath(), '/terms');
    expect(find.textContaining('Unable to verify'), findsNothing);
    expect(
      find.byKey(const ValueKey('terms-acceptance-checkbox')),
      findsOneWidget,
    );
  });

  testWidgets('password recovery route is available without a signed-in user', (
    tester,
  ) async {
    termsService.accepted = true;
    await mountRouter(tester);

    authRepository.signedOut = true;
    container!.read(currentUserProvider.notifier).state = null;
    router!.go('/reset-password');
    await tester.pumpAndSettle();

    expect(find.text('Reset your password'), findsOneWidget);
    expect(find.textContaining('invalid or expired'), findsOneWidget);
  });

  testWidgets('cold start on the password recovery route stays on that route', (
    tester,
  ) async {
    authRepository.signedOut = true;
    authRepository.recoverySession = true;
    tester.binding.platformDispatcher.defaultRouteNameTestValue =
        '/reset-password';
    addTearDown(
      () => tester.binding.platformDispatcher.defaultRouteNameTestValue = '/',
    );

    await mountRouter(tester);

    expect(currentPath(), '/reset-password');
    expect(
      find.byKey(const ValueKey('password-reset-new-password')),
      findsOneWidget,
    );
  });

  testWidgets('cold start accepts a trailing slash on the recovery route', (
    tester,
  ) async {
    authRepository.signedOut = true;
    authRepository.recoverySession = true;
    tester.binding.platformDispatcher.defaultRouteNameTestValue =
        '/reset-password/';
    addTearDown(
      () => tester.binding.platformDispatcher.defaultRouteNameTestValue = '/',
    );

    await mountRouter(tester);

    expect(
      find.byKey(const ValueKey('password-reset-new-password')),
      findsOneWidget,
    );
    expect(currentPath(), isNot('/login'));
  });

  testWidgets('password recovery updates the password for a valid link', (
    tester,
  ) async {
    termsService.accepted = true;
    await mountRouter(tester);

    authRepository.signedOut = true;
    authRepository.recoverySession = true;
    container!.read(currentUserProvider.notifier).state = null;
    router!.go('/reset-password');
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('password-reset-new-password')),
      'Unique#ResetPass9',
    );
    await tester.enterText(
      find.byKey(const ValueKey('password-reset-confirm-password')),
      'Unique#ResetPass9',
    );
    await tester.tap(find.text('Update password'));
    await tester.pumpAndSettle();

    expect(authRepository.updatedPassword, 'Unique#ResetPass9');
    expect(find.text('Password updated'), findsOneWidget);
  });
}
