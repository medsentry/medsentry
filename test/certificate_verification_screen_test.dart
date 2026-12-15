import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:medsentry/src/models/certificate_verification.dart';
import 'package:medsentry/src/providers/providers.dart';
import 'package:medsentry/src/screens/certificate_verification_screen.dart';
import 'package:medsentry/src/services/certificate_verification_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;

const _token = '22222222-2222-4222-8222-222222222222';

class _FakeVerificationService extends CertificateVerificationService {
  _FakeVerificationService._(this.httpClient, SupabaseClient client)
    : super(client);

  factory _FakeVerificationService() {
    final httpClient = MockClient((_) async => http.Response('{}', 200));
    return _FakeVerificationService._(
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
  final tokens = <String>[];
  CertificateVerificationResult? result;
  Object? error;
  Completer<CertificateVerificationResult>? pendingResult;

  void dispose() => httpClient.close();

  @override
  Future<CertificateVerificationResult> verify(String token) async {
    tokens.add(token);
    final pending = pendingResult;
    if (pending != null) return pending.future;
    final verificationError = error;
    if (verificationError != null) throw verificationError;
    return result!;
  }
}

CertificateVerificationResult _result(CertificateVerificationStatus status) =>
    CertificateVerificationResult(
      status: status,
      certificateNumber: 'CERT-2026-00000001',
      certificateType: 'Medical Certificate',
      clinicName: 'Madrid District Hospital',
      issueDate: '2026-12-15',
      issuerName: 'Dr. Ada Admin',
      issuerLicense: 'LIC-123',
    );

Future<void> _pumpScreen(
  WidgetTester tester, {
  required String token,
  required _FakeVerificationService service,
  ThemeData? theme,
}) async {
  final container = ProviderContainer(
    overrides: [
      certificateVerificationServiceProvider.overrideWithValue(service),
    ],
  );
  addTearDown(container.dispose);
  addTearDown(service.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: theme,
        home: CertificateVerificationScreen(token: token),
      ),
    ),
  );
}

void main() {
  testWidgets('valid and revoked states show only allowlisted metadata', (
    tester,
  ) async {
    for (final status in [
      CertificateVerificationStatus.valid,
      CertificateVerificationStatus.revoked,
    ]) {
      final service = _FakeVerificationService()..result = _result(status);
      await _pumpScreen(tester, token: _token, service: service);
      await tester.pumpAndSettle();

      expect(
        find.text(
          status == CertificateVerificationStatus.valid ? 'Valid' : 'Revoked',
        ),
        findsOneWidget,
      );
      expect(find.text('CERT-2026-00000001'), findsOneWidget);
      expect(find.text('Medical Certificate'), findsOneWidget);
      expect(find.text('Madrid District Hospital'), findsOneWidget);
      expect(find.text('2026-12-15'), findsOneWidget);
      expect(find.text('Dr. Ada Admin'), findsOneWidget);
      expect(find.text('LIC-123'), findsOneWidget);
      expect(find.text('Ana Patient'), findsNothing);
      expect(find.text('HRN-456'), findsNothing);
      expect(find.text('Sensitive diagnosis'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets(
    'pending and not-found states do not expose certificate details',
    (tester) async {
      for (final status in [
        CertificateVerificationStatus.pending,
        CertificateVerificationStatus.notFound,
      ]) {
        final service = _FakeVerificationService()..result = _result(status);
        await _pumpScreen(tester, token: _token, service: service);
        await tester.pumpAndSettle();

        expect(
          find.text(
            status == CertificateVerificationStatus.pending
                ? 'Pending'
                : 'Not found',
          ),
          findsOneWidget,
        );
        expect(find.text('CERT-2026-00000001'), findsNothing);
        expect(find.text('Madrid District Hospital'), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );

  testWidgets('malformed token is not sent to the verification service', (
    tester,
  ) async {
    final service = _FakeVerificationService()
      ..result = _result(CertificateVerificationStatus.valid);
    await _pumpScreen(tester, token: 'not-a-uuid', service: service);
    await tester.pumpAndSettle();

    expect(find.text('Not found'), findsOneWidget);
    expect(service.tokens, isEmpty);
    expect(find.text('CERT-2026-00000001'), findsNothing);
  });

  testWidgets('backend failure is explicit and can be retried', (tester) async {
    final service = _FakeVerificationService()
      ..error = StateError('Verification service unavailable');
    await _pumpScreen(tester, token: _token, service: service);
    await tester.pumpAndSettle();

    expect(find.text('Unable to verify certificate'), findsOneWidget);
    expect(find.textContaining('could not be reached'), findsOneWidget);
    expect(
      find.textContaining('Verification service unavailable'),
      findsNothing,
    );

    service
      ..error = null
      ..result = _result(CertificateVerificationStatus.valid);
    await tester.tap(find.text('Retry verification'));
    await tester.pumpAndSettle();

    expect(service.tokens, [_token, _token]);
    expect(find.text('Valid'), findsOneWidget);
  });

  testWidgets('loading state is shown while the verification request runs', (
    tester,
  ) async {
    final service = _FakeVerificationService()
      ..pendingResult = Completer<CertificateVerificationResult>();
    await _pumpScreen(tester, token: _token, service: service);
    await tester.pump();

    expect(find.text('Checking certificate…'), findsOneWidget);
    service.pendingResult!.complete(
      _result(CertificateVerificationStatus.valid),
    );
    await tester.pumpAndSettle();

    expect(find.text('Valid'), findsOneWidget);
  });

  testWidgets('verified details fit small-phone and landscape layouts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpScreen(
      tester,
      token: _token,
      service: _FakeVerificationService()
        ..result = _result(CertificateVerificationStatus.valid),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Valid'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.physicalSize = const Size(812, 375);
    await _pumpScreen(
      tester,
      token: _token,
      service: _FakeVerificationService()
        ..result = _result(CertificateVerificationStatus.valid),
      theme: ThemeData.dark(),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Valid'), findsOneWidget);
  });
}
