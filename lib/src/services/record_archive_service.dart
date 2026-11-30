import '../database/simple_database.dart';
import '../models/models.dart';
import 'audit_service.dart';
import 'document_service.dart';

/// Moves documents and certificates to the Archive, restores them, and
/// deletes them for good. Accounts and RHUs have their own repositories
/// (AuthRepository.setUserArchived, ClinicRepository.setClinicArchived).
class RecordArchiveService {
  RecordArchiveService(this._db, this._audit);

  final SimpleDatabase _db;
  final AuditService _audit;

  /// Synced records go back into the upload queue when they change.
  static int? _pending(int? syncStatus) => syncStatus == 0 ? 2 : syncStatus;

  Future<void> setDocumentArchived(
    MedicalDocument document, {
    required bool archived,
    required String actorUserId,
  }) async {
    await _db.updateDocument(
      document.copyWith(
        status: archived ? DocumentStatus.archived : DocumentStatus.active,
        updatedAt: DateTime.now(),
        syncStatus: _pending(document.syncStatus),
      ),
    );
    await _audit.logAction(
      userId: actorUserId,
      action: archived ? AuditAction.delete : AuditAction.restore,
      entityType: AuditEntityTypes.document,
      entityId: document.id,
      patientId: document.patientId,
      description: archived
          ? 'Archived document "${document.title}"'
          : 'Restored document "${document.title}" from archive',
    );
  }

  /// Removes the document everywhere. Returns a message when the record is
  /// gone but its stored file could not be removed from this device.
  Future<String?> permanentlyDeleteDocument(
    MedicalDocument document, {
    required String actorUserId,
  }) async {
    await _db.deleteDocument(document.id);
    await _audit.logAction(
      userId: actorUserId,
      action: AuditAction.delete,
      entityType: AuditEntityTypes.document,
      entityId: document.id,
      patientId: document.patientId,
      description: 'Permanently deleted document "${document.title}"',
    );
    try {
      await DocumentService.deleteDocument(document.filePath);
      return null;
    } catch (e) {
      return '$e';
    }
  }

  Future<void> setCertificateArchived(
    IssuedCertificate certificate, {
    required bool archived,
    required String actorUserId,
  }) async {
    await _db.insertIssuedCertificate(
      certificate.copyWith(
        archivedAt: archived ? DateTime.now() : null,
        clearArchivedAt: !archived,
      ),
    );
    await _audit.logAction(
      userId: actorUserId,
      action: archived ? AuditAction.delete : AuditAction.restore,
      entityType: AuditEntityTypes.certificate,
      entityId: certificate.id,
      patientId: certificate.patientId,
      description: archived
          ? 'Archived ${certificate.certificateType} for ${certificate.patientName}'
          : 'Restored ${certificate.certificateType} for ${certificate.patientName} from archive',
    );
  }

  Future<void> permanentlyDeleteCertificate(
    IssuedCertificate certificate, {
    required String actorUserId,
  }) async {
    await _db.deleteIssuedCertificate(certificate.id);
    await _audit.logAction(
      userId: actorUserId,
      action: AuditAction.delete,
      entityType: AuditEntityTypes.certificate,
      entityId: certificate.id,
      patientId: certificate.patientId,
      description:
          'Permanently deleted ${certificate.certificateType} for ${certificate.patientName}',
    );
  }
}
