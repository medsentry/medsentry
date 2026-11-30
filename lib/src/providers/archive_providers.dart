import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../services/record_archive_service.dart';
import 'providers.dart';

final recordArchiveServiceProvider = Provider<RecordArchiveService>((ref) {
  return RecordArchiveService(
    ref.watch(databaseProvider),
    ref.watch(auditServiceProvider),
  );
});

/// Archived accounts the signed-in user may manage: every account for a
/// Super Admin, their own RHU's (excluding Super Admins) for an Admin.
final archivedUsersProvider = FutureProvider<List<User>>((ref) async {
  final actor = ref.watch(currentUserProvider);
  final users = await ref.watch(usersProvider.future);
  return users.where((u) {
    if (!u.isArchived) return false;
    if (actor == null) return false;
    if (actor.isSuperAdmin) return true;
    return u.role != UserRole.superAdmin && u.clinicId == actor.clinicId;
  }).toList()..sort((a, b) => b.archivedAt!.compareTo(a.archivedAt!));
});

final archivedDocumentsProvider = FutureProvider<List<MedicalDocument>>((
  ref,
) async {
  ref.watch(databaseChangesProvider);
  final clinicId = ref.watch(activeClinicIdProvider);
  final documents = await ref
      .watch(databaseProvider)
      .getDocuments(clinicId: clinicId);
  return documents
      .where((d) => d.status == DocumentStatus.archived)
      .toList()
    ..sort(
      (a, b) => (b.updatedAt ?? DateTime(0)).compareTo(a.updatedAt ?? DateTime(0)),
    );
});

final archivedCertificatesProvider = FutureProvider<List<IssuedCertificate>>((
  ref,
) async {
  ref.watch(databaseChangesProvider);
  final clinicId = ref.watch(activeClinicIdProvider);
  final certificates = await ref
      .watch(databaseProvider)
      .getIssuedCertificates(clinicId: clinicId);
  return certificates.where((c) => c.isArchived).toList()
    ..sort((a, b) => b.archivedAt!.compareTo(a.archivedAt!));
});

/// RHUs are managed by Super Admins only.
final archivedClinicsProvider = FutureProvider<List<Clinic>>((ref) async {
  final clinics = await ref.watch(clinicsProvider.future);
  return clinics.where((c) => c.isArchived).toList()
    ..sort((a, b) => b.archivedAt!.compareTo(a.archivedAt!));
});
