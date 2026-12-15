enum CertificateVerificationStatus { notFound, pending, valid, revoked }

class PendingCertificateIssuance {
  final String verificationId;
  final String certificateNumber;
  final String verificationToken;
  final String issuerUserId;

  const PendingCertificateIssuance({
    required this.verificationId,
    required this.certificateNumber,
    required this.verificationToken,
    required this.issuerUserId,
  });

  factory PendingCertificateIssuance.fromJson(Map<String, dynamic> json) {
    return PendingCertificateIssuance(
      verificationId: _requiredString(json, 'verification_id'),
      certificateNumber: _requiredString(json, 'certificate_number'),
      verificationToken: _requiredString(json, 'verification_token'),
      issuerUserId: _requiredString(json, 'issuer_user_id'),
    );
  }
}

class CertificateVerificationResult {
  final CertificateVerificationStatus status;
  final String? certificateNumber;
  final String? certificateType;
  final String? clinicName;
  final String? issueDate;
  final String? issuerName;
  final String? issuerLicense;

  const CertificateVerificationResult({
    required this.status,
    this.certificateNumber,
    this.certificateType,
    this.clinicName,
    this.issueDate,
    this.issuerName,
    this.issuerLicense,
  });

  factory CertificateVerificationResult.fromJson(Map<String, dynamic> json) {
    final status = switch (json['status']) {
      'not_found' => CertificateVerificationStatus.notFound,
      'pending' => CertificateVerificationStatus.pending,
      'valid' => CertificateVerificationStatus.valid,
      'revoked' => CertificateVerificationStatus.revoked,
      _ => throw const FormatException(
        'Invalid certificate verification status.',
      ),
    };

    if (status != CertificateVerificationStatus.valid &&
        status != CertificateVerificationStatus.revoked) {
      return CertificateVerificationResult(status: status);
    }

    return CertificateVerificationResult(
      status: status,
      certificateNumber: _requiredString(json, 'certificate_number'),
      certificateType: _requiredString(json, 'certificate_type'),
      clinicName: _requiredString(json, 'clinic_name'),
      issueDate: _requiredString(json, 'issue_date'),
      issuerName: _requiredString(json, 'issuer_name'),
      issuerLicense: _requiredString(json, 'issuer_license'),
    );
  }
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String || value.isEmpty) {
    throw FormatException(
      'Missing or invalid "$key" in verification response.',
    );
  }
  return value;
}
