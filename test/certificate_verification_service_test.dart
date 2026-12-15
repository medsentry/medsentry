import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:medsentry/src/models/certificate_verification.dart';
import 'package:medsentry/src/providers/feature_providers.dart';
import 'package:medsentry/src/services/certificate_verification_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;

const _verificationId = '11111111-1111-4111-8111-111111111111';
const _verificationToken = '22222222-2222-4222-8222-222222222222';
const _issuerUserId = '33333333-3333-4333-8333-333333333333';

Map<String, dynamic> _publicFields() => {
  'certificate_number': 'CERT-2026-00000001',
  'certificate_type': 'Medical Certificate',
  'clinic_name': 'Madrid District Hospital',
  'issue_date': '2026-12-15',
  'issuer_name': 'Dr Ada Admin',
  'issuer_license': 'LIC-123',
};

SupabaseClient _client(
  Future<http.Response> Function(http.Request request) handler,
) {
  return SupabaseClient(
    'https://example.supabase.co',
    'test-publishable-key',
    httpClient: MockClient(handler),
  );
}

http.Response _response(http.Request request, String body, int statusCode) {
  return http.Response(
    body,
    statusCode,
    headers: {'content-type': 'application/json'},
    request: request,
  );
}

void main() {
  test('parses pending issuance returned by the create RPC', () {
    final issuance = PendingCertificateIssuance.fromJson({
      'verification_id': _verificationId,
      'certificate_number': 'CERT-2026-00000001',
      'verification_token': _verificationToken,
      'issuer_user_id': _issuerUserId,
    });

    expect(issuance.verificationId, _verificationId);
    expect(issuance.certificateNumber, 'CERT-2026-00000001');
    expect(issuance.verificationToken, _verificationToken);
    expect(issuance.issuerUserId, _issuerUserId);
  });

  test('parses each verification status and only safe public fields', () {
    final fields = _publicFields();
    expect(
      CertificateVerificationResult.fromJson({'status': 'not_found'}).status,
      CertificateVerificationStatus.notFound,
    );
    expect(
      CertificateVerificationResult.fromJson({'status': 'pending'}).status,
      CertificateVerificationStatus.pending,
    );

    for (final (wireStatus, status) in [
      ('valid', CertificateVerificationStatus.valid),
      ('revoked', CertificateVerificationStatus.revoked),
    ]) {
      final result = CertificateVerificationResult.fromJson({
        'status': wireStatus,
        ...fields,
        'patient_name': 'Private Patient',
        'diagnosis': 'Private clinical detail',
      });
      expect(result.status, status);
      expect(result.certificateNumber, fields['certificate_number']);
      expect(result.certificateType, fields['certificate_type']);
      expect(result.clinicName, fields['clinic_name']);
      expect(result.issueDate, fields['issue_date']);
      expect(result.issuerName, fields['issuer_name']);
      expect(result.issuerLicense, fields['issuer_license']);
    }
  });

  test('rejects unknown statuses and incomplete valid responses', () {
    expect(
      () => CertificateVerificationResult.fromJson({'status': 'issued'}),
      throwsFormatException,
    );
    expect(
      () => CertificateVerificationResult.fromJson({
        'status': 'valid',
        ..._publicFields()..remove('issuer_license'),
      }),
      throwsFormatException,
    );
  });

  test('builds the canonical public verification URL', () {
    expect(
      verificationUrlForToken('opaque-token'),
      'https://www.medsentryrhu.com/verify?token=opaque-token',
    );
  });

  test('sends date-only issuance and calls the exact lifecycle RPCs', () async {
    final requests = <http.Request>[];
    final client = _client((request) async {
      requests.add(request);
      if (request.url.path.endsWith(
        '/medsentry_create_certificate_verification',
      )) {
        return _response(
          request,
          jsonEncode([
            {
              'verification_id': _verificationId,
              'certificate_number': 'CERT-2026-00000001',
              'verification_token': _verificationToken,
              'issuer_user_id': _issuerUserId,
            },
          ]),
          200,
        );
      }
      return _response(request, 'null', 200);
    });
    addTearDown(client.dispose);
    final service = CertificateVerificationService(client);

    await service.requestIssuance(
      certificateType: 'Medical Certificate',
      issueDate: DateTime(2026, 12, 15, 23, 45),
    );
    await service.finalizeIssuance(_verificationId);
    await service.revoke(_verificationId);

    expect(requests.map((request) => request.url.path.split('/').last), [
      'medsentry_create_certificate_verification',
      'medsentry_finalize_certificate_verification',
      'medsentry_revoke_certificate_verification',
    ]);
    expect(jsonDecode(requests.first.body), {
      'p_certificate_type': 'Medical Certificate',
      'p_issue_date': '2026-12-15',
    });
  });

  test(
    'verifies tokens through the public function and propagates failures',
    () async {
      http.Request? request;
      final client = _client((incoming) async {
        request = incoming;
        return _response(
          incoming,
          jsonEncode({'status': 'valid', ..._publicFields()}),
          200,
        );
      });
      addTearDown(client.dispose);
      final result = await CertificateVerificationService(
        client,
      ).verify(_verificationToken);

      expect(request!.url.path, '/functions/v1/verify-certificate');
      expect(jsonDecode(request!.body), {'token': _verificationToken});
      expect(result.status, CertificateVerificationStatus.valid);

      final failingClient = _client(
        (request) async => _response(request, 'unavailable', 503),
      );
      addTearDown(failingClient.dispose);
      await expectLater(
        CertificateVerificationService(
          failingClient,
        ).verify(_verificationToken),
        throwsA(isA<FunctionException>()),
      );
    },
  );

  test('provider accepts an overridden Supabase client', () {
    final client = _client((request) async => _response(request, 'null', 200));
    addTearDown(client.dispose);
    final container = ProviderContainer(
      overrides: [supabaseClientProvider.overrideWithValue(client)],
    );
    addTearDown(container.dispose);

    expect(
      container.read(certificateVerificationServiceProvider),
      isA<CertificateVerificationService>(),
    );
  });
}
