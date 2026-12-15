import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/models.dart';
import '../utils/logo_utils.dart';

enum CertificateType { medicalCertificate, patientSummary }

extension CertificateTypeExtension on CertificateType {
  String get displayName {
    switch (this) {
      case CertificateType.medicalCertificate:
        return 'Medical Certificate';
      case CertificateType.patientSummary:
        return 'Patient Record Summary';
    }
  }
}

class CertificateService {
  Future<Uint8List> generateCertificate({
    required CertificateType type,
    required Patient patient,
    required SystemSettings settings,
    String? purpose,
    String? findings,
    String? recommendations,
    int? restDays,
    String? issuedBy,
    String? issuedByTitle,
    String? licenseNumber,
    String? certificateNumber,
    String? requesterName,
    String? clinicNameOverride,
    DateTime? issuedAt,
    String? verificationUrl,
  }) async {
    final logoBytes = decodeLogoDataUri(settings.logoDataUri);
    Uint8List? hospitalSealBytes;
    if (type == CertificateType.medicalCertificate) {
      final sealData = await rootBundle.load(
        'assets/images/madrid_district_hospital_seal.png',
      );
      hospitalSealBytes = sealData.buffer.asUint8List(
        sealData.offsetInBytes,
        sealData.lengthInBytes,
      );
    }
    final pdf = pw.Document();
    final effectiveSettings =
        clinicNameOverride != null && clinicNameOverride.trim().isNotEmpty
        ? settings.copyWith(clinicName: clinicNameOverride.trim())
        : settings;

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: type == CertificateType.medicalCertificate
            ? const pw.EdgeInsets.fromLTRB(42, 30, 42, 34)
            : const pw.EdgeInsets.all(48),
        build: (context) {
          switch (type) {
            case CertificateType.medicalCertificate:
              return _buildMedicalCertificate(
                patient: patient,
                settings: effectiveSettings,
                purpose: purpose ?? 'Medical clearance',
                findings: findings ?? 'N/A',
                recommendations: recommendations ?? 'Follow-up as needed',
                restDays: restDays,
                issuedBy: issuedBy ?? 'RHU Medical Officer',
                issuedByTitle: issuedByTitle ?? 'Authorized Signatory',
                licenseNumber: licenseNumber,
                certificateNumber: certificateNumber,
                requesterName: requesterName,
                issuedAt: issuedAt,
                hospitalSealBytes: hospitalSealBytes!,
                verificationUrl: verificationUrl,
              );
            case CertificateType.patientSummary:
              return _buildPatientSummary(
                patient: patient,
                settings: effectiveSettings,
                logoBytes: logoBytes,
              );
          }
        },
      ),
    );

    return pdf.save();
  }

  Future<void> printCertificate(Uint8List pdfBytes, String name) async {
    await Printing.layoutPdf(onLayout: (_) async => pdfBytes, name: name);
  }

  pw.Widget _buildHeader(
    SystemSettings settings,
    String title,
    Uint8List? logoBytes,
  ) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        if (logoBytes != null) ...[
          pw.SizedBox(
            width: 44,
            height: 44,
            child: pw.Image(pw.MemoryImage(logoBytes), fit: pw.BoxFit.contain),
          ),
          pw.SizedBox(height: 8),
        ],
        pw.Text(
          'Republic of the Philippines',
          style: pw.TextStyle(fontSize: 10),
        ),
        pw.Text(
          settings.clinicName,
          style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
        ),
        if (settings.clinicAddress.isNotEmpty)
          pw.Text(
            settings.clinicAddress,
            style: const pw.TextStyle(fontSize: 10),
          ),
        if (settings.clinicContact.isNotEmpty)
          pw.Text(
            settings.clinicContact,
            style: const pw.TextStyle(fontSize: 10),
          ),
        pw.SizedBox(height: 8),
        pw.Divider(thickness: 2),
        pw.SizedBox(height: 12),
        pw.Text(
          title,
          style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 16),
      ],
    );
  }

  pw.Widget _buildMedicalCertificate({
    required Patient patient,
    required SystemSettings settings,
    required String purpose,
    required String findings,
    required String recommendations,
    required String issuedBy,
    required String issuedByTitle,
    String? licenseNumber,
    String? certificateNumber,
    String? requesterName,
    DateTime? issuedAt,
    int? restDays,
    required Uint8List hospitalSealBytes,
    String? verificationUrl,
  }) {
    if (verificationUrl != null && verificationUrl.trim().isEmpty) {
      throw ArgumentError.value(
        verificationUrl,
        'verificationUrl',
        'Must not be empty.',
      );
    }
    final isVerified = verificationUrl != null;
    final issueDate = _formatDate(issuedAt ?? DateTime.now());
    final visitDate = patient.lastVisitDate == null
        ? 'Not recorded'
        : _formatDate(patient.lastVisitDate!);
    final patientAddress = patient.address?.trim().isNotEmpty == true
        ? patient.address!.trim()
        : [
            patient.barangay,
            patient.city,
            patient.province,
          ].where((part) => part?.trim().isNotEmpty == true).join(', ');
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        if (!isVerified)
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Text(
              'DRAFT - NOT VALID',
              style: pw.TextStyle(
                color: PdfColors.red800,
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
        pw.SizedBox(height: 3),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.SizedBox(
              width: 42,
              child: pw.Text(
                'MedSentry',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                  color: PdfColors.blue900,
                  fontSize: 8,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
            pw.SizedBox(width: 8),
            pw.Expanded(
              child: pw.Column(
                children: [
                  pw.Text(
                    'Republic of the Philippines',
                    style: const pw.TextStyle(fontSize: 10),
                  ),
                  if (settings.province.trim().isNotEmpty)
                    pw.Text(
                      'PROVINCE OF ${settings.province.toUpperCase()}',
                      style: const pw.TextStyle(fontSize: 10),
                    ),
                  pw.Text(
                    settings.clinicName.toUpperCase(),
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(
                      fontSize: 14,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  if (settings.municipality.trim().isNotEmpty)
                    pw.Text(
                      settings.municipality,
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  if (settings.clinicAddress.isNotEmpty)
                    pw.Text(
                      settings.clinicAddress,
                      textAlign: pw.TextAlign.center,
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  if (settings.clinicContact.trim().isNotEmpty)
                    pw.Text(
                      'Tel. No. ${settings.clinicContact}',
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                ],
              ),
            ),
            pw.SizedBox(width: 8),
            _pdfSealImage(hospitalSealBytes, 38),
          ],
        ),
        pw.SizedBox(height: 12),
        pw.Divider(thickness: 1),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.SizedBox(),
            pw.SizedBox(
              width: 235,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  _pdfLabeledLine('Certificate No.', certificateNumber ?? ''),
                  _pdfLabeledLine('HRN', patient.id),
                ],
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 16),
        pw.Align(
          alignment: pw.Alignment.centerRight,
          child: _pdfLabeledLine('Date:', issueDate),
        ),
        pw.SizedBox(height: 24),
        pw.Center(
          child: pw.Column(
            children: [
              pw.Text(
                'MEDICAL CERTIFICATE',
                style: pw.TextStyle(
                  fontSize: 14,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              if (!isVerified)
                pw.Text('DRAFT COPY', style: const pw.TextStyle(fontSize: 9)),
            ],
          ),
        ),
        pw.SizedBox(height: 28),
        pw.Text(
          'This is to certify that',
          style: const pw.TextStyle(fontSize: 10),
        ),
        pw.SizedBox(height: 3),
        _pdfLabeledLine('Patient Name', patient.fullName),
        pw.SizedBox(height: 8),
        pw.Row(
          children: [
            pw.Expanded(child: _pdfLabeledLine('Age', '${patient.age ?? ''}')),
            pw.SizedBox(width: 14),
            pw.Expanded(child: _pdfLabeledLine('Sex', patient.gender ?? '')),
            pw.SizedBox(width: 14),
            pw.Expanded(
              child: _pdfLabeledLine('Civil Status', patient.civilStatus ?? ''),
            ),
          ],
        ),
        pw.SizedBox(height: 8),
        _pdfLabeledLine('Citizenship', 'Not recorded'),
        pw.SizedBox(height: 8),
        _pdfLabeledLine(
          'Residing at',
          patientAddress.isEmpty ? 'Not recorded' : patientAddress,
        ),
        pw.SizedBox(height: 8),
        _pdfLabeledLine('Examined on', visitDate),
        pw.SizedBox(height: 15),
        pw.Text(
          'with the following findings and/or diagnosis:',
          style: const pw.TextStyle(fontSize: 10),
        ),
        pw.SizedBox(height: 4),
        _pdfLabeledLine('', findings),
        if (restDays != null) ...[
          pw.SizedBox(height: 8),
          pw.Text(
            'Recommended rest: $restDays day(s)',
            style: const pw.TextStyle(fontSize: 10),
          ),
        ],
        pw.SizedBox(height: 15),
        pw.Row(
          children: [
            pw.Text(
              'This certification is being issued at the request of',
              style: const pw.TextStyle(fontSize: 8),
            ),
            pw.SizedBox(width: 5),
            pw.Expanded(
              child: _pdfLabeledLine(
                '',
                requesterName?.trim().isNotEmpty == true
                    ? requesterName!.trim()
                    : 'Not recorded',
              ),
            ),
            pw.SizedBox(width: 5),
            pw.Text('for', style: const pw.TextStyle(fontSize: 8)),
          ],
        ),
        pw.SizedBox(height: 8),
        _pdfLabeledLine('', purpose),
        if (recommendations.trim().isNotEmpty) ...[
          pw.SizedBox(height: 8),
          _pdfLabeledLine('Recommendations', recommendations),
        ],
        pw.Spacer(),
        pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Container(
                width: 185,
                height: 32,
                decoration: const pw.BoxDecoration(
                  border: pw.Border(
                    bottom: pw.BorderSide(color: PdfColors.grey700),
                  ),
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                issuedBy,
                style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              ),
              pw.Text(issuedByTitle),
              if (licenseNumber != null && licenseNumber.trim().isNotEmpty)
                pw.Text('License No. ${licenseNumber.trim()}'),
              pw.SizedBox(height: 12),
              if (!isVerified)
                pw.Text(
                  'DRAFT - NOT VALID FOR OFFICIAL USE',
                  style: pw.TextStyle(
                    color: PdfColors.red800,
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
            ],
          ),
        ),
        pw.SizedBox(height: 10),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            _pdfSealImage(hospitalSealBytes, 76),
            if (verificationUrl != null)
              pw.BarcodeWidget(
                barcode: pw.Barcode.qrCode(),
                data: verificationUrl,
                width: 66,
                height: 66,
              )
            else
              _pdfQrPlaceholder(66),
          ],
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          'NOT VALID WITHOUT AUTHORIZED SIGN-OFF',
          style: pw.TextStyle(
            color: PdfColors.red800,
            fontSize: 8,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
      ],
    );
  }

  pw.Widget _pdfSealImage(Uint8List bytes, double size) {
    return pw.SizedBox(
      width: size,
      height: size,
      child: pw.Image(pw.MemoryImage(bytes), fit: pw.BoxFit.contain),
    );
  }

  pw.Widget _pdfQrPlaceholder(double size) {
    return pw.Container(
      width: size,
      height: size,
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey600, width: 0.8),
      ),
      alignment: pw.Alignment.center,
      child: pw.Text(
        'QR\nNOT ACTIVE',
        textAlign: pw.TextAlign.center,
        style: pw.TextStyle(
          color: PdfColors.grey700,
          fontSize: 7,
          fontWeight: pw.FontWeight.bold,
        ),
      ),
    );
  }

  pw.Widget _pdfLabeledLine(String label, String value) {
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.end,
      children: [
        if (label.isNotEmpty) ...[
          pw.Text('$label: ', style: const pw.TextStyle(fontSize: 9)),
          pw.SizedBox(width: 4),
        ],
        pw.Expanded(
          child: pw.Container(
            padding: const pw.EdgeInsets.only(bottom: 2),
            decoration: const pw.BoxDecoration(
              border: pw.Border(
                bottom: pw.BorderSide(color: PdfColors.grey700),
              ),
            ),
            child: pw.Text(
              value,
              style: pw.TextStyle(
                fontSize: 9,
                fontWeight: label.isEmpty
                    ? pw.FontWeight.bold
                    : pw.FontWeight.normal,
              ),
            ),
          ),
        ),
      ],
    );
  }

  pw.Widget _buildPatientSummary({
    required Patient patient,
    required SystemSettings settings,
    required Uint8List? logoBytes,
  }) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        _buildHeader(settings, 'PATIENT RECORD SUMMARY', logoBytes),
        _buildPatientInfo(patient),
        pw.SizedBox(height: 12),
        if (patient.allergies != null && patient.allergies!.isNotEmpty)
          pw.Text('Allergies: ${patient.allergies}'),
        if (patient.medicalHistory != null &&
            patient.medicalHistory!.isNotEmpty) ...[
          pw.SizedBox(height: 6),
          pw.Text('Medical History: ${patient.medicalHistory}'),
        ],
        pw.Spacer(),
        pw.Text(
          'Generated: ${_formatDate(DateTime.now())}',
          style: const pw.TextStyle(fontSize: 9),
        ),
      ],
    );
  }

  pw.Widget _buildPatientInfo(Patient patient) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text('Patient ID: ${patient.id}'),
        pw.Text('Name: ${patient.fullName}'),
        if (patient.dateOfBirth != null)
          pw.Text('Date of Birth: ${_formatDate(patient.dateOfBirth!)}'),
        if (patient.age != null) pw.Text('Age: ${patient.age}'),
        if (patient.gender != null) pw.Text('Gender: ${patient.gender}'),
        if (patient.contactNumber != null)
          pw.Text('Contact: ${patient.contactNumber}'),
        if (patient.address != null) pw.Text('Address: ${patient.address}'),
      ],
    );
  }

  String _formatDate(DateTime date) {
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }
}
