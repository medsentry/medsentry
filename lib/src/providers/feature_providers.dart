import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;

import '../database/simple_database.dart';
import '../models/models.dart';
import '../services/certificate_service.dart';
import '../services/certificate_verification_service.dart';
import '../services/notification_service.dart';
import '../utils/file_exporter/file_exporter.dart';
import '../utils/patient_address_data.dart';
import 'providers.dart';

/// Extended dashboard statistics for Admin and Staff roles.
class ExtendedDashboardStats {
  final int totalPatients;
  final int newPatientsToday;
  final int documentsToday;
  final int pendingSyncCount;
  final int activeStaffCount;
  final int failedLoginCount;
  final int archivedPatientCount;
  final int unreadNotifications;
  final List<Patient> recentPatients;
  final List<AuditLog> recentActivity;
  final DateTime timestamp;

  ExtendedDashboardStats({
    required this.totalPatients,
    required this.newPatientsToday,
    required this.documentsToday,
    required this.pendingSyncCount,
    required this.activeStaffCount,
    required this.failedLoginCount,
    required this.archivedPatientCount,
    required this.unreadNotifications,
    required this.recentPatients,
    required this.recentActivity,
    required this.timestamp,
  });
}

final extendedDashboardStatsProvider = FutureProvider<ExtendedDashboardStats>((
  ref,
) async {
  ref.keepAlive();
  ref.watch(databaseChangesProvider);
  final db = ref.watch(databaseProvider);
  final user = ref.watch(currentUserProvider);
  final clinicId = ref.watch(activeClinicIdProvider);
  final notificationTarget = user?.canManageSystemData == true
      ? NotificationTarget.admin
      : NotificationTarget.staff;

  await ref.read(notificationServiceProvider).refreshSystemNotifications();

  final results = await Future.wait([
    db.getPatientCount(clinicId: clinicId),
    db.getTodayPatientCount(clinicId: clinicId),
    db.getTodayDocumentCount(clinicId: clinicId),
    db.getPendingSyncCount(),
    db.getActiveStaffCount(clinicId: clinicId),
    db.getFailedLoginCount(within: const Duration(days: 1), clinicId: clinicId),
    db.getArchivedPatientCount(clinicId: clinicId),
    db.getUnreadNotificationCount(notificationTarget, clinicId: clinicId),
    db.getRecentlyUpdatedPatients(5, clinicId: clinicId),
    db.getStaffActivityLogs(8, clinicId: clinicId),
  ]);

  return ExtendedDashboardStats(
    totalPatients: results[0] as int,
    newPatientsToday: results[1] as int,
    documentsToday: results[2] as int,
    pendingSyncCount: results[3] as int,
    activeStaffCount: results[4] as int,
    failedLoginCount: results[5] as int,
    archivedPatientCount: results[6] as int,
    unreadNotifications: results[7] as int,
    recentPatients: results[8] as List<Patient>,
    recentActivity: results[9] as List<AuditLog>,
    timestamp: DateTime.now(),
  );
});

final notificationServiceProvider = Provider<NotificationService>((ref) {
  return NotificationService(ref.watch(databaseProvider));
});

class SettingsChangesNotifier extends StateNotifier<int> {
  final SimpleDatabase _db;
  StreamSubscription<int>? _subscription;

  SettingsChangesNotifier(this._db) : super(_db.settingsRevision) {
    _subscription = _db.settingsChanges.listen((newRevision) {
      if (mounted) state = newRevision;
    });
  }

  void refresh() {
    state = _db.settingsRevision;
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}

final settingsChangesProvider =
    StateNotifierProvider<SettingsChangesNotifier, int>((ref) {
      final db = ref.watch(databaseProvider);
      return SettingsChangesNotifier(db);
    });

final systemSettingsProvider = FutureProvider<SystemSettings>((ref) async {
  ref.watch(settingsChangesProvider);
  return ref.watch(databaseProvider).getSystemSettings();
});

/// The logo to display: the device's settings logo, or else the super admin's
/// public logo cached before sign-in. Display-only; settings screens keep
/// reading [systemSettingsProvider] so the fallback is never saved.
final brandLogoDataUriProvider = FutureProvider<String>((ref) async {
  final settings = await ref.watch(systemSettingsProvider.future);
  if (settings.logoDataUri.isNotEmpty) return settings.logoDataUri;
  return ref.watch(databaseProvider).getPublicLogoDataUri();
});

final notificationsProvider =
    FutureProvider.family<List<SystemNotification>, NotificationTarget?>((
      ref,
      target,
    ) async {
      ref.watch(databaseChangesProvider);
      final clinicId = ref.watch(activeClinicIdProvider);
      return ref
          .watch(databaseProvider)
          .getNotifications(target: target, clinicId: clinicId);
    });

final archivedPatientsProvider = FutureProvider<List<Patient>>((ref) async {
  ref.watch(databaseChangesProvider);
  final clinicId = ref.watch(activeClinicIdProvider);
  return ref.watch(databaseProvider).getArchivedPatients(clinicId: clinicId);
});

final auditLogsProvider = FutureProvider<List<AuditLog>>((ref) async {
  ref.watch(databaseChangesProvider);
  final clinicId = ref.watch(activeClinicIdProvider);
  return ref.watch(databaseProvider).getAllAuditLogs(clinicId: clinicId);
});

final issuedCertificatesProvider = FutureProvider<List<IssuedCertificate>>((
  ref,
) async {
  ref.watch(databaseChangesProvider);
  final clinicId = ref.watch(activeClinicIdProvider);
  final all = await ref
      .watch(databaseProvider)
      .getIssuedCertificates(clinicId: clinicId);
  // Archived certificates live on the Archive screen.
  return all.where((c) => !c.isArchived).toList();
});

final certificateServiceProvider = Provider<CertificateService>((ref) {
  return CertificateService();
});

final supabaseClientProvider = Provider<SupabaseClient>((ref) {
  return Supabase.instance.client;
});

final certificateVerificationServiceProvider =
    Provider<CertificateVerificationService>((ref) {
      return CertificateVerificationService(ref.watch(supabaseClientProvider));
    });

final fileExporterProvider = Provider<FileExporter>((ref) {
  return createFileExporter();
});

/// The municipality of the signed-in user's RHU, when it can be recognised.
/// Admins and Staff register patients there only, so address pickers lock to
/// it. Super Admins have no RHU and get `null` (every municipality).
final userMunicipalityProvider = Provider<String?>((ref) {
  final clinicId = ref.watch(currentUserProvider)?.clinicId;
  if (clinicId == null) return null;
  final clinics = ref.watch(clinicsProvider).valueOrNull ?? const <Clinic>[];
  final clinic = clinics.where((c) => c.id == clinicId).firstOrNull;
  if (clinic == null) return null;
  return municipalityForFacility(address: clinic.address, name: clinic.name);
});
