import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medsentry/src/database/simple_database.dart';
import 'package:medsentry/src/database/storage/storage_interface.dart';
import 'package:medsentry/src/models/clinic.dart';
import 'package:medsentry/src/models/document.dart';
import 'package:medsentry/src/models/issued_certificate.dart';
import 'package:medsentry/src/models/patient.dart';
import 'package:medsentry/src/models/user.dart';
import 'package:medsentry/src/providers/providers.dart';
import 'package:medsentry/src/repositories/clinic_repository.dart';
import 'package:medsentry/src/screens/certificates_screen.dart';
import 'package:medsentry/src/screens/documents_screen.dart';
import 'package:medsentry/src/screens/rhu_management_screen.dart';
import 'package:toastification/toastification.dart';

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

class _FakeClinicRepository implements ClinicRepository {
  _FakeClinicRepository(this.clinic);
  Clinic clinic;
  String? archivedClinicId;
  String? deletedClinicId;

  @override
  Future<List<Clinic>> getClinics({bool includeInactive = true}) async => [
    clinic,
  ];

  @override
  Future<void> setClinicArchived(
    String id, {
    required bool archived,
    String? actorUserId,
  }) async {
    archivedClinicId = archived ? id : null;
    clinic = clinic.copyWith(
      status: archived ? 'inactive' : 'active',
      archivedAt: archived ? DateTime(2026, 11, 20) : null,
      clearArchivedAt: !archived,
    );
  }

  @override
  Future<void> deleteClinic(String id, {String? actorUserId}) async {
    deletedClinicId = id;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SimpleDatabase _database() =>
    SimpleDatabase.withStorageForTesting(_MemoryDatabaseStorage());

User _superAdmin() => User(
  id: 'admin-1',
  email: 'admin@example.com',
  firstName: 'System',
  lastName: 'Admin',
  role: UserRole.superAdmin,
  isActive: true,
  pinEnabled: false,
);

void _setWideScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1500, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(() => tester.view.resetPhysicalSize());
  addTearDown(() => tester.view.resetDevicePixelRatio());
}

void _clearToastsAfterTest(WidgetTester tester) {
  addTearDown(() async {
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  });
}

void main() {
  testWidgets(
    'documents can be moved to Archive without deleting their stored file reference',
    (tester) async {
      _setWideScreen(tester);
      _clearToastsAfterTest(tester);
      final database = _database();
      const documentId = 'document-to-archive';
      const storedPath = 'documents/medical-result.pdf';
      final document = MedicalDocument(
        id: documentId,
        patientId: 'patient-1',
        type: DocumentType.labResult,
        title: 'Medical result',
        filePath: storedPath,
        fileSize: 128,
        createdAt: DateTime(2026, 11, 20),
      );
      await database.insertDocument(document);

      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(database),
          currentUserProvider.overrideWith((ref) => _superAdmin()),
          patientsProvider.overrideWith((ref) async => const <Patient>[]),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const ToastificationWrapper(
            child: MaterialApp(home: Scaffold(body: DocumentsScreen())),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Medical result'), findsOneWidget);
      await tester.tap(find.byTooltip('More actions').first);
      await tester.pumpAndSettle();

      expect(find.text('Move to Archive'), findsOneWidget);
      await tester.tap(find.text('Move to Archive'));
      await tester.pumpAndSettle();
      expect(find.text('Move Document to Archive'), findsOneWidget);

      await tester.tap(find.text('Move to Archive').last);
      await tester.pumpAndSettle();

      final archivedDocument = await database.getDocumentById(documentId);
      expect(archivedDocument?.status, DocumentStatus.archived);
      expect(archivedDocument?.filePath, storedPath);
      expect(find.text('Medical result'), findsNothing);
      expect(
        (await container.read(
          archivedDocumentsProvider.future,
        )).map((item) => item.id),
        [documentId],
      );
    },
  );

  testWidgets(
    'issued certificates can be moved to Archive instead of permanently deleted',
    (tester) async {
      _setWideScreen(tester);
      _clearToastsAfterTest(tester);
      final database = _database();
      const certificateId = 'certificate-to-archive';
      await database.insertIssuedCertificate(
        IssuedCertificate(
          id: certificateId,
          patientId: 'patient-1',
          patientName: 'Maria Santos',
          certificateType: 'Medical Certificate',
          purpose: 'Work clearance',
          issuedBy: 'Dr. Ana Cruz',
          issuedAt: DateTime(2026, 11, 20),
        ),
      );

      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(database),
          currentUserProvider.overrideWith((ref) => _superAdmin()),
          clinicsProvider.overrideWith((ref) async => const <Clinic>[]),
          patientsProvider.overrideWith((ref) async => const <Patient>[]),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const ToastificationWrapper(
            child: MaterialApp(home: Scaffold(body: CertificatesScreen())),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Issued Registry'));
      await tester.pumpAndSettle();

      expect(find.text('ID: $certificateId'), findsOneWidget);
      expect(find.byTooltip('Move to Archive'), findsOneWidget);
      await tester.tap(find.byTooltip('Move to Archive'));
      await tester.pumpAndSettle();
      expect(find.text('Move Certificate to Archive'), findsOneWidget);

      await tester.tap(find.text('Move to Archive').last);
      await tester.pumpAndSettle();

      expect(
        (await database.getIssuedCertificates())
            .singleWhere((item) => item.id == certificateId)
            .isArchived,
        isTrue,
      );
      expect(
        (await container.read(
          issuedCertificatesProvider.future,
        )).map((item) => item.id),
        isEmpty,
      );
      expect(
        (await container.read(
          archivedCertificatesProvider.future,
        )).map((item) => item.id),
        [certificateId],
      );
    },
  );

  testWidgets(
    'RHU card action archives the unit and never calls permanent deletion',
    (tester) async {
      _setWideScreen(tester);
      _clearToastsAfterTest(tester);
      final clinic = Clinic(
        id: 'rhu-archive-1',
        name: 'RHU Archive Test',
        code: 'RHU-AT',
      );
      final repository = _FakeClinicRepository(clinic);
      final container = ProviderContainer(
        overrides: [
          clinicRepositoryProvider.overrideWithValue(repository),
          clinicsProvider.overrideWith((ref) => repository.getClinics()),
          currentUserProvider.overrideWith((ref) => _superAdmin()),
          usersProvider.overrideWith((ref) async => const <User>[]),
          patientsProvider.overrideWith((ref) async => const <Patient>[]),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const ToastificationWrapper(
            child: MaterialApp(home: RhuManagementScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('RHU Archive Test'), findsOneWidget);
      expect(find.byTooltip('Move to Archive'), findsOneWidget);
      await tester.tap(find.byTooltip('Move to Archive'));
      await tester.pumpAndSettle();
      expect(find.text('Move RHU to Archive'), findsOneWidget);

      await tester.tap(find.text('Move to Archive').last);
      await tester.pumpAndSettle();

      expect(repository.archivedClinicId, clinic.id);
      expect(repository.deletedClinicId, isNull);
      expect(find.text('RHU Archive Test'), findsNothing);
    },
  );

  testWidgets('RHU edit dialog archives the unit instead of deleting it', (
    tester,
  ) async {
    _setWideScreen(tester);
    _clearToastsAfterTest(tester);
    final clinic = Clinic(
      id: 'rhu-edit-archive-1',
      name: 'RHU Edit Archive Test',
      code: 'RHU-EA',
    );
    final repository = _FakeClinicRepository(clinic);
    final container = ProviderContainer(
      overrides: [
        clinicRepositoryProvider.overrideWithValue(repository),
        clinicsProvider.overrideWith((ref) => repository.getClinics()),
        currentUserProvider.overrideWith((ref) => _superAdmin()),
        usersProvider.overrideWith((ref) async => const <User>[]),
        patientsProvider.overrideWith((ref) async => const <Patient>[]),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const ToastificationWrapper(
          child: MaterialApp(home: RhuManagementScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Edit Facility'));
    await tester.pumpAndSettle();
    expect(find.text('Move to Archive'), findsOneWidget);

    await tester.tap(find.text('Move to Archive'));
    await tester.pumpAndSettle();
    expect(find.text('Move RHU to Archive'), findsOneWidget);
    await tester.tap(find.text('Move to Archive').last);
    await tester.pumpAndSettle();

    expect(repository.archivedClinicId, clinic.id);
    expect(repository.deletedClinicId, isNull);
  });
}
