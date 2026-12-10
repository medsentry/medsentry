import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medsentry/src/database/simple_database.dart';
import 'package:medsentry/src/models/models.dart';
import 'package:medsentry/src/providers/providers.dart';
import 'package:medsentry/src/repositories/auth_repository.dart';
import 'package:medsentry/src/screens/archive_screen.dart';
import 'package:medsentry/src/services/audit_service.dart';
import 'package:toastification/toastification.dart';

class _FakeArchiveAuthRepository extends AuthRepository {
  _FakeArchiveAuthRepository() : super(SimpleDatabase(), AuditService());

  String? recoveredUserId;
  String? deletedUserId;

  @override
  Future<void> setUserArchived(
    String id,
    String actorUserId, {
    required bool archived,
  }) async {
    if (!archived) {
      recoveredUserId = id;
    }
  }

  @override
  Future<void> deleteUser(String id, String deletedByUserId) async {
    deletedUserId = id;
  }
}

void main() {
  test('archived account list matches admin account-management scope', () async {
    final archivedAt = DateTime(2026, 11, 20, 10, 30);
    final admin = User(
      id: 'admin-1',
      clinicId: 'rhu-01',
      email: 'admin@example.com',
      firstName: 'RHU',
      lastName: 'Admin',
      role: UserRole.admin,
      isActive: true,
      pinEnabled: false,
    );
    final accounts = [
      User(
        id: 'staff-archived',
        clinicId: 'rhu-01',
        email: 'staff@example.com',
        firstName: 'Maria',
        lastName: 'Santos',
        role: UserRole.staff,
        isActive: false,
        pinEnabled: false,
        archivedAt: archivedAt,
      ),
      User(
        id: 'admin-archived',
        clinicId: 'rhu-01',
        email: 'other-admin@example.com',
        firstName: 'Other',
        lastName: 'Admin',
        role: UserRole.admin,
        isActive: false,
        pinEnabled: false,
        archivedAt: archivedAt,
      ),
      User(
        id: 'other-clinic-staff',
        clinicId: 'rhu-02',
        email: 'other-staff@example.com',
        firstName: 'Other',
        lastName: 'Staff',
        role: UserRole.staff,
        isActive: false,
        pinEnabled: false,
        archivedAt: archivedAt,
      ),
      User(
        id: 'inactive-not-archived',
        clinicId: 'rhu-01',
        email: 'inactive@example.com',
        firstName: 'Inactive',
        lastName: 'Staff',
        role: UserRole.staff,
        isActive: false,
        pinEnabled: false,
      ),
    ];
    final container = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWith((ref) => admin),
        usersProvider.overrideWith((ref) async => accounts),
      ],
    );
    addTearDown(container.dispose);

    final archived = await container.read(archivedUsersProvider.future);

    expect(archived.map((user) => user.id), ['staff-archived']);
  });

  testWidgets(
    'ArchiveScreen displays deleted accounts with Recover Account and Delete Permanently actions',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(() => tester.view.resetPhysicalSize());
      addTearDown(() => tester.view.resetDevicePixelRatio());

      final authRepo = _FakeArchiveAuthRepository();
      final superAdmin = User(
        id: 'super-1',
        email: 'superadmin@gmail.com',
        firstName: 'System',
        lastName: 'SuperAdmin',
        role: UserRole.superAdmin,
        isActive: true,
        pinEnabled: false,
      );
      final archivedAccount = User(
        id: 'staff-archived-1',
        clinicId: 'rhu-01',
        email: 'archived.staff@gmail.com',
        firstName: 'Maria',
        lastName: 'Santos',
        role: UserRole.staff,
        isActive: false,
        pinEnabled: false,
        archivedAt: DateTime(2026, 11, 20, 10, 30),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWith((ref) => superAdmin),
            authRepositoryProvider.overrideWithValue(authRepo),
            archivedPatientsProvider.overrideWith((ref) async => const []),
            archivedDocumentsProvider.overrideWith((ref) async => const []),
            archivedCertificatesProvider.overrideWith((ref) async => const []),
            archivedUsersProvider.overrideWith((ref) async => [archivedAccount]),
            archivedClinicsProvider.overrideWith((ref) async => const []),
          ],
          child: const ToastificationWrapper(
            child: MaterialApp(home: Scaffold(body: ArchiveScreen())),
          ),
        ),
      );

      await tester.pumpAndSettle();

      await tester.tap(find.text('Accounts'));
      await tester.pumpAndSettle();

      expect(find.text('Maria Santos'), findsOneWidget);
      expect(find.textContaining('archived.staff@gmail.com'), findsOneWidget);
      expect(find.text('Recover Account'), findsOneWidget);
      expect(find.text('Delete Permanently'), findsOneWidget);

      await tester.tap(find.text('Recover Account'));
      await tester.pumpAndSettle();
      expect(authRepo.recoveredUserId, 'staff-archived-1');

      await tester.tap(find.text('Delete Permanently'));
      await tester.pumpAndSettle();
      expect(find.text('Permanently Delete Staff Account'), findsOneWidget);

      await tester.tap(find.text('Delete Forever'));
      await tester.pumpAndSettle();
      expect(authRepo.deletedUserId, 'staff-archived-1');
    },
  );
}
