import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../database/simple_database.dart';
import '../models/clinic.dart';
import '../models/audit_log.dart';
import '../services/audit_service.dart';
import '../services/document_service.dart';

class ClinicRepository {
  static const _remoteFetchTimeout = Duration(seconds: 5);

  final SimpleDatabase _db;
  final AuditService _auditService;
  final SupabaseClient? _supabase;
  Future<void>? _remoteRefresh;

  ClinicRepository(this._db, this._auditService, [SupabaseClient? supabase])
    : _supabase = supabase ?? (Supabase.instance.client);

  String _generateUuid() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0F) | 0x40;
    bytes[8] = (bytes[8] & 0x3F) | 0x80;

    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<List<Clinic>> getClinics({bool includeInactive = true}) async {
    // Render cached RHUs immediately. A remote refresh updates the cache in
    // the background and triggers the provider through database changes.
    var list = await _db.getAllClinics();
    unawaited(_refreshRemoteClinics());

    // No invented clinics: a first run shows the RHUs once the server list
    // arrives. Records created under a clinic the server does not have can
    // never be uploaded.

    if (!includeInactive) {
      list = list.where((c) => c.isActive).toList();
    }

    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  Future<void> _refreshRemoteClinics() {
    return _remoteRefresh ??= _fetchRemoteClinics().whenComplete(() {
      _remoteRefresh = null;
    });
  }

  Future<void> _fetchRemoteClinics() async {
    try {
      final client = _supabase;
      if (client != null && client.auth.currentSession != null) {
        final query = client.from('clinics').select();
        final response = await query
            .order('name', ascending: true)
            .timeout(_remoteFetchTimeout);
        final remote = (response as List)
            .map((item) => Clinic.fromJson(Map<String, dynamic>.from(item)))
            .toList();

        if (remote.isNotEmpty) {
          await _db.setClinicsSeeded(true);
        }

        await reconcileWithRemote(remote);
      }
    } catch (e) {
      debugPrint('ClinicRepository: remote refresh failed: $e');
    }
  }

  /// Makes the server's clinics authoritative. A local clinic that duplicates
  /// a server clinic by name or code under a different ID was invented
  /// offline; it is replaced and its records move to the server ID. Skipping
  /// the server copy instead would strand those records, because uploads
  /// fail the clinic foreign key.
  Future<void> reconcileWithRemote(List<Clinic> remote) async {
    await _db.runBatch(() async {
      final remoteIds = {for (final clinic in remote) clinic.id};
      for (final clinic in remote) {
        final existing = await _db.getAllClinics();
        for (final local in existing) {
          if (local.id == clinic.id || remoteIds.contains(local.id)) continue;
          final sameName =
              local.name.toLowerCase() == clinic.name.toLowerCase();
          final sameCode =
              local.code.toLowerCase() == clinic.code.toLowerCase();
          if (sameName || sameCode) {
            await _db.replaceClinicId(local.id, clinic);
          }
        }
        await _db.insertClinic(clinic);
      }

      // Every record must belong to a facility the server knows. Clinics
      // invented on this device, and patients and staff without a real
      // facility (Super Admins excepted), are removed from this device. An
      // empty server list means the fetch was incomplete, not that every
      // facility is gone, so nothing is removed then.
      if (remoteIds.isEmpty) return;
      final orphanFiles = await _db.removeRecordsOutsideClinics(remoteIds);
      for (final path in orphanFiles) {
        try {
          await DocumentService.deleteDocument(path);
        } catch (_) {
          // A missing file is already the desired end state.
        }
      }
    });
  }

  Future<Clinic?> getClinicById(String id) async {
    try {
      final client = _supabase;
      if (client != null && client.auth.currentSession != null) {
        final response = await client
            .from('clinics')
            .select()
            .eq('id', id)
            .maybeSingle();
        if (response != null) {
          final clinic = Clinic.fromJson(Map<String, dynamic>.from(response));
          await _db.insertClinic(clinic);
          return clinic;
        }
      }
    } catch (e) {
      debugPrint('ClinicRepository: getClinicById remote error: $e');
    }

    return await _db.getClinicById(id);
  }

  Future<Clinic> createClinic({
    required String name,
    required String code,
    String? address,
    String? contactNumber,
    String? email,
    String status = 'active',
    String? actorUserId,
  }) async {
    final now = DateTime.now();
    final clinicId = _generateUuid();

    final clinic = Clinic(
      id: clinicId,
      name: name.trim(),
      code: code.trim().toUpperCase(),
      address: address?.trim(),
      contactNumber: contactNumber?.trim(),
      email: email?.trim().toLowerCase(),
      status: status,
      createdAt: now,
      updatedAt: now,
    );

    // Patients and staff reference clinics by foreign key on the server, so a
    // clinic that exists only on this device would block all their uploads.
    final client = _supabase;
    if (client == null || client.auth.currentSession == null) {
      throw StateError('Connect to the internet to register a new RHU.');
    }
    await client.from('clinics').insert(clinic.toJson());

    await _db.setClinicsSeeded(true);
    await _db.insertClinic(clinic);

    if (actorUserId != null) {
      await _auditService.logAction(
        userId: actorUserId,
        action: AuditAction.create,
        entityType: 'clinic',
        entityId: clinic.id,
        description: 'Created RHU: ${clinic.name} (${clinic.code})',
      );
    }

    return clinic;
  }

  Future<Clinic> updateClinic(Clinic clinic, {String? actorUserId}) async {
    final updated = clinic.copyWith(updatedAt: DateTime.now());

    try {
      final client = _supabase;
      if (client != null && client.auth.currentSession != null) {
        await client
            .from('clinics')
            .update(updated.toJson())
            .eq('id', updated.id);
      }
    } catch (e) {
      debugPrint('ClinicRepository: updateClinic remote update error: $e');
    }

    await _db.updateClinic(updated);

    if (actorUserId != null) {
      await _auditService.logAction(
        userId: actorUserId,
        action: AuditAction.update,
        entityType: 'clinic',
        entityId: updated.id,
        description: 'Updated RHU: ${updated.name} (${updated.code})',
      );
    }

    return updated;
  }

  Future<void> toggleClinicStatus(
    String id,
    bool active, {
    String? actorUserId,
  }) async {
    final existing = await getClinicById(id);
    if (existing == null) return;

    final updated = existing.copyWith(
      status: active ? 'active' : 'inactive',
      updatedAt: DateTime.now(),
    );

    await updateClinic(updated, actorUserId: actorUserId);
  }

  /// Moves an RHU to the Archive (it is also deactivated) or, with
  /// [archived] false, restores it as active. RHU changes go straight to the
  /// server with no retry queue, so this needs a connection.
  Future<void> setClinicArchived(
    String id, {
    required bool archived,
    String? actorUserId,
  }) async {
    final existing = await _db.getClinicById(id);
    if (existing == null) throw ArgumentError('RHU not found');
    final client = _supabase;
    if (client == null || client.auth.currentSession == null) {
      throw StateError('Connect to the internet to archive or restore an RHU.');
    }

    final now = DateTime.now();
    final updated = existing.copyWith(
      status: archived ? 'inactive' : 'active',
      archivedAt: archived ? now : null,
      clearArchivedAt: !archived,
      updatedAt: now,
    );
    await client.from('clinics').update(updated.toJson()).eq('id', id);
    await _db.updateClinic(updated);

    if (actorUserId != null) {
      await _auditService.logAction(
        userId: actorUserId,
        action: archived ? AuditAction.delete : AuditAction.restore,
        entityType: 'clinic',
        entityId: id,
        description: archived
            ? 'Archived RHU: ${existing.name} (${existing.code})'
            : 'Restored RHU from archive: ${existing.name} (${existing.code})',
      );
    }
  }

  Future<void> deleteClinic(String id, {String? actorUserId}) async {
    final existing = await getClinicById(id);

    final client = _supabase;
    if (client != null && client.auth.currentSession != null) {
      try {
        await client.from('clinics').delete().eq('id', id);
      } catch (e) {
        debugPrint(
          'ClinicRepository: remote clinic hard-delete restricted (archiving instead): $e',
        );
        try {
          await client
              .from('clinics')
              .update({
                'status': 'inactive',
                'updated_at': DateTime.now().toIso8601String(),
              })
              .eq('id', id);
        } catch (softErr) {
          debugPrint(
            'ClinicRepository: remote soft-deactivate notice: $softErr',
          );
        }
      }
    }

    // Always delete locally and unassign users in simple_database
    await _db.deleteClinic(id);

    if (actorUserId != null && existing != null) {
      await _auditService.logAction(
        userId: actorUserId,
        action: AuditAction.delete,
        entityType: 'clinic',
        entityId: id,
        description: 'Deleted RHU: ${existing.name} (${existing.code})',
      );
    }
  }
}
