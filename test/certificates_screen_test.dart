import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:medsentry/src/database/simple_database.dart';
import 'package:medsentry/src/database/storage/storage_interface.dart';
import 'package:medsentry/src/models/certificate_verification.dart';
import 'package:medsentry/src/models/clinic.dart';
import 'package:medsentry/src/models/issued_certificate.dart';
import 'package:medsentry/src/models/patient.dart';
import 'package:medsentry/src/models/system_settings.dart';
import 'package:medsentry/src/models/user.dart';
import 'package:medsentry/src/providers/providers.dart';
import 'package:medsentry/src/screens/certificates_screen.dart';
import 'package:medsentry/src/services/certificate_service.dart';
import 'package:medsentry/src/services/certificate_verification_service.dart';
import 'package:medsentry/src/utils/file_exporter/file_exporter_interface.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;
import 'package:toastification/toastification.dart';

const _verificationId = '11111111-1111-4111-8111-111111111111';
const _verificationToken = '22222222-2222-4222-8222-222222222222';
const _certificateNumber = 'CERT-2026-00000001';

class _MemoryDatabaseStorage implements DatabaseStorage {
  _MemoryDatabaseStorage(this.events);

  final List<String> events;
  String? savedStore;
  bool failNextWrite = false;

  @override
  Future<String?> readStore() async => savedStore;

  @override
  Future<void> writeStore(String jsonString) async {
    if (failNextWrite) {
      failNextWrite = false;
      events.add('archive-failed');
      throw StateError('Storage unavailable');
    }
    savedStore = jsonString;
    events.add('archive');
  }

  @override
  Future<String> createBackup(String jsonString, {String? passphrase}) async =>
      jsonString;

  @override
  void setCustomStoreFile(dynamic file) {}
}

class _CancelingFileExporter implements FileExporter {
  _CancelingFileExporter(this.events);

  final List<String> events;

  @override
  Future<String?> saveBinaryFile({
    required String filename,
    required Uint8List bytes,
    String? dialogTitle,
    String mimeType = 'application/pdf',
  }) async {
    events.add('export-cancelled');
    return null;
  }

  @override
  Future<String> exportTextFile({
    required String filename,
    required String content,
  }) async => throw StateError('Unexpected text export');

  @override
  Future<bool> openFile(String filePath) async =>
      throw StateError('Unexpected file open');

  @override
  Future<void> shareFile(
    String filePath, {
    required String subject,
    required String text,
  }) async => throw StateError('Unexpected file share');
}

class _FakeCertificateService extends CertificateService {
  _FakeCertificateService(this.events);

  final List<String> events;
  bool failGeneration = false;
  bool cancelPrint = false;
  final List<String?> verificationUrls = [];
  final List<String?> certificateNumbers = [];
  final List<DateTime?> issueDates = [];

  @override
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
    events.add('pdf');
    verificationUrls.add(verificationUrl);
    certificateNumbers.add(certificateNumber);
    issueDates.add(issuedAt);
    if (failGeneration) throw StateError('PDF generation failed');
    return Uint8List.fromList([1, 2, 3]);
  }

  @override
  Future<void> printCertificate(Uint8List pdfBytes, String name) async {
    events.add(cancelPrint ? 'print-cancelled' : 'print');
  }
}

class _FakeVerificationService extends CertificateVerificationService {
  _FakeVerificationService._(this.events, this.client, this.httpClient)
    : super(client);

  factory _FakeVerificationService(List<String> events) {
    final httpClient = MockClient((_) async => http.Response('{}', 200));
    return _FakeVerificationService._(
      events,
      SupabaseClient(
        'http://localhost:54321',
        'test-key',
        httpClient: httpClient,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      ),
      httpClient,
    );
  }

  final List<String> events;
  final SupabaseClient client;
  final MockClient httpClient;
  bool failFinalize = false;
  bool failRevoke = false;
  int requestCount = 0;
  String? requestedCertificateType;
  DateTime? requestedIssueDate;

  void dispose() => httpClient.close();

  @override
  Future<PendingCertificateIssuance> requestIssuance({
    required String certificateType,
    required DateTime issueDate,
  }) async {
    events.add('request');
    requestCount++;
    requestedCertificateType = certificateType;
    requestedIssueDate = issueDate;
    return const PendingCertificateIssuance(
      verificationId: _verificationId,
      certificateNumber: _certificateNumber,
      verificationToken: _verificationToken,
      issuerUserId: 'issuer-1',
    );
  }

  @override
  Future<void> finalizeIssuance(String verificationId) async {
    events.add('finalize');
    if (failFinalize) throw StateError('Finalization failed');
  }

  @override
  Future<void> revoke(String verificationId) async {
    events.add('revoke');
    if (failRevoke) throw StateError('Revocation rejected');
  }
}

Patient _patient() => Patient(
  id: 'P-1',
  clinicId: 'clinic-1',
  firstName: 'Ana',
  lastName: 'Santos',
);

User _staff({String id = 'issuer-1', UserRole role = UserRole.staff}) => User(
  id: id,
  clinicId: 'clinic-1',
  email: 'issuer@example.test',
  firstName: 'Ada',
  lastName: 'Admin',
  role: role,
  licenseNumber: 'LIC-123',
  isActive: true,
  pinEnabled: false,
);

SystemSettings _settings() =>
    SystemSettings(clinicName: 'Madrid District Hospital', logoDataUri: '');

IssuedCertificate _issuedCertificate({String status = 'Active'}) =>
    IssuedCertificate(
      id: _certificateNumber,
      patientId: 'P-1',
      patientName: 'Ana Santos',
      clinicId: 'clinic-1',
      certificateType: 'Medical Certificate',
      purpose: 'Work clearance',
      findings: 'No acute findings',
      recommendations: 'Follow up as needed',
      issuedBy: 'Ada Admin',
      issuerLicense: 'LIC-123',
      issuedAt: DateTime(2026, 12, 15),
      status: status,
      verificationId: _verificationId,
      verificationToken: _verificationToken,
      issuedByUserId: 'issuer-1',
    );

Future<ProviderContainer> _mountScreen(
  WidgetTester tester, {
  required SimpleDatabase database,
  required Patient patient,
  required User user,
  required _FakeCertificateService certificateService,
  required _FakeVerificationService verificationService,
  FileExporter? fileExporter,
}) async {
  tester.view.physicalSize = const Size(2400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(database),
      currentUserProvider.overrideWith((ref) => user),
      clinicsProvider.overrideWith(
        (ref) async => const [
          Clinic(id: 'clinic-1', name: 'Madrid District Hospital', code: 'MDH'),
        ],
      ),
      patientsProvider.overrideWith((ref) async => [patient]),
      systemSettingsProvider.overrideWith((ref) async => _settings()),
      certificateServiceProvider.overrideWithValue(certificateService),
      certificateVerificationServiceProvider.overrideWithValue(
        verificationService,
      ),
      if (fileExporter != null)
        fileExporterProvider.overrideWithValue(fileExporter),
    ],
  );
  addTearDown(container.dispose);
  addTearDown(verificationService.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const ToastificationWrapper(
        child: MaterialApp(home: Scaffold(body: CertificatesScreen())),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _selectPatientAndFillForm(WidgetTester tester) async {
  await tester.tap(
    find.text('Search patient by name, ID, phone, or barangay...').first,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Ana Santos (P-1)'));
  await tester.pumpAndSettle();

  Future<void> enter(String label, String value) async {
    final field = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.labelText == label,
    );
    await tester.ensureVisible(field);
    await tester.enterText(field, value);
  }

  await enter('Purpose *', 'Work clearance');
  await enter(
    'Clinical Findings & Examination Observations *',
    'No acute findings',
  );
  await enter('Medical Recommendations & Plan *', 'Follow up as needed');
}

Future<void> _generateMedicalCertificate(WidgetTester tester) async {
  await _selectPatientAndFillForm(tester);
  await tester.ensureVisible(find.text('Generate & Print'));
  await tester.tap(find.text('Generate & Print'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('medical issuance finalizes and archives before printing', (
    tester,
  ) async {
    final events = <String>[];
    final storage = _MemoryDatabaseStorage(events);
    final database = SimpleDatabase.withStorageForTesting(storage);
    final pdfService = _FakeCertificateService(events);
    final verificationService = _FakeVerificationService(events);
    await _mountScreen(
      tester,
      database: database,
      patient: _patient(),
      user: _staff(),
      certificateService: pdfService,
      verificationService: verificationService,
    );

    await _generateMedicalCertificate(tester);

    expect(events.take(5), ['request', 'pdf', 'finalize', 'archive', 'print']);
    expect(pdfService.verificationUrls.single, contains(_verificationToken));
    expect(pdfService.certificateNumbers.single, _certificateNumber);
    expect(verificationService.requestedCertificateType, 'Medical Certificate');
    expect(
      DateUtils.dateOnly(verificationService.requestedIssueDate!),
      DateUtils.dateOnly(pdfService.issueDates.single!),
    );
    final records = await database.getIssuedCertificates();
    expect(records.single.id, _certificateNumber);
    expect(records.single.verificationId, _verificationId);
    expect(records.single.verificationToken, _verificationToken);
    expect(records.single.issuedByUserId, 'issuer-1');
  });

  testWidgets('PDF or finalization failure never prints or saves a record', (
    tester,
  ) async {
    for (final failAt in ['pdf', 'finalize']) {
      final events = <String>[];
      final database = SimpleDatabase.withStorageForTesting(
        _MemoryDatabaseStorage(events),
      );
      final pdfService = _FakeCertificateService(events)
        ..failGeneration = failAt == 'pdf';
      final verificationService = _FakeVerificationService(events)
        ..failFinalize = failAt == 'finalize';
      await _mountScreen(
        tester,
        database: database,
        patient: _patient(),
        user: _staff(),
        certificateService: pdfService,
        verificationService: verificationService,
      );

      await _generateMedicalCertificate(tester);

      expect(events, contains('request'));
      expect(events, contains('pdf'));
      expect(events, isNot(contains('print')));
      expect(events, isNot(contains('print-cancelled')));
      expect(events, isNot(contains('archive')));
      if (failAt == 'pdf') {
        expect(events, isNot(contains('finalize')));
      }
      expect(await database.getIssuedCertificates(), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets(
    'archive retry reuses the issued record without a second request',
    (tester) async {
      final events = <String>[];
      final storage = _MemoryDatabaseStorage(events);
      final database = SimpleDatabase.withStorageForTesting(storage);
      final pdfService = _FakeCertificateService(events);
      final verificationService = _FakeVerificationService(events);
      await _mountScreen(
        tester,
        database: database,
        patient: _patient(),
        user: _staff(),
        certificateService: pdfService,
        verificationService: verificationService,
      );
      storage.failNextWrite = true;

      await _generateMedicalCertificate(tester);

      expect(find.textContaining('issued but not archived'), findsOneWidget);
      expect(find.text('Retry archive'), findsOneWidget);
      await tester.tap(find.text('Retry archive'));
      await tester.pumpAndSettle();

      final record = (await database.getIssuedCertificates()).single;
      expect(record.id, _certificateNumber);
      expect(record.verificationId, _verificationId);
      expect(record.verificationToken, _verificationToken);
      expect(verificationService.requestCount, 1);
      expect(events.where((event) => event == 'finalize').length, 1);
      expect(events, isNot(contains('print')));
    },
  );

  testWidgets('print cancellation keeps the issued record and token', (
    tester,
  ) async {
    final events = <String>[];
    final database = SimpleDatabase.withStorageForTesting(
      _MemoryDatabaseStorage(events),
    );
    final pdfService = _FakeCertificateService(events)..cancelPrint = true;
    final verificationService = _FakeVerificationService(events);
    await _mountScreen(
      tester,
      database: database,
      patient: _patient(),
      user: _staff(),
      certificateService: pdfService,
      verificationService: verificationService,
    );

    await _generateMedicalCertificate(tester);

    expect(events, contains('print-cancelled'));
    final record = (await database.getIssuedCertificates()).single;
    expect(record.verificationToken, _verificationToken);
    expect(record.verificationId, _verificationId);
  });

  testWidgets('save cancellation keeps the issued record and token', (
    tester,
  ) async {
    final events = <String>[];
    final database = SimpleDatabase.withStorageForTesting(
      _MemoryDatabaseStorage(events),
    );
    final pdfService = _FakeCertificateService(events);
    final verificationService = _FakeVerificationService(events);
    await _mountScreen(
      tester,
      database: database,
      patient: _patient(),
      user: _staff(),
      certificateService: pdfService,
      verificationService: verificationService,
      fileExporter: _CancelingFileExporter(events),
    );

    await _selectPatientAndFillForm(tester);
    await tester.ensureVisible(find.text('Export PDF'));
    await tester.tap(find.text('Export PDF'));
    await tester.pumpAndSettle();

    expect(events.take(5), [
      'request',
      'pdf',
      'finalize',
      'archive',
      'export-cancelled',
    ]);
    final record = (await database.getIssuedCertificates()).single;
    expect(record.verificationId, _verificationId);
    expect(record.verificationToken, _verificationToken);
  });

  testWidgets(
    'patient summary remains local and does not request verification',
    (tester) async {
      final events = <String>[];
      final database = SimpleDatabase.withStorageForTesting(
        _MemoryDatabaseStorage(events),
      );
      final pdfService = _FakeCertificateService(events);
      final verificationService = _FakeVerificationService(events);
      await _mountScreen(
        tester,
        database: database,
        patient: _patient(),
        user: _staff(),
        certificateService: pdfService,
        verificationService: verificationService,
      );

      await tester.tap(find.text('Patient Record Summary'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('Search patient by name, ID, phone, or barangay...').first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ana Santos (P-1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Generate & Print'));
      await tester.pumpAndSettle();

      expect(verificationService.requestCount, 0);
      expect(events, isNot(contains('finalize')));
      final record = (await database.getIssuedCertificates()).single;
      expect(record.verificationId, isNull);
      expect(record.verificationToken, isNull);
    },
  );

  testWidgets('reprint reuses the stored verification token', (tester) async {
    final events = <String>[];
    final database = SimpleDatabase.withStorageForTesting(
      _MemoryDatabaseStorage(events),
    );
    await database.insertIssuedCertificate(_issuedCertificate());
    final pdfService = _FakeCertificateService(events);
    final verificationService = _FakeVerificationService(events);
    await _mountScreen(
      tester,
      database: database,
      patient: _patient(),
      user: _staff(),
      certificateService: pdfService,
      verificationService: verificationService,
    );

    await tester.tap(find.textContaining('Issued Registry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Print').first);
    await tester.pumpAndSettle();

    expect(pdfService.verificationUrls.single, contains(_verificationToken));
    expect(pdfService.certificateNumbers.single, _certificateNumber);
    expect(verificationService.requestCount, 0);
    expect(events, isNot(contains('finalize')));
  });

  testWidgets(
    'original issuer can revoke and local status changes after success',
    (tester) async {
      final events = <String>[];
      final database = SimpleDatabase.withStorageForTesting(
        _MemoryDatabaseStorage(events),
      );
      await database.insertIssuedCertificate(_issuedCertificate());
      final pdfService = _FakeCertificateService(events);
      final verificationService = _FakeVerificationService(events);
      await _mountScreen(
        tester,
        database: database,
        patient: _patient(),
        user: _staff(),
        certificateService: pdfService,
        verificationService: verificationService,
      );

      await tester.tap(find.textContaining('Issued Registry'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Revoke Verification'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Revoke Certificate').last);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      expect(events, contains('revoke'));
      expect((await database.getIssuedCertificates()).single.status, 'Revoked');
    },
  );

  testWidgets('clinic admin can revoke a certificate issued by another user', (
    tester,
  ) async {
    final events = <String>[];
    final database = SimpleDatabase.withStorageForTesting(
      _MemoryDatabaseStorage(events),
    );
    await database.insertIssuedCertificate(_issuedCertificate());
    final pdfService = _FakeCertificateService(events);
    final verificationService = _FakeVerificationService(events);
    await _mountScreen(
      tester,
      database: database,
      patient: _patient(),
      user: _staff(id: 'admin-1', role: UserRole.admin),
      certificateService: pdfService,
      verificationService: verificationService,
    );

    await tester.tap(find.textContaining('Issued Registry'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Revoke Verification'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revoke Certificate').last);
    await tester.pumpAndSettle(const Duration(seconds: 1));

    expect(events, contains('revoke'));
    expect((await database.getIssuedCertificates()).single.status, 'Revoked');
  });

  testWidgets('unrelated staff cannot revoke another issuer certificate', (
    tester,
  ) async {
    final events = <String>[];
    final database = SimpleDatabase.withStorageForTesting(
      _MemoryDatabaseStorage(events),
    );
    await database.insertIssuedCertificate(_issuedCertificate());
    final pdfService = _FakeCertificateService(events);
    final verificationService = _FakeVerificationService(events);
    await _mountScreen(
      tester,
      database: database,
      patient: _patient(),
      user: _staff(id: 'other-staff'),
      certificateService: pdfService,
      verificationService: verificationService,
    );

    await tester.tap(find.textContaining('Issued Registry'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Revoke Verification'), findsNothing);
    expect((await database.getIssuedCertificates()).single.status, 'Active');
  });

  testWidgets('revoke failure keeps local status active', (tester) async {
    final events = <String>[];
    final database = SimpleDatabase.withStorageForTesting(
      _MemoryDatabaseStorage(events),
    );
    await database.insertIssuedCertificate(_issuedCertificate());
    final pdfService = _FakeCertificateService(events);
    final verificationService = _FakeVerificationService(events)
      ..failRevoke = true;
    await _mountScreen(
      tester,
      database: database,
      patient: _patient(),
      user: _staff(),
      certificateService: pdfService,
      verificationService: verificationService,
    );

    await tester.tap(find.textContaining('Issued Registry'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Revoke Verification'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revoke Certificate').last);
    await tester.pumpAndSettle(const Duration(seconds: 1));

    expect(events, contains('revoke'));
    expect((await database.getIssuedCertificates()).single.status, 'Active');
    expect(find.textContaining('Revocation rejected'), findsOneWidget);
  });
}
