class IssuedCertificate {
  final String id;
  final String patientId;
  final String patientName;
  final String? clinicId;
  final String certificateType;
  final String? purpose;
  final String? requesterName;
  final String? diagnosis;
  final String? clinicalFindings;
  final String? recommendations;
  final int? restDays;
  final String issuedBy;
  final String? issuerLicense;
  final String? issuerTitle;
  final String? verificationId;
  final String? verificationToken;
  final String? issuedByUserId;
  final DateTime issuedAt;
  final String status;

  /// Set when the certificate was moved to the Archive.
  final DateTime? archivedAt;

  const IssuedCertificate({
    required this.id,
    required this.patientId,
    required this.patientName,
    this.clinicId,
    required this.certificateType,
    this.purpose,
    this.requesterName,
    this.diagnosis,
    String? clinicalFindings,
    String? findings,
    this.recommendations,
    this.restDays,
    required this.issuedBy,
    String? issuerLicense,
    String? licenseNumber,
    this.issuerTitle,
    this.verificationId,
    this.verificationToken,
    this.issuedByUserId,
    required this.issuedAt,
    this.status = 'Active',
    this.archivedAt,
  }) : clinicalFindings = clinicalFindings ?? findings,
       issuerLicense = issuerLicense ?? licenseNumber;

  String? get findings => clinicalFindings ?? diagnosis;
  String? get licenseNumber => issuerLicense;
  bool get isArchived => archivedAt != null;

  IssuedCertificate copyWith({
    String? id,
    String? patientId,
    String? patientName,
    String? clinicId,
    String? certificateType,
    String? purpose,
    String? requesterName,
    String? diagnosis,
    String? clinicalFindings,
    String? recommendations,
    int? restDays,
    String? issuedBy,
    String? issuerLicense,
    String? issuerTitle,
    String? verificationId,
    String? verificationToken,
    String? issuedByUserId,
    DateTime? issuedAt,
    String? status,
    DateTime? archivedAt,
    bool clearArchivedAt = false,
  }) {
    return IssuedCertificate(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      patientName: patientName ?? this.patientName,
      clinicId: clinicId ?? this.clinicId,
      certificateType: certificateType ?? this.certificateType,
      purpose: purpose ?? this.purpose,
      requesterName: requesterName ?? this.requesterName,
      diagnosis: diagnosis ?? this.diagnosis,
      clinicalFindings: clinicalFindings ?? this.clinicalFindings,
      recommendations: recommendations ?? this.recommendations,
      restDays: restDays ?? this.restDays,
      issuedBy: issuedBy ?? this.issuedBy,
      issuerLicense: issuerLicense ?? this.issuerLicense,
      issuerTitle: issuerTitle ?? this.issuerTitle,
      verificationId: verificationId ?? this.verificationId,
      verificationToken: verificationToken ?? this.verificationToken,
      issuedByUserId: issuedByUserId ?? this.issuedByUserId,
      issuedAt: issuedAt ?? this.issuedAt,
      status: status ?? this.status,
      archivedAt: clearArchivedAt ? null : (archivedAt ?? this.archivedAt),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'patient_id': patientId,
      'patient_name': patientName,
      if (clinicId != null) 'clinic_id': clinicId,
      'certificate_type': certificateType,
      'purpose': purpose,
      'requester_name': requesterName,
      'diagnosis': diagnosis,
      'clinical_findings': clinicalFindings,
      'recommendations': recommendations,
      'rest_days': restDays,
      'issued_by': issuedBy,
      'issuer_license': issuerLicense,
      'issuer_title': issuerTitle,
      'verification_id': verificationId,
      'verification_token': verificationToken,
      'issued_by_user_id': issuedByUserId,
      'issued_at': issuedAt.toIso8601String(),
      'status': status,
      'archived_at': archivedAt?.toIso8601String(),
    };
  }

  factory IssuedCertificate.fromJson(Map<String, dynamic> json) {
    return IssuedCertificate(
      id: json['id'] as String,
      patientId: json['patient_id'] as String? ?? '',
      patientName: json['patient_name'] as String? ?? 'Unknown Patient',
      clinicId: json['clinic_id'] as String?,
      certificateType:
          json['certificate_type'] as String? ?? 'Medical Certificate',
      purpose: json['purpose'] as String?,
      requesterName: json['requester_name'] as String?,
      diagnosis: json['diagnosis'] as String?,
      clinicalFindings: json['clinical_findings'] as String?,
      recommendations: json['recommendations'] as String?,
      restDays: (json['rest_days'] as num?)?.toInt(),
      issuedBy: json['issued_by'] as String? ?? 'Medical Officer',
      issuerLicense: json['issuer_license'] as String?,
      issuerTitle: json['issuer_title'] as String?,
      verificationId: json['verification_id'] as String?,
      verificationToken: json['verification_token'] as String?,
      issuedByUserId: json['issued_by_user_id'] as String?,
      issuedAt:
          DateTime.tryParse(json['issued_at']?.toString() ?? '') ??
          DateTime.now(),
      status: json['status'] as String? ?? 'Active',
      archivedAt: DateTime.tryParse(json['archived_at']?.toString() ?? ''),
    );
  }
}
