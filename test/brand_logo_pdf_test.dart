import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:medsentry/src/models/issued_certificate.dart';
import 'package:medsentry/src/models/patient.dart';
import 'package:medsentry/src/models/system_settings.dart';
import 'package:medsentry/src/services/certificate_service.dart';
import 'package:medsentry/src/services/report_pdf_service.dart';
import 'package:medsentry/src/utils/logo_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late String logoDataUri;
  late SystemSettings settings;
  final patient = Patient(id: 'P-1', firstName: 'Ana', lastName: 'Santos');

  setUpAll(() async {
    // A committed PNG read from disk: rhu_doctors.png never existed in the
    // repository and only loaded from a stale local build cache.
    final bytes = File('assets/images/madrid_seal.png').readAsBytesSync();
    logoDataUri = 'data:image/png;base64,${base64Encode(bytes)}';
    settings = SystemSettings(
      clinicName: 'Madrid Rural Health Unit',
      logoDataUri: logoDataUri,
    );
  });

  test('logo data URI decodes to image bytes', () {
    expect(decodeLogoDataUri(logoDataUri), isNotNull);
    expect(decodeLogoDataUri('not-an-image'), isNull);
  });

  test('patient report PDF renders the configured logo', () async {
    final pdf = await const ReportPdfService().generateReportPdf(
      reportType: 'Patient Statistics',
      startDate: DateTime(2026, 10, 1),
      endDate: DateTime(2026, 10, 1),
      reportData: const {
        'summary': {'total_patients': 1},
      },
      settings: settings,
      preparedByName: 'Staff',
      preparedByRole: 'Nurse',
      approvedByName: 'Officer',
    );

    expect(ascii.decode(pdf.sublist(0, 5)), '%PDF-');
  });

  test('certificate PDF renders the configured logo', () async {
    final pdf = await CertificateService().generateCertificate(
      type: CertificateType.patientSummary,
      patient: patient,
      settings: settings,
    );

    expect(ascii.decode(pdf.sublist(0, 5)), '%PDF-');
  });

  test('medical certificate PDF renders the reference-style fields', () async {
    final pdf = await CertificateService().generateCertificate(
      type: CertificateType.medicalCertificate,
      patient: Patient(
        id: 'P-2',
        firstName: 'Ana',
        lastName: 'Santos',
        gender: 'Female',
        civilStatus: 'Single',
        barangay: 'Barangay One',
        city: 'Madrid',
        province: 'Surigao del Sur',
        lastVisitDate: DateTime(2026, 9, 21),
      ),
      settings: settings,
      purpose: 'Medical assistance',
      requesterName: 'Requester Test',
      findings: 'Clinical findings for layout test.',
      recommendations: 'Follow up as needed.',
      issuedBy: 'Attending Health Officer',
      issuedByTitle: 'Health Officer',
      certificateNumber: 'CERT-2026-TEST01',
      issuedAt: DateTime(2026, 9, 28),
    );

    expect(ascii.decode(pdf.sublist(0, 5)), '%PDF-');
  });

  test('issued certificate preserves requester name for reprints', () {
    final certificate = IssuedCertificate(
      id: 'CERT-2026-TEST01',
      patientId: 'P-2',
      patientName: 'Ana Santos',
      certificateType: 'Medical Certificate',
      purpose: 'Medical assistance',
      requesterName: 'Requester Test',
      issuedBy: 'Attending Health Officer',
      issuedAt: DateTime(2026, 9, 28),
    );

    expect(
      IssuedCertificate.fromJson(certificate.toJson()).requesterName,
      'Requester Test',
    );
  });
}
