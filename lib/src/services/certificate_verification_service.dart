import 'package:supabase_flutter/supabase_flutter.dart' hide User;

import '../models/certificate_verification.dart';

class CertificateVerificationService {
  final SupabaseClient _client;

  const CertificateVerificationService(this._client);

  Future<PendingCertificateIssuance> requestIssuance({
    required String certificateType,
    required DateTime issueDate,
  }) async {
    final result = await _client.rpc(
      'medsentry_create_certificate_verification',
      params: {
        'p_certificate_type': certificateType,
        'p_issue_date': _dateOnly(issueDate),
      },
    );
    return PendingCertificateIssuance.fromJson(_singleRpcRow(result));
  }

  Future<void> finalizeIssuance(String verificationId) async {
    await _client.rpc(
      'medsentry_finalize_certificate_verification',
      params: {'p_verification_id': verificationId},
    );
  }

  Future<void> revoke(String verificationId) async {
    await _client.rpc(
      'medsentry_revoke_certificate_verification',
      params: {'p_verification_id': verificationId},
    );
  }

  Future<CertificateVerificationResult> verify(String token) async {
    final response = await _client.functions.invoke(
      'verify-certificate',
      body: {'token': token},
    );
    if (response.data is! Map) {
      throw const FormatException('Invalid certificate verification response.');
    }
    return CertificateVerificationResult.fromJson(
      Map<String, dynamic>.from(response.data as Map),
    );
  }

  static Map<String, dynamic> _singleRpcRow(dynamic result) {
    if (result is List && result.length == 1 && result.single is Map) {
      return Map<String, dynamic>.from(result.single as Map);
    }
    throw const FormatException(
      'Certificate issuance returned an invalid response.',
    );
  }

  static String _dateOnly(DateTime value) {
    final year = value.year.toString().padLeft(4, '0');
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }
}

String verificationUrlForToken(String token) {
  return Uri.https('www.medsentryrhu.com', '/verify', {
    'token': token,
  }).toString();
}
