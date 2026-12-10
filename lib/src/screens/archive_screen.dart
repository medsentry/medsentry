import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/models.dart';
import '../providers/providers.dart';
import '../services/app_notification.dart';
import '../utils/date_time_format.dart';
import '../widgets/action_feedback.dart';
import '../widgets/app_confirm_dialog.dart';
import '../widgets/layout/responsive_layout.dart';
import '../widgets/loading_state.dart';
import '../widgets/screen_kit.dart';

enum _ArchiveCategory {
  patients('Patients', Icons.people_outline_rounded),
  documents('Documents', Icons.folder_outlined),
  certificates('Certificates', Icons.description_outlined),
  staff('Accounts', Icons.manage_accounts_outlined),
  rhus('RHU Units', Icons.domain_outlined);

  const _ArchiveCategory(this.label, this.icon);
  final String label;
  final IconData icon;
}

class ArchiveScreen extends ConsumerStatefulWidget {
  const ArchiveScreen({super.key});

  @override
  ConsumerState<ArchiveScreen> createState() => _ArchiveScreenState();
}

class _ArchiveScreenState extends ConsumerState<ArchiveScreen> {
  _ArchiveCategory _selectedCategory = _ArchiveCategory.patients;

  @override
  Widget build(BuildContext context) {
    final currentUser = ref.watch(currentUserProvider);
    final isSuperAdmin = currentUser?.isSuperAdmin ?? false;
    final canDeletePatients =
        currentUser?.permissions.canDeletePatientRecords ?? false;
    final isMobile = ResponsiveBreakpoints.isMobile(context);
    final t = ScreenTokens.of(context);

    final patientsAsync = ref.watch(archivedPatientsProvider);
    final docsAsync = ref.watch(archivedDocumentsProvider);
    final certsAsync = ref.watch(archivedCertificatesProvider);
    final usersAsync = ref.watch(archivedUsersProvider);
    final clinicsAsync = isSuperAdmin
        ? ref.watch(archivedClinicsProvider)
        : const AsyncValue<List<Clinic>>.data([]);

    final visibleCategories = [
      _ArchiveCategory.patients,
      _ArchiveCategory.documents,
      _ArchiveCategory.certificates,
      _ArchiveCategory.staff,
      if (isSuperAdmin) _ArchiveCategory.rhus,
    ];

    if (!visibleCategories.contains(_selectedCategory)) {
      _selectedCategory = _ArchiveCategory.patients;
    }

    int? countFor(_ArchiveCategory cat) => switch (cat) {
      _ArchiveCategory.patients => patientsAsync.valueOrNull?.length,
      _ArchiveCategory.documents => docsAsync.valueOrNull?.length,
      _ArchiveCategory.certificates => certsAsync.valueOrNull?.length,
      _ArchiveCategory.staff => usersAsync.valueOrNull?.length,
      _ArchiveCategory.rhus => clinicsAsync.valueOrNull?.length,
    };

    final totalCount = [
      patientsAsync.valueOrNull?.length ?? 0,
      docsAsync.valueOrNull?.length ?? 0,
      certsAsync.valueOrNull?.length ?? 0,
      usersAsync.valueOrNull?.length ?? 0,
      if (isSuperAdmin) clinicsAsync.valueOrNull?.length ?? 0,
    ].fold<int>(0, (sum, n) => sum + n);

    final subtitle = switch (totalCount) {
      0 =>
        'No archived records found. Archived patients, documents, certificates, and accounts appear here.',
      1 => '1 archived item across the system. Restore it to make it active again.',
      final n =>
        '$n archived items across the system. Restore any item to make it active again.',
    };

    return SingleChildScrollView(
      padding: EdgeInsets.all(isMobile ? 16.0 : 24.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScreenHeader(
            icon: Icons.inventory_2_outlined,
            title: 'Archive & Recovery',
            subtitle: subtitle,
          ),
          const SizedBox(height: 16),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final category in visibleCategories) ...[
                  _CategoryTabChip(
                    category: category,
                    count: countFor(category),
                    selected: _selectedCategory == category,
                    tokens: t,
                    onTap: () => setState(() => _selectedCategory = category),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          switch (_selectedCategory) {
            _ArchiveCategory.patients => _buildPatientsView(
              context,
              patientsAsync,
              t: t,
              isMobile: isMobile,
              canDelete: canDeletePatients,
            ),
            _ArchiveCategory.documents => _buildDocumentsView(
              context,
              docsAsync,
              t: t,
              isMobile: isMobile,
            ),
            _ArchiveCategory.certificates => _buildCertificatesView(
              context,
              certsAsync,
              t: t,
              isMobile: isMobile,
            ),
            _ArchiveCategory.staff => _buildUsersView(
              context,
              usersAsync,
              t: t,
              isMobile: isMobile,
            ),
            _ArchiveCategory.rhus => _buildClinicsView(
              context,
              clinicsAsync,
              t: t,
              isMobile: isMobile,
            ),
          },
        ],
      ),
    );
  }

  Widget _buildPatientsView(
    BuildContext context,
    AsyncValue<List<Patient>> patientsAsync, {
    required ScreenTokens t,
    required bool isMobile,
    required bool canDelete,
  }) {
    return patientsAsync.when(
      skipLoadingOnReload: true,
      data: (patients) {
        if (patients.isEmpty) {
          return const EmptyPanel(
            icon: Icons.people_outline_rounded,
            message: 'No archived patient records',
            detail:
                'Patients you archive from the registry appear here until they are restored.',
          );
        }
        return RowsPanel(
          children: [
            for (final patient in patients)
              _ArchiveItemTile(
                tokens: t,
                isMobile: isMobile,
                initials: _initialsFor(patient.fullName),
                title: patient.fullName,
                subtitle:
                    'ID: ${patient.id}'
                    '${patient.archivedAt != null ? ' · Archived ${formatDateTime12h(patient.archivedAt!)}' : ''}',
                onView: () => context.go('/patients/${patient.id}'),
                onRestore: () => _restorePatient(context, patient),
                onDelete: canDelete
                    ? () => _permanentlyDeletePatient(context, patient)
                    : null,
              ),
          ],
        );
      },
      loading: () => const LoadingState(),
      error: (error, _) => AppErrorState(
        title: 'Archived patients could not be loaded',
        error: error,
        onRetry: () => ref.invalidate(archivedPatientsProvider),
      ),
    );
  }

  Widget _buildDocumentsView(
    BuildContext context,
    AsyncValue<List<MedicalDocument>> docsAsync, {
    required ScreenTokens t,
    required bool isMobile,
  }) {
    return docsAsync.when(
      skipLoadingOnReload: true,
      data: (docs) {
        if (docs.isEmpty) {
          return const EmptyPanel(
            icon: Icons.folder_outlined,
            message: 'No archived documents',
            detail:
                'Documents you archive appear here until they are restored or deleted.',
          );
        }
        return RowsPanel(
          children: [
            for (final doc in docs)
              _ArchiveItemTile(
                tokens: t,
                isMobile: isMobile,
                icon: Icons.description_outlined,
                title: doc.title,
                subtitle:
                    '${doc.typeDisplay} · Patient ID: ${doc.patientId}'
                    '${doc.updatedAt != null ? ' · Archived ${formatDateTime12h(doc.updatedAt!)}' : ''}',
                onView: () => context.go('/patients/${doc.patientId}'),
                onRestore: () => _restoreDocument(context, doc),
                onDelete: () => _permanentlyDeleteDocument(context, doc),
              ),
          ],
        );
      },
      loading: () => const LoadingState(),
      error: (error, _) => AppErrorState(
        title: 'Archived documents could not be loaded',
        error: error,
        onRetry: () => ref.invalidate(archivedDocumentsProvider),
      ),
    );
  }

  Widget _buildCertificatesView(
    BuildContext context,
    AsyncValue<List<IssuedCertificate>> certsAsync, {
    required ScreenTokens t,
    required bool isMobile,
  }) {
    return certsAsync.when(
      skipLoadingOnReload: true,
      data: (certs) {
        if (certs.isEmpty) {
          return const EmptyPanel(
            icon: Icons.description_outlined,
            message: 'No archived certificates',
            detail:
                'Issued certificates you archive appear here until they are restored.',
          );
        }
        return RowsPanel(
          children: [
            for (final cert in certs)
              _ArchiveItemTile(
                tokens: t,
                isMobile: isMobile,
                icon: Icons.verified_outlined,
                title: '${cert.certificateType} — ${cert.patientName}',
                subtitle:
                    'Issued ${formatDateTime12h(cert.issuedAt)}'
                    '${cert.archivedAt != null ? ' · Archived ${formatDateTime12h(cert.archivedAt!)}' : ''}',
                onRestore: () => _restoreCertificate(context, cert),
                onDelete: () => _permanentlyDeleteCertificate(context, cert),
              ),
          ],
        );
      },
      loading: () => const LoadingState(),
      error: (error, _) => AppErrorState(
        title: 'Archived certificates could not be loaded',
        error: error,
        onRetry: () => ref.invalidate(archivedCertificatesProvider),
      ),
    );
  }

  Widget _buildUsersView(
    BuildContext context,
    AsyncValue<List<User>> usersAsync, {
    required ScreenTokens t,
    required bool isMobile,
  }) {
    return usersAsync.when(
      skipLoadingOnReload: true,
      data: (users) {
        if (users.isEmpty) {
          return const EmptyPanel(
            icon: Icons.manage_accounts_outlined,
            message: 'No deleted or archived accounts',
            detail:
                'Deleted or deactivated accounts appear here with options to recover or permanently delete them.',
          );
        }
        return RowsPanel(
          children: [
            for (final user in users)
              _ArchiveItemTile(
                tokens: t,
                isMobile: isMobile,
                initials: user.initials,
                title: user.fullName,
                subtitle:
                    '${user.roleDisplayName} · ${user.email}'
                    '${user.archivedAt != null ? ' · Archived ${formatDateTime12h(user.archivedAt!)}' : ''}',
                restoreLabel: 'Recover Account',
                deleteLabel: 'Delete Permanently',
                onRestore: () => _restoreUser(context, user),
                onDelete: () => _permanentlyDeleteUser(context, user),
              ),
          ],
        );
      },
      loading: () => const LoadingState(),
      error: (error, _) => AppErrorState(
        title: 'Archived staff accounts could not be loaded',
        error: error,
        onRetry: () => ref.invalidate(archivedUsersProvider),
      ),
    );
  }

  Widget _buildClinicsView(
    BuildContext context,
    AsyncValue<List<Clinic>> clinicsAsync, {
    required ScreenTokens t,
    required bool isMobile,
  }) {
    return clinicsAsync.when(
      skipLoadingOnReload: true,
      data: (clinics) {
        if (clinics.isEmpty) {
          return const EmptyPanel(
            icon: Icons.domain_outlined,
            message: 'No archived RHU units',
            detail:
                'Archived Rural Health Units appear here until restored or deleted.',
          );
        }
        return RowsPanel(
          children: [
            for (final clinic in clinics)
              _ArchiveItemTile(
                tokens: t,
                isMobile: isMobile,
                icon: Icons.domain_outlined,
                title: clinic.name,
                subtitle:
                    '${clinic.address ?? 'No address'}'
                    '${clinic.archivedAt != null ? ' · Archived ${formatDateTime12h(clinic.archivedAt!)}' : ''}',
                onRestore: () => _restoreClinic(context, clinic),
                onDelete: () => _permanentlyDeleteClinic(context, clinic),
              ),
          ],
        );
      },
      loading: () => const LoadingState(),
      error: (error, _) => AppErrorState(
        title: 'Archived RHU units could not be loaded',
        error: error,
        onRetry: () => ref.invalidate(archivedClinicsProvider),
      ),
    );
  }

  String _initialsFor(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '?';
    return trimmed
        .split(RegExp(r'\s+'))
        .map((e) => e.isNotEmpty ? e[0] : '')
        .take(2)
        .join()
        .toUpperCase();
  }

  Future<void> _restorePatient(BuildContext context, Patient patient) async {
    final userId = ref.read(currentUserProvider)?.id ?? 'system';
    try {
      await AppProgressDialog.run(
        context,
        message: 'Restoring ${patient.fullName}…',
        action: () => ref
            .read(patientRepositoryProvider)
            .restorePatient(patient.id, userId),
      );
    } catch (error) {
      AppNotification.error(
        title: 'Patient not restored',
        message: describeActionError(error),
      );
      return;
    }
    ref.invalidate(archivedPatientsProvider);
    ref.invalidate(patientsProvider);
    AppNotification.success(
      title: 'Patient restored',
      message: '${patient.fullName} is back in the registry.',
    );
  }

  Future<void> _permanentlyDeletePatient(
    BuildContext context,
    Patient patient,
  ) async {
    final userId = ref.read(currentUserProvider)?.id ?? 'system';
    final deleted = await AppConfirmDialog.show(
      context,
      title: 'Permanently Delete Patient Record',
      message:
          'Are you sure you want to permanently delete ${patient.fullName} (${patient.id}) and all associated documents? This action cannot be undone.',
      confirmLabel: 'Delete Forever',
      busyLabel: 'Deleting…',
      doneLabel: 'Deleted',
      cancelLabel: 'Cancel',
      isDestructive: true,
      icon: Icons.delete_forever_outlined,
      type: ConfirmDialogType.danger,
      action: () => ref
          .read(patientRepositoryProvider)
          .permanentlyDeletePatient(patient.id, userId),
    );
    if (!deleted) return;
    ref.invalidate(archivedPatientsProvider);
    ref.invalidate(patientsProvider);
    AppNotification.success(
      title: 'Patient deleted',
      message: '${patient.fullName} was permanently deleted.',
    );
  }

  Future<void> _restoreDocument(
    BuildContext context,
    MedicalDocument document,
  ) async {
    final userId = ref.read(currentUserProvider)?.id ?? 'system';
    try {
      await AppProgressDialog.run(
        context,
        message: 'Restoring ${document.title}…',
        action: () => ref
            .read(recordArchiveServiceProvider)
            .setDocumentArchived(document, archived: false, actorUserId: userId),
      );
    } catch (error) {
      AppNotification.error(
        title: 'Document not restored',
        message: describeActionError(error),
      );
      return;
    }
    ref.invalidate(archivedDocumentsProvider);
    ref.invalidate(documentsProvider);
    AppNotification.success(
      title: 'Document restored',
      message: '${document.title} is active again.',
    );
  }

  Future<void> _permanentlyDeleteDocument(
    BuildContext context,
    MedicalDocument document,
  ) async {
    final userId = ref.read(currentUserProvider)?.id ?? 'system';
    final deleted = await AppConfirmDialog.show(
      context,
      title: 'Permanently Delete Document',
      message:
          'Are you sure you want to permanently delete "${document.title}"? This action cannot be undone.',
      confirmLabel: 'Delete Forever',
      busyLabel: 'Deleting…',
      doneLabel: 'Deleted',
      cancelLabel: 'Cancel',
      isDestructive: true,
      icon: Icons.delete_forever_outlined,
      type: ConfirmDialogType.danger,
      action: () => ref
          .read(recordArchiveServiceProvider)
          .permanentlyDeleteDocument(document, actorUserId: userId),
    );
    if (!deleted) return;
    ref.invalidate(archivedDocumentsProvider);
    ref.invalidate(documentsProvider);
    AppNotification.success(
      title: 'Document deleted',
      message: '"${document.title}" was permanently deleted.',
    );
  }

  Future<void> _restoreCertificate(
    BuildContext context,
    IssuedCertificate certificate,
  ) async {
    final userId = ref.read(currentUserProvider)?.id ?? 'system';
    try {
      await AppProgressDialog.run(
        context,
        message: 'Restoring certificate…',
        action: () => ref
            .read(recordArchiveServiceProvider)
            .setCertificateArchived(
              certificate,
              archived: false,
              actorUserId: userId,
            ),
      );
    } catch (error) {
      AppNotification.error(
        title: 'Certificate not restored',
        message: describeActionError(error),
      );
      return;
    }
    ref.invalidate(archivedCertificatesProvider);
    ref.invalidate(issuedCertificatesProvider);
    AppNotification.success(
      title: 'Certificate restored',
      message:
          '${certificate.certificateType} for ${certificate.patientName} is active again.',
    );
  }

  Future<void> _permanentlyDeleteCertificate(
    BuildContext context,
    IssuedCertificate certificate,
  ) async {
    final userId = ref.read(currentUserProvider)?.id ?? 'system';
    final deleted = await AppConfirmDialog.show(
      context,
      title: 'Permanently Delete Certificate',
      message:
          'Are you sure you want to permanently delete ${certificate.certificateType} for ${certificate.patientName}? This action cannot be undone.',
      confirmLabel: 'Delete Forever',
      busyLabel: 'Deleting…',
      doneLabel: 'Deleted',
      cancelLabel: 'Cancel',
      isDestructive: true,
      icon: Icons.delete_forever_outlined,
      type: ConfirmDialogType.danger,
      action: () => ref
          .read(recordArchiveServiceProvider)
          .permanentlyDeleteCertificate(certificate, actorUserId: userId),
    );
    if (!deleted) return;
    ref.invalidate(archivedCertificatesProvider);
    ref.invalidate(issuedCertificatesProvider);
    AppNotification.success(
      title: 'Certificate deleted',
      message: 'Certificate was permanently deleted.',
    );
  }

  Future<void> _restoreUser(BuildContext context, User user) async {
    final actorId = ref.read(currentUserProvider)?.id ?? 'system';
    try {
      await AppProgressDialog.run(
        context,
        message: 'Restoring ${user.fullName}…',
        action: () => ref
            .read(authRepositoryProvider)
            .setUserArchived(user.id, actorId, archived: false),
      );
    } catch (error) {
      AppNotification.error(
        title: 'Account not restored',
        message: describeActionError(error),
      );
      return;
    }
    ref.invalidate(archivedUsersProvider);
    ref.invalidate(usersProvider);
    AppNotification.success(
      title: 'Account restored',
      message: '${user.fullName} is active again.',
    );
  }

  Future<void> _permanentlyDeleteUser(BuildContext context, User user) async {
    final actorId = ref.read(currentUserProvider)?.id ?? 'system';
    final deleted = await AppConfirmDialog.show(
      context,
      title: 'Permanently Delete Staff Account',
      message:
          'Are you sure you want to permanently delete ${user.fullName} (${user.email})? This action cannot be undone.',
      confirmLabel: 'Delete Forever',
      busyLabel: 'Deleting…',
      doneLabel: 'Deleted',
      cancelLabel: 'Cancel',
      isDestructive: true,
      icon: Icons.delete_forever_outlined,
      type: ConfirmDialogType.danger,
      action: () => ref.read(authRepositoryProvider).deleteUser(user.id, actorId),
    );
    if (!deleted) return;
    ref.invalidate(archivedUsersProvider);
    ref.invalidate(usersProvider);
    AppNotification.success(
      title: 'Account deleted',
      message: '${user.fullName} was permanently deleted.',
    );
  }

  Future<void> _restoreClinic(BuildContext context, Clinic clinic) async {
    final actorId = ref.read(currentUserProvider)?.id ?? 'system';
    try {
      await AppProgressDialog.run(
        context,
        message: 'Restoring ${clinic.name}…',
        action: () => ref
            .read(clinicRepositoryProvider)
            .setClinicArchived(clinic.id, archived: false, actorUserId: actorId),
      );
    } catch (error) {
      AppNotification.error(
        title: 'RHU unit not restored',
        message: describeActionError(error),
      );
      return;
    }
    ref.invalidate(archivedClinicsProvider);
    ref.invalidate(clinicsProvider);
    AppNotification.success(
      title: 'RHU unit restored',
      message: '${clinic.name} is active again.',
    );
  }

  Future<void> _permanentlyDeleteClinic(
    BuildContext context,
    Clinic clinic,
  ) async {
    final actorId = ref.read(currentUserProvider)?.id ?? 'system';
    final deleted = await AppConfirmDialog.show(
      context,
      title: 'Permanently Delete RHU Unit',
      message:
          'Are you sure you want to permanently delete ${clinic.name}? This action cannot be undone.',
      confirmLabel: 'Delete Forever',
      busyLabel: 'Deleting…',
      doneLabel: 'Deleted',
      cancelLabel: 'Cancel',
      isDestructive: true,
      icon: Icons.delete_forever_outlined,
      type: ConfirmDialogType.danger,
      action: () => ref
          .read(clinicRepositoryProvider)
          .deleteClinic(clinic.id, actorUserId: actorId),
    );
    if (!deleted) return;
    ref.invalidate(archivedClinicsProvider);
    ref.invalidate(clinicsProvider);
    AppNotification.success(
      title: 'RHU unit deleted',
      message: '${clinic.name} was permanently deleted.',
    );
  }
}

class _CategoryTabChip extends StatelessWidget {
  const _CategoryTabChip({
    required this.category,
    required this.count,
    required this.selected,
    required this.tokens,
    required this.onTap,
  });

  final _ArchiveCategory category;
  final int? count;
  final bool selected;
  final ScreenTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? t.accentSubtle : t.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? t.accent : t.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              category.icon,
              size: 16,
              color: selected ? t.accent : t.muted,
            ),
            const SizedBox(width: 6),
            Text(
              category.label,
              style: TextStyle(
                fontFamily: AppType.family,
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? t.accent : t.text,
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: selected
                      ? t.accent.withValues(alpha: 0.16)
                      : (t.isDark
                            ? AppColors.inputSurface
                            : AppColors.lightElevatedSurface),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontFamily: AppType.family,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: selected ? t.accent : t.muted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ArchiveItemTile extends StatelessWidget {
  const _ArchiveItemTile({
    required this.tokens,
    required this.isMobile,
    this.initials,
    this.icon,
    required this.title,
    required this.subtitle,
    this.restoreLabel = 'Restore',
    this.deleteLabel,
    this.onView,
    required this.onRestore,
    this.onDelete,
  });

  final ScreenTokens tokens;
  final bool isMobile;
  final String? initials;
  final IconData? icon;
  final String title;
  final String subtitle;
  final String restoreLabel;
  final String? deleteLabel;
  final VoidCallback? onView;
  final VoidCallback onRestore;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: t.isDark
              ? AppColors.inputSurface
              : AppColors.lightElevatedSurface,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: t.border),
        ),
        alignment: Alignment.center,
        child: icon != null
            ? Icon(icon, size: 18, color: t.muted)
            : Text(
                initials ?? '?',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: t.muted,
                ),
              ),
      ),
      title: Text(
        title,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 15,
          color: t.text,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          fontSize: 13,
          color: t.muted,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      trailing: isMobile
          ? PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              tooltip: 'Actions',
              onSelected: (value) {
                if (value == 'view') {
                  onView?.call();
                } else if (value == 'restore') {
                  onRestore();
                } else if (value == 'delete') {
                  onDelete?.call();
                }
              },
              itemBuilder: (context) => [
                if (onView != null)
                  const PopupMenuItem(
                    value: 'view',
                    child: ListTile(
                      leading: Icon(Icons.visibility_outlined),
                      title: Text('View Record'),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                    ),
                  ),
                PopupMenuItem(
                  value: 'restore',
                  child: ListTile(
                    leading: const Icon(Icons.unarchive_outlined),
                    title: Text(restoreLabel),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
                ),
                if (onDelete != null)
                  const PopupMenuItem(
                    value: 'delete',
                    child: ListTile(
                      leading: Icon(
                        Icons.delete_forever_outlined,
                        color: AppColors.dangerRed,
                      ),
                      title: Text(
                        'Delete Permanently',
                        style: TextStyle(color: AppColors.dangerRed),
                      ),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                    ),
                  ),
              ],
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (onView != null) ...[
                  OutlinedButton.icon(
                    onPressed: onView,
                    icon: const Icon(Icons.visibility_outlined, size: 16),
                    label: const Text('View'),
                    style: t.outlinedButton,
                  ),
                  const SizedBox(width: 8),
                ],
                FilledButton.icon(
                  onPressed: onRestore,
                  icon: const Icon(Icons.unarchive_outlined, size: 16),
                  label: Text(restoreLabel),
                  style: t.filledButton,
                ),
                if (onDelete != null) ...[
                  const SizedBox(width: 6),
                  if (deleteLabel != null)
                    OutlinedButton.icon(
                      onPressed: onDelete,
                      icon: const Icon(
                        Icons.delete_forever_outlined,
                        size: 16,
                        color: AppColors.dangerRed,
                      ),
                      label: Text(
                        deleteLabel!,
                        style: const TextStyle(color: AppColors.dangerRed),
                      ),
                      style: t.outlinedButton.copyWith(
                        side: WidgetStatePropertyAll(
                          BorderSide(
                            color: AppColors.dangerRed.withValues(alpha: 0.45),
                          ),
                        ),
                      ),
                    )
                  else
                    IconButton(
                      tooltip: 'Delete Permanently',
                      icon: const Icon(
                        Icons.delete_forever_outlined,
                        size: 18,
                        color: AppColors.dangerRed,
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: onDelete,
                    ),
                ],
              ],
            ),
    );
  }
}
