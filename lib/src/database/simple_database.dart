import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../models/models.dart';
import 'storage/database_storage.dart';
import 'storage/store_cipher.dart';

class SimpleDatabase {
  static final SimpleDatabase _instance = SimpleDatabase._internal(
    createDatabaseStorage(),
  );
  factory SimpleDatabase() => _instance;
  SimpleDatabase._internal(this._storage);
  SimpleDatabase.withStorageForTesting(DatabaseStorage storage)
    : _storage = storage;

  final DatabaseStorage _storage;

  final Map<String, Patient> _patients = {};
  final Map<String, User> _users = {};
  final Map<String, Clinic> _clinics = {};
  final Map<String, MedicalDocument> _documents = {};
  final Map<String, AuditLog> _auditLogs = {};
  final Map<String, GeneratedReport> _generatedReports = {};
  final Map<String, IssuedCertificate> _certificates = {};
  final Map<String, String> _userPasswordHashes = {};
  final Map<String, DateTime> _syncDeletes = {};
  final Set<String> _purgedPatientIds = {};
  final Map<String, SystemNotification> _notifications = {};
  final Map<String, dynamic> _preferences = {};
  SystemSettings _systemSettings = const SystemSettings();
  String? _lastUserId;

  Future<void>? _loadFuture;
  bool _legacyRetiredClinicalDataPresent = false;
  final StreamController<int> _changes = StreamController<int>.broadcast();
  int _revision = 0;
  final StreamController<int> _settingsChanges =
      StreamController<int>.broadcast();
  int _settingsRevision = 0;

  /// Emits after a durable local write. UI providers use this to refresh every
  /// authorized view from the same local source of truth.
  Stream<int> get changes => _changes.stream;
  int get revision => _revision;

  Stream<int> get settingsChanges => _settingsChanges.stream;
  int get settingsRevision => _settingsRevision;

  void Function(int revision)? onRevisionChanged;

  void notifyChanges() {
    final next = ++_revision;
    _changes.add(next);
    onRevisionChanged?.call(next);
  }

  void notifySettingsChanges() {
    final next = ++_settingsRevision;
    _settingsChanges.add(next);
  }

  bool _matchesClinic(String? recordClinicId, String? filterClinicId) {
    if (filterClinicId == null || filterClinicId.isEmpty) return true;
    return recordClinicId == null || recordClinicId == filterClinicId;
  }

  Future<void> useStoreFileForTesting(dynamic file) async {
    _storage.setCustomStoreFile(file);
    _loadFuture = null;
    _patients.clear();
    _users.clear();
    _clinics.clear();
    _legacyRetiredClinicalDataPresent = false;
    _documents.clear();
    _auditLogs.clear();
    _generatedReports.clear();
    _certificates.clear();
    _userPasswordHashes.clear();
    _syncDeletes.clear();
    _purgedPatientIds.clear();
    _notifications.clear();
    _preferences.clear();
    _systemSettings = const SystemSettings();
    _lastUserId = null;
    await _ensureLoaded();
  }

  Future<void> _ensureLoaded() {
    // A failed load is retried on the next call: the OS key store can be
    // briefly unavailable at sign-in, and caching that failure left the
    // database unusable until the app restarted.
    return _loadFuture ??= _loadFromDisk().catchError((Object error) {
      _loadFuture = null;
      throw error;
    });
  }

  Future<void> _loadFromDisk() async {
    final raw = await _storage.readStore();
    if (raw == null || raw.trim().isEmpty) return;

    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final hasRetiredRecords = [
      'queue_items',
      'consultation',
      'consultations',
      'prescriptions',
      'lab_orders',
    ].any((key) => decoded[key] is List && (decoded[key] as List).isNotEmpty);
    final documents = decoded['documents'];
    final hasLegacyDocumentLinks =
        documents is List &&
        documents.any(
          (document) => document is Map && document['consultation_id'] != null,
        );
    _legacyRetiredClinicalDataPresent =
        hasRetiredRecords || hasLegacyDocumentLinks;
    _restoreMap(decoded['patients'], _patients, Patient.fromJson);
    _restoreMap(decoded['users'], _users, User.fromJson);
    _deduplicateUsers();
    _restoreMap(decoded['clinics'], _clinics, Clinic.fromJson);
    _restoreMap(decoded['documents'], _documents, MedicalDocument.fromJson);
    _restoreMap(decoded['audit_logs'], _auditLogs, AuditLog.fromJson);
    _restoreMap(
      decoded['generated_reports'],
      _generatedReports,
      GeneratedReport.fromJson,
    );
    _restoreMap(
      decoded['issued_certificates'],
      _certificates,
      IssuedCertificate.fromJson,
    );

    final hashes = decoded['user_password_hashes'];
    if (hashes is Map) {
      _userPasswordHashes
        ..clear()
        ..addAll(hashes.cast<String, String>());
    }

    final prefs = decoded['preferences'];
    if (prefs is Map) {
      _preferences
        ..clear()
        ..addAll(prefs.cast<String, dynamic>());
    }

    // last logged in user id (for PIN login fallback)
    final lastId = decoded['last_user_id'];
    if (lastId is String) {
      _lastUserId = lastId;
    }

    final settings = decoded['system_settings'];
    if (settings is Map<String, dynamic>) {
      _systemSettings = SystemSettings.fromJson(settings);
    }

    _restoreMap(
      decoded['notifications'],
      _notifications,
      SystemNotification.fromJson,
    );
    final purgedIds = decoded['purged_patient_ids'];
    if (purgedIds is List) {
      _purgedPatientIds
        ..clear()
        ..addAll(purgedIds.whereType<String>());
    }
    _restoreSyncDeletes(decoded['sync_deletes']);
  }

  void _restoreSyncDeletes(dynamic raw) {
    _syncDeletes.clear();
    if (raw is! List) return;
    for (final item in raw.whereType<Map>()) {
      final table = item['table'];
      final id = item['record_id'];
      final deletedAt = item['deleted_at'];
      if (table is String && id is String && deletedAt is String) {
        final parsed = DateTime.tryParse(deletedAt);
        if (parsed != null) {
          _syncDeletes['$table|$id'] = parsed;
        }
      }
    }
  }

  void _recordSyncDelete(String table, String id) {
    _syncDeletes['$table|$id'] = DateTime.now();
  }

  List<Map<String, String>> _syncDeleteJson() =>
      _syncDeletes.entries.map((entry) {
        final separator = entry.key.indexOf('|');
        return {
          'table': entry.key.substring(0, separator),
          'record_id': entry.key.substring(separator + 1),
          'deleted_at': entry.value.toIso8601String(),
        };
      }).toList();

  void _restoreMap<T>(
    dynamic raw,
    Map<String, T> target,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    if (raw is! List) return;
    target
      ..clear()
      ..addEntries(
        raw
            .whereType<Map>()
            .where(
              (item) =>
                  item['id'] is String && (item['id'] as String).isNotEmpty,
            )
            .map((item) {
              final entity = fromJson(item.cast<String, dynamic>());
              final id = item['id'] as String;
              return MapEntry(id, entity);
            }),
      );
  }

  void _deduplicateUsers() {
    final seenEmails = <String, User>{};
    final toRemove = <String>[];
    for (final user in _users.values) {
      final emailLower = user.email.toLowerCase();
      if (seenEmails.containsKey(emailLower)) {
        final existing = seenEmails[emailLower]!;
        final userDate =
            user.updatedAt ??
            user.createdAt ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final existingDate =
            existing.updatedAt ??
            existing.createdAt ??
            DateTime.fromMillisecondsSinceEpoch(0);
        if ((user.syncStatus == 0 && existing.syncStatus != 0) ||
            userDate.isAfter(existingDate)) {
          toRemove.add(existing.id);
          seenEmails[emailLower] = user;
        } else {
          toRemove.add(user.id);
        }
      } else {
        seenEmails[emailLower] = user;
      }
    }
    for (final id in toRemove) {
      _users.remove(id);
      _userPasswordHashes.remove(id);
    }
  }

  Map<String, dynamic> _serializeStore() {
    return {
      'version': 1,
      'patients': _patients.values.map((e) => e.toJson()).toList(),
      'users': _users.values.map((e) => e.toJson()).toList(),
      'clinics': _clinics.values.map((e) => e.toJson()).toList(),
      'documents': _documents.values.map((e) => e.toJson()).toList(),
      'audit_logs': _auditLogs.values.map((e) => e.toJson()).toList(),
      'generated_reports': _generatedReports.values
          .map((e) => e.toJson())
          .toList(),
      'issued_certificates': _certificates.values
          .map((e) => e.toJson())
          .toList(),
      'user_password_hashes': _userPasswordHashes,
      'preferences': _preferences,
      'last_user_id': _lastUserId,
      'system_settings': _systemSettings.toJson(),
      'notifications': _notifications.values.map((e) => e.toJson()).toList(),
      'purged_patient_ids': _purgedPatientIds.toList(),
      'sync_deletes': _syncDeleteJson(),
    };
  }

  Future<void>? _activeSave;
  bool _hasPendingSave = false;
  int _batchDepth = 0;
  bool _batchDirty = false;

  /// Runs [action] with a single disk write and change notification at the
  /// end. Every write otherwise re-serializes the whole store and refreshes
  /// every watching provider, which makes per-row sync pulls quadratic.
  Future<T> runBatch<T>(Future<T> Function() action) async {
    await _ensureLoaded();
    _batchDepth++;
    try {
      return await action();
    } finally {
      _batchDepth--;
      if (_batchDepth == 0 && _batchDirty) {
        _batchDirty = false;
        await _saveToDisk();
      }
    }
  }

  Future<void> _saveToDisk() async {
    await _ensureLoaded();
    if (_batchDepth > 0) {
      _batchDirty = true;
      return;
    }
    if (_activeSave != null) {
      _hasPendingSave = true;
      await _activeSave;
      return;
    }

    final completer = Completer<void>();
    _activeSave = completer.future;
    unawaited(
      completer.future.then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {},
      ),
    );

    try {
      do {
        _hasPendingSave = false;
        final data = _serializeStore();
        await _storage.writeStore(jsonEncode(data));
        notifyChanges();
      } while (_hasPendingSave);
      completer.complete();
    } catch (e, st) {
      completer.completeError(e, st);
      rethrow;
    } finally {
      _activeSave = null;
    }
  }

  Future<String> createBackup({String? passphrase}) async {
    await _ensureLoaded();
    _preferences['last_backup_at'] = DateTime.now().toIso8601String();
    final data = _serializeStore();
    final result = await _storage.createBackup(
      jsonEncode(data),
      passphrase: passphrase,
    );
    notifyChanges();
    return result;
  }

  Future<DateTime?> getLastBackupAt() async {
    await _ensureLoaded();
    final raw = _preferences['last_backup_at'];
    if (raw is String && raw.isNotEmpty) {
      return DateTime.tryParse(raw);
    }
    return null;
  }

  Future<void> importSeedSnapshot(Map<String, dynamic> decoded) async {
    await _ensureLoaded();
    if (decoded['patients'] is! List || decoded['users'] is! List) {
      throw ArgumentError('Invalid MedSentry seed snapshot');
    }

    _patients.clear();
    _users.clear();
    _clinics.clear();
    _documents.clear();
    _auditLogs.clear();
    _generatedReports.clear();
    _certificates.clear();
    _userPasswordHashes.clear();
    _syncDeletes.clear();
    _notifications.clear();
    _preferences.clear();

    _restoreMap(decoded['patients'], _patients, Patient.fromJson);
    _restoreMap(decoded['users'], _users, User.fromJson);
    _restoreMap(decoded['clinics'], _clinics, Clinic.fromJson);
    _restoreMap(decoded['documents'], _documents, MedicalDocument.fromJson);
    _restoreMap(decoded['audit_logs'], _auditLogs, AuditLog.fromJson);
    _restoreMap(
      decoded['generated_reports'],
      _generatedReports,
      GeneratedReport.fromJson,
    );
    _restoreMap(
      decoded['issued_certificates'],
      _certificates,
      IssuedCertificate.fromJson,
    );

    final hashes = decoded['user_password_hashes'];
    if (hashes is Map) {
      _userPasswordHashes.addAll(hashes.cast<String, String>());
    }

    final prefs = decoded['preferences'];
    if (prefs is Map) {
      _preferences.addAll(prefs.cast<String, dynamic>());
    }

    final lastId = decoded['last_user_id'];
    if (lastId is String) {
      _lastUserId = lastId;
    }

    final settings = decoded['system_settings'];
    if (settings is Map<String, dynamic>) {
      final parsed = SystemSettings.fromJson(settings);
      _systemSettings =
          _systemSettings.logoDataUri.isNotEmpty && parsed.logoDataUri.isEmpty
          ? parsed.copyWith(logoDataUri: _systemSettings.logoDataUri)
          : parsed;
    } else if (settings is SystemSettings) {
      _systemSettings =
          _systemSettings.logoDataUri.isNotEmpty && settings.logoDataUri.isEmpty
          ? settings.copyWith(logoDataUri: _systemSettings.logoDataUri)
          : settings;
    } else if (_systemSettings.logoDataUri.isEmpty) {
      _systemSettings = const SystemSettings();
    }

    _restoreMap(
      decoded['notifications'],
      _notifications,
      SystemNotification.fromJson,
    );
    _restoreSyncDeletes(decoded['sync_deletes']);

    await _saveToDisk();
  }

  /// Whether [bytes] is a passphrase-protected backup.
  static bool isEncryptedBackup(List<int> bytes) =>
      BackupCipher.isEncrypted(bytes);

  Future<void> restoreFromBackup(
    dynamic backupFile, {
    String? passphrase,
  }) async {
    await _ensureLoaded();
    final String raw;
    if (backupFile is String) {
      raw = backupFile;
    } else if (backupFile is Uint8List && BackupCipher.isEncrypted(backupFile)) {
      if (passphrase == null) {
        throw ArgumentError('This backup is protected by a passphrase');
      }
      raw = BackupCipher.open(backupFile, passphrase);
    } else if (backupFile is Uint8List) {
      raw = utf8.decode(backupFile);
    } else {
      raw = await (backupFile as dynamic).readAsString();
    }
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic> ||
        decoded['patients'] is! List ||
        decoded['users'] is! List) {
      throw ArgumentError('Invalid MedSentry backup file');
    }

    await _storage.writeStore(raw);

    _loadFuture = null;
    _patients.clear();
    _users.clear();
    _clinics.clear();
    _legacyRetiredClinicalDataPresent = false;
    _documents.clear();
    _auditLogs.clear();
    _generatedReports.clear();
    _certificates.clear();
    _userPasswordHashes.clear();
    _syncDeletes.clear();
    _purgedPatientIds.clear();
    _notifications.clear();
    _preferences.clear();
    _systemSettings = const SystemSettings();
    await _ensureLoaded();
    notifyChanges();
    notifySettingsChanges();
  }

  Future<bool> getRememberMe() async {
    await _ensureLoaded();
    return _preferences['remember_me'] as bool? ?? true;
  }

  Future<void> setRememberMe(bool value) async {
    await _ensureLoaded();
    if (_preferences['remember_me'] == value) return;
    _preferences['remember_me'] = value;
    await _saveToDisk();
  }

  Future<String?> getRememberedEmail() async {
    await _ensureLoaded();
    final raw = _preferences['remembered_email'];
    return raw is String && raw.isNotEmpty ? raw : null;
  }

  Future<void> setRememberedEmail(String? email) async {
    await _ensureLoaded();
    if (email == null || email.trim().isEmpty) {
      if (_preferences.remove('remembered_email') != null) {
        await _saveToDisk();
      }
      return;
    }
    final normalized = email.trim();
    if (_preferences['remembered_email'] == normalized) return;
    _preferences['remembered_email'] = normalized;
    await _saveToDisk();
  }

  Future<String?> getAcceptedTermsVersion(String userId) async {
    await _ensureLoaded();
    final version = _preferences['terms_acceptance:$userId'];
    return version is String && version.isNotEmpty ? version : null;
  }

  Future<void> setAcceptedTermsVersion(String userId, String version) async {
    await _ensureLoaded();
    final normalizedUserId = userId.trim();
    final normalizedVersion = version.trim();
    if (normalizedUserId.isEmpty || normalizedVersion.isEmpty) {
      throw ArgumentError('User ID and terms version are required.');
    }

    final key = 'terms_acceptance:$normalizedUserId';
    if (_preferences[key] == normalizedVersion) return;
    final hadPreviousVersion = _preferences.containsKey(key);
    final previousVersion = _preferences[key];
    _preferences[key] = normalizedVersion;
    try {
      await _saveToDisk();
    } catch (_) {
      if (hadPreviousVersion) {
        _preferences[key] = previousVersion;
      } else {
        _preferences.remove(key);
      }
      rethrow;
    }
  }

  /// The super admin's logo, fetched before sign-in so devices that have never
  /// synced settings still show it. Kept across sign-out, like the settings.
  Future<String> getPublicLogoDataUri() async {
    await _ensureLoaded();
    final raw = _preferences['public_logo_data_uri'];
    return raw is String ? raw : '';
  }

  Future<void> setPublicLogoDataUri(String dataUri) async {
    await _ensureLoaded();
    if ((_preferences['public_logo_data_uri'] ?? '') == dataUri) return;
    if (dataUri.isEmpty) {
      _preferences.remove('public_logo_data_uri');
    } else {
      _preferences['public_logo_data_uri'] = dataUri;
    }
    await _saveToDisk();
    notifySettingsChanges();
  }

  Future<DateTime?> getOtpVerifiedAt() async {
    await _ensureLoaded();
    final raw = _preferences['otp_verified_at'];
    return raw is String ? DateTime.tryParse(raw) : null;
  }

  Future<void> setOtpVerifiedAt(DateTime? value) async {
    await _ensureLoaded();
    if (value == null) {
      if (_preferences.remove('otp_verified_at') != null) {
        await _saveToDisk();
      }
      return;
    }
    _preferences['otp_verified_at'] = value.toIso8601String();
    await _saveToDisk();
  }

  /// Failed PIN unlock attempts for [userId]. Kept on disk so closing or
  /// reloading the app does not reset the lockout.
  Future<({int recent, int total, DateTime? lockedUntil})> getPinGuard(
    String userId,
  ) async {
    await _ensureLoaded();
    final raw = _preferences['pin_guard:$userId'];
    if (raw is! Map) return (recent: 0, total: 0, lockedUntil: null);
    final until = raw['locked_until'];
    return (
      recent: (raw['recent'] as num?)?.toInt() ?? 0,
      total: (raw['total'] as num?)?.toInt() ?? 0,
      lockedUntil: until is String ? DateTime.tryParse(until) : null,
    );
  }

  Future<void> setPinGuard(
    String userId, {
    required int recent,
    required int total,
    DateTime? lockedUntil,
  }) async {
    await _ensureLoaded();
    if (recent == 0 && total == 0 && lockedUntil == null) {
      if (_preferences.remove('pin_guard:$userId') == null) return;
    } else {
      _preferences['pin_guard:$userId'] = {
        'recent': recent,
        'total': total,
        'locked_until': lockedUntil?.toIso8601String(),
      };
    }
    await _saveToDisk();
  }

  /// High-water marks for incremental pulls, keyed by table and account.
  Future<DateTime?> getSyncCursor(String key) async {
    await _ensureLoaded();
    final raw = _preferences['sync_cursor:$key'];
    return raw is String ? DateTime.tryParse(raw) : null;
  }

  Future<void> setSyncCursor(String key, DateTime value) async {
    await _ensureLoaded();
    final encoded = value.toUtc().toIso8601String();
    if (_preferences['sync_cursor:$key'] == encoded) return;
    _preferences['sync_cursor:$key'] = encoded;
    await _saveToDisk();
  }

  Future<bool> isClinicsSeeded() async {
    await _ensureLoaded();
    return _preferences['clinics_seeded'] as bool? ?? false;
  }

  Future<void> setClinicsSeeded(bool value) async {
    await _ensureLoaded();
    if (_preferences['clinics_seeded'] == value) return;
    _preferences['clinics_seeded'] = value;
    await _saveToDisk();
  }

  // Persist the last logged in user id (used for PIN quick-login fallback)
  Future<void> setLastUserId(String? id) async {
    await _ensureLoaded();
    _lastUserId = id;
    await _saveToDisk();
  }

  Future<String?> getLastUserId() async {
    await _ensureLoaded();
    return _lastUserId;
  }

  Future<bool> isSessionLocked() async {
    await _ensureLoaded();
    return _preferences['session_locked'] as bool? ?? false;
  }

  Future<void> setSessionLocked(bool value) async {
    await _ensureLoaded();
    if (_preferences['session_locked'] == value) return;
    _preferences['session_locked'] = value;
    await _saveToDisk();
  }

  Future<void> insertPatient(Patient patient) async {
    await _ensureLoaded();
    _purgedPatientIds.remove(patient.id);
    _patients[patient.id] = patient;
    await _saveToDisk();
  }

  Future<Patient?> getPatientById(String id) async {
    await _ensureLoaded();
    return _patients[id];
  }

  Future<List<Patient>> getAllPatients({
    bool includeArchived = false,
    String? clinicId,
  }) async {
    await _ensureLoaded();
    return _patients.values
        .where(
          (p) =>
              (includeArchived || !p.isArchived) &&
              _matchesClinic(p.clinicId, clinicId),
        )
        .toList();
  }

  Future<List<Patient>> getPatientsPaginated(
    int limit,
    int offset, {
    String? clinicId,
  }) async {
    await _ensureLoaded();
    final allPatients = _patients.values
        .where((p) => !p.isArchived && _matchesClinic(p.clinicId, clinicId))
        .toList();
    allPatients.sort((a, b) {
      final bDate = b.updatedAt ?? b.createdAt;
      final aDate = a.updatedAt ?? a.createdAt;
      if (bDate == null && aDate == null) return 0;
      if (bDate == null) return -1;
      if (aDate == null) return 1;
      return bDate.compareTo(aDate);
    });

    final start = offset;
    final end = (offset + limit).clamp(0, allPatients.length);
    if (start >= allPatients.length) return [];
    return allPatients.sublist(start, end);
  }

  Future<void> updatePatient(Patient patient) async {
    await _ensureLoaded();
    if (_purgedPatientIds.contains(patient.id)) return;
    _patients[patient.id] = patient;
    await _saveToDisk();
  }

  Future<void> deletePatient(String id) async {
    await _ensureLoaded();
    _purgedPatientIds.add(id);
    if (_patients.containsKey(id)) _recordSyncDelete('patients', id);
    _patients.remove(id);
    final linkedDocIds = _documents.values
        .where((d) => d.patientId == id)
        .map((d) => d.id)
        .toList();
    for (final docId in linkedDocIds) {
      _documents.remove(docId);
      _recordSyncDelete('documents', docId);
    }
    await _saveToDisk();
  }

  Future<bool> isPatientPurged(String id) async {
    await _ensureLoaded();
    return _purgedPatientIds.contains(id);
  }

  Future<int> getPatientCount({
    bool includeArchived = false,
    String? clinicId,
  }) async {
    await _ensureLoaded();
    return _patients.values
        .where(
          (p) =>
              (includeArchived || !p.isArchived) &&
              _matchesClinic(p.clinicId, clinicId),
        )
        .length;
  }

  Future<List<Patient>> searchPatients(String query, {String? clinicId}) async {
    await _ensureLoaded();
    final lowerQuery = query.trim().toLowerCase();
    if (lowerQuery.isEmpty) return getAllPatients(clinicId: clinicId);
    final normalizedQuery = lowerQuery.replaceAll(RegExp(r'[^a-z0-9]'), '');

    bool containsSearchTerm(String? value) {
      if (value == null || value.isEmpty) return false;
      final lowerValue = value.toLowerCase();
      return lowerValue.contains(lowerQuery) ||
          (normalizedQuery.isNotEmpty &&
              lowerValue
                  .replaceAll(RegExp(r'[^a-z0-9]'), '')
                  .contains(normalizedQuery));
    }

    return _patients.values.where((p) {
      if (p.isArchived) return false;
      if (!_matchesClinic(p.clinicId, clinicId)) return false;
      return containsSearchTerm(p.fullName) ||
          containsSearchTerm(p.id) ||
          containsSearchTerm(p.localLguIdNumber) ||
          containsSearchTerm(p.contactNumber) ||
          containsSearchTerm(p.philHealthNumber);
    }).toList();
  }

  Future<List<Patient>> getPatientsByBarangay(
    String barangay, {
    String? clinicId,
  }) async {
    await _ensureLoaded();
    return _patients.values
        .where(
          (p) =>
              !p.isArchived &&
              _matchesClinic(p.clinicId, clinicId) &&
              p.barangay?.toLowerCase() == barangay.toLowerCase(),
        )
        .toList();
  }

  Future<List<Patient>> getRecentPatients(int limit, {String? clinicId}) async {
    await _ensureLoaded();
    final allPatients = _patients.values
        .where((p) => !p.isArchived && _matchesClinic(p.clinicId, clinicId))
        .toList();
    allPatients.sort((a, b) {
      if (b.createdAt == null && a.createdAt == null) return 0;
      if (b.createdAt == null) return -1;
      if (a.createdAt == null) return 1;
      return b.createdAt!.compareTo(a.createdAt!);
    });
    return allPatients.take(limit).toList();
  }

  Future<void> insertUser(User user, {String? passwordHash}) async {
    await _ensureLoaded();
    final duplicates = _users.values
        .where(
          (u) =>
              u.email.toLowerCase() == user.email.toLowerCase() &&
              u.id != user.id,
        )
        .toList();
    for (final old in duplicates) {
      _users.remove(old.id);
      final oldHash = _userPasswordHashes.remove(old.id);
      if (passwordHash == null && oldHash != null) {
        passwordHash = oldHash;
      }
    }
    _users[user.id] = user;
    if (passwordHash != null) {
      _userPasswordHashes[user.id] = passwordHash;
    }
    await _saveToDisk();
  }

  Future<User?> getUserById(String id) async {
    await _ensureLoaded();
    return _users[id];
  }

  Future<User?> getUserByEmail(String email) async {
    await _ensureLoaded();
    try {
      return _users.values.firstWhere(
        (u) => u.email.toLowerCase() == email.toLowerCase(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<List<User>> getAllUsers() async {
    await _ensureLoaded();
    _deduplicateUsers();
    return _users.values.toList();
  }

  Future<void> insertClinic(Clinic clinic) async {
    await _ensureLoaded();
    final existing = _clinics[clinic.id];
    if (existing != null && _sameClinic(existing, clinic)) return;
    _clinics[clinic.id] = clinic;
    await _saveToDisk();
  }

  Future<Clinic?> getClinicById(String id) async {
    await _ensureLoaded();
    return _clinics[id];
  }

  Future<List<Clinic>> getAllClinics() async {
    await _ensureLoaded();
    return _clinics.values.toList();
  }

  Future<void> updateClinic(Clinic clinic) => insertClinic(clinic);

  Future<void> deleteClinic(String id) async {
    await _ensureLoaded();
    var usersChanged = false;
    for (final entry in _users.entries) {
      if (entry.value.clinicId == id) {
        _users[entry.key] = entry.value.copyWith(clearClinicId: true);
        usersChanged = true;
      }
    }
    final clinicRemoved = _clinics.remove(id) != null;
    if (clinicRemoved) {
      _recordSyncDelete('clinics', id);
    }
    if (clinicRemoved || usersChanged) {
      await _saveToDisk();
    }
  }

  /// Replaces a locally invented clinic with its server counterpart and moves
  /// every record that referenced it. Unsynced records keep their pending
  /// state so they upload under the real clinic.
  Future<void> replaceClinicId(String oldId, Clinic replacement) async {
    await _ensureLoaded();
    if (oldId == replacement.id) return;
    final newId = replacement.id;
    _clinics.remove(oldId);
    _clinics[newId] = replacement;
    _syncDeletes.remove('clinics|$oldId');
    for (final entry in _patients.entries.toList()) {
      if (entry.value.clinicId == oldId) {
        _patients[entry.key] = entry.value.copyWith(
          clinicId: newId,
          syncStatus: entry.value.syncStatus == 0 ? 2 : entry.value.syncStatus,
        );
      }
    }
    for (final entry in _documents.entries.toList()) {
      if (entry.value.clinicId == oldId) {
        _documents[entry.key] = entry.value.copyWith(
          clinicId: newId,
          syncStatus: entry.value.syncStatus == 0 ? 2 : entry.value.syncStatus,
        );
      }
    }
    for (final entry in _users.entries.toList()) {
      if (entry.value.clinicId == oldId) {
        _users[entry.key] = entry.value.copyWith(clinicId: newId);
      }
    }
    for (final entry in _auditLogs.entries.toList()) {
      if (entry.value.clinicId == oldId) {
        _auditLogs[entry.key] = entry.value.copyWith(clinicId: newId);
      }
    }
    for (final entry in _generatedReports.entries.toList()) {
      if (entry.value.clinicId == oldId) {
        _generatedReports[entry.key] = entry.value.copyWith(clinicId: newId);
      }
    }
    for (final entry in _certificates.entries.toList()) {
      if (entry.value.clinicId == oldId) {
        _certificates[entry.key] = entry.value.copyWith(clinicId: newId);
      }
    }
    await _saveToDisk();
  }

  /// After a complete download of [table] ('patients' or 'documents'),
  /// removes this device's synced copies that the server no longer shows this
  /// account, for example a patient transferred to another RHU. Records with
  /// unsynced changes are kept, and nothing is marked as deleted, so the
  /// record returns if it becomes visible again (transferred back). Returns
  /// the local document file paths the caller must delete.
  Future<List<String>> dropSyncedRecordsMissingFrom(
    String table,
    Set<String> serverIds,
  ) async {
    await _ensureLoaded();
    final paths = <String>[];
    void dropDocument(MedicalDocument document) {
      _documents.remove(document.id);
      if (document.filePath.trim().isNotEmpty) paths.add(document.filePath);
    }

    var changed = false;
    if (table == 'patients') {
      final gone = [
        for (final patient in _patients.values)
          if ((patient.syncStatus ?? 0) == 0 && !serverIds.contains(patient.id))
            patient.id,
      ];
      for (final id in gone) {
        _patients.remove(id);
        for (final document
            in _documents.values.where((d) => d.patientId == id).toList()) {
          dropDocument(document);
        }
        changed = true;
      }
    } else if (table == 'documents') {
      for (final document in _documents.values.toList()) {
        final wasUploaded = document.storagePath?.isNotEmpty == true;
        if ((document.syncStatus ?? 0) == 0 &&
            wasUploaded &&
            !serverIds.contains(document.id)) {
          dropDocument(document);
          changed = true;
        }
      }
    } else {
      throw ArgumentError.value(table, 'table', 'Unsupported table');
    }
    if (changed) await _saveToDisk();
    return paths;
  }

  /// Removes this device's clinics, patients and accounts that do not belong
  /// to one of [clinicIds] (the facilities the server lists), keeping Super
  /// Admin accounts, which have no facility by design. Nothing is queued for
  /// deletion on the server: these records either never existed there or
  /// belong to facilities this account cannot see. Returns the local
  /// document file paths the caller must delete.
  Future<List<String>> removeRecordsOutsideClinics(
    Set<String> clinicIds,
  ) async {
    await _ensureLoaded();
    bool outside(String? clinicId) =>
        clinicId == null || !clinicIds.contains(clinicId);

    final removedPatients = <String>{
      for (final patient in _patients.values)
        if (outside(patient.clinicId)) patient.id,
    };
    final documentPaths = <String>[];
    for (final document in _documents.values.toList()) {
      if (removedPatients.contains(document.patientId) ||
          outside(document.clinicId)) {
        _documents.remove(document.id);
        _syncDeletes.remove('documents|${document.id}');
        if (document.filePath.trim().isNotEmpty) {
          documentPaths.add(document.filePath);
        }
      }
    }
    for (final id in removedPatients) {
      _patients.remove(id);
      _syncDeletes.remove('patients|$id');
    }

    final removedUsers = [
      for (final user in _users.values)
        if (user.role != UserRole.superAdmin && outside(user.clinicId)) user.id,
    ];
    for (final id in removedUsers) {
      _users.remove(id);
      _userPasswordHashes.remove(id);
    }

    final removedClinics = [
      for (final id in _clinics.keys)
        if (!clinicIds.contains(id)) id,
    ];
    for (final id in removedClinics) {
      _clinics.remove(id);
      _syncDeletes.remove('clinics|$id');
    }

    if (removedPatients.isNotEmpty ||
        removedUsers.isNotEmpty ||
        removedClinics.isNotEmpty ||
        documentPaths.isNotEmpty) {
      await _saveToDisk();
    }
    return documentPaths;
  }

  bool _sameClinic(Clinic left, Clinic right) =>
      jsonEncode(left.toJson()) == jsonEncode(right.toJson());

  Future<void> updateUser(
    User user, {
    String? newPasswordHash,
    Object? newPinHash = _absent,
  }) async {
    await _ensureLoaded();
    final duplicates = _users.values
        .where(
          (u) =>
              u.email.toLowerCase() == user.email.toLowerCase() &&
              u.id != user.id,
        )
        .toList();
    for (final old in duplicates) {
      _users.remove(old.id);
      final oldHash = _userPasswordHashes.remove(old.id);
      if (newPasswordHash == null && oldHash != null) {
        newPasswordHash = oldHash;
      }
    }
    var updated = user;
    if (newPasswordHash != null) {
      _userPasswordHashes[user.id] = newPasswordHash;
    }
    if (!identical(newPinHash, _absent)) {
      updated = updated.copyWith(pinHash: newPinHash as String?);
    }
    _users[user.id] = updated;
    await _saveToDisk();
  }

  Future<void> deactivateUser(String id) async {
    await _ensureLoaded();
    final user = _users[id];
    if (user != null) {
      _users[id] = user.copyWith(
        isActive: false,
        updatedAt: DateTime.now(),
        syncStatus: user.syncStatus == 0 ? 2 : user.syncStatus,
      );
      await _saveToDisk();
    }
  }

  Future<void> deleteUser(String id) async {
    await _ensureLoaded();
    final userRemoved = _users.remove(id) != null;
    final passwordRemoved = _userPasswordHashes.remove(id) != null;
    if (_lastUserId == id) {
      _lastUserId = null;
    }
    if (userRemoved || passwordRemoved) {
      await _saveToDisk();
    }
  }

  Future<String?> getUserPasswordHash(String userId) async {
    await _ensureLoaded();
    return _userPasswordHashes[userId];
  }

  Future<void> clearUserPasswordHash(String userId) async {
    await _ensureLoaded();
    if (_userPasswordHashes.remove(userId) != null) {
      await _saveToDisk();
    }
  }

  Future<void> updateUserLastLogin(String userId) async {
    await _ensureLoaded();
    final user = _users[userId];
    if (user != null) {
      _users[userId] = user.copyWith(lastLoginAt: DateTime.now());
      await _saveToDisk();
    }
  }

  Future<void> updateUserPassword(String userId, String newPasswordHash) async {
    await _ensureLoaded();
    _userPasswordHashes[userId] = newPasswordHash;
    await _saveToDisk();
  }

  Future<void> updateUserPin(
    String userId,
    String? pinHash,
    bool enabled,
  ) async {
    await _ensureLoaded();
    final user = _users[userId];
    if (user != null) {
      _users[userId] = user.copyWith(pinHash: pinHash, pinEnabled: enabled);
      await _saveToDisk();
    }
  }

  Future<void> purgeRetiredClinicalData() async {
    await _ensureLoaded();
    var changed = _legacyRetiredClinicalDataPresent;
    _legacyRetiredClinicalDataPresent = false;

    for (final retiredTable in [
      'queue_items',
      'consultation',
      'consultations',
      'prescriptions',
      'lab_orders',
    ]) {
      if (_syncDeletes.keys.any((key) => key.startsWith('$retiredTable|'))) {
        _syncDeletes.removeWhere((key, _) => key.startsWith('$retiredTable|'));
        changed = true;
      }
    }
    for (final entry in _auditLogs.entries.toList()) {
      if (const {
        'queue_items',
        'consultation',
        'consultations',
        'prescriptions',
        'lab_orders',
      }.contains(entry.value.entityType)) {
        _auditLogs.remove(entry.key);
        changed = true;
      }
    }
    for (final notification
        in _notifications.values
            .where((item) => item.type == NotificationType.queueAlert)
            .toList()) {
      _notifications.remove(notification.id);
      changed = true;
    }

    if (changed) await _saveToDisk();
  }

  Future<void> insertDocument(MedicalDocument document) async {
    await _ensureLoaded();
    _documents[document.id] = document;
    await _saveToDisk();
  }

  Future<MedicalDocument?> getDocumentById(String id) async {
    await _ensureLoaded();
    return _documents[id];
  }

  Future<List<MedicalDocument>> getDocuments({String? clinicId}) async {
    await _ensureLoaded();
    return _documents.values
        .where((d) => _matchesClinic(d.clinicId, clinicId))
        .toList();
  }

  Future<List<MedicalDocument>> getDocumentsForPatient(String patientId) async {
    await _ensureLoaded();
    return _documents.values.where((d) => d.patientId == patientId).toList();
  }

  Future<void> updateDocument(MedicalDocument document) async {
    await _ensureLoaded();
    _documents[document.id] = document;
    await _saveToDisk();
  }

  Future<void> deleteDocument(String id) async {
    await _ensureLoaded();
    if (_documents.containsKey(id)) _recordSyncDelete('documents', id);
    _documents.remove(id);
    await _saveToDisk();
  }

  Future<List<IssuedCertificate>> getIssuedCertificates({
    String? clinicId,
  }) async {
    await _ensureLoaded();
    final certs =
        _certificates.values
            .where((c) => _matchesClinic(c.clinicId, clinicId))
            .toList()
          ..sort((a, b) => b.issuedAt.compareTo(a.issuedAt));
    return certs;
  }

  Future<void> insertIssuedCertificate(IssuedCertificate certificate) async {
    await _ensureLoaded();
    _certificates[certificate.id] = certificate;
    await _saveToDisk();
  }

  Future<void> deleteIssuedCertificate(String id) async {
    await _ensureLoaded();
    if (_certificates.remove(id) != null) {
      await _saveToDisk();
    }
  }

  Future<List<GeneratedReport>> getGeneratedReports({String? clinicId}) async {
    await _ensureLoaded();
    final reports =
        _generatedReports.values
            .where((r) => _matchesClinic(r.clinicId, clinicId))
            .toList()
          ..sort((a, b) => b.generatedAt.compareTo(a.generatedAt));
    return reports;
  }

  Future<void> insertGeneratedReport(GeneratedReport report) async {
    await _ensureLoaded();
    _generatedReports[report.id] = report;
    await _saveToDisk();
  }

  Future<void> deleteGeneratedReport(String id) async {
    await _ensureLoaded();
    if (_generatedReports.containsKey(id)) {
      _recordSyncDelete('generated_reports', id);
    }
    _generatedReports.remove(id);
    await _saveToDisk();
  }

  Future<void> insertAuditLog(AuditLog log) async {
    await _ensureLoaded();
    _auditLogs[log.id] = log;
    await _saveToDisk();
  }

  Future<List<AuditLog>> getRecentAuditLogs(
    int limit, {
    String? clinicId,
  }) async {
    await _ensureLoaded();
    final allLogs = _auditLogs.values
        .where((l) => _matchesClinic(l.clinicId, clinicId))
        .toList();
    allLogs.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return allLogs.take(limit).toList();
  }

  Future<List<AuditLog>> getAuditLogsForPatient(String patientId) async {
    await _ensureLoaded();
    return _auditLogs.values.where((l) => l.patientId == patientId).toList();
  }

  /// Removes this device's copies of audit entries older than
  /// [retentionDays]. Only entries already stored in the cloud are removed,
  /// so the full history stays on the server. Returns how many were removed.
  Future<int> pruneSyncedAuditLogs(int retentionDays, {DateTime? now}) async {
    await _ensureLoaded();
    if (retentionDays <= 0) return 0;
    final cutoff = (now ?? DateTime.now()).subtract(
      Duration(days: retentionDays),
    );
    final before = _auditLogs.length;
    _auditLogs.removeWhere(
      (_, log) => log.isSynced && log.timestamp.isBefore(cutoff),
    );
    final removed = before - _auditLogs.length;
    if (removed > 0) await _saveToDisk();
    return removed;
  }

  Future<List<AuditLog>> getUnsyncedAuditLogs() async {
    await _ensureLoaded();
    return _auditLogs.values.where((l) => !l.isSynced).toList();
  }

  Future<void> markAuditLogAsSynced(String logId) async {
    await _ensureLoaded();
    final log = _auditLogs[logId];
    if (log != null) {
      _auditLogs[logId] = log.copyWith(
        isSynced: true,
        syncedAt: DateTime.now(),
        syncStatus: 0,
      );
      await _saveToDisk();
    }
  }

  Future<void> clearAll() async {
    await _ensureLoaded();
    _patients.clear();
    _users.clear();
    _clinics.clear();
    _documents.clear();
    _auditLogs.clear();
    _generatedReports.clear();
    _certificates.clear();
    _userPasswordHashes.clear();
    _syncDeletes.clear();
    _notifications.clear();
    _preferences.clear();
    _systemSettings = const SystemSettings();
    _lastUserId = null;
    await _saveToDisk();
  }

  /// Removes patient, document, account and audit records from this device,
  /// keeping clinic branding and device preferences. Returns the local
  /// document file paths so the caller can delete the files. Callers must
  /// first confirm nothing is waiting to sync.
  Future<List<String>> clearSignedInData() async {
    await _ensureLoaded();
    final documentPaths = [
      for (final document in _documents.values)
        if (document.filePath.trim().isNotEmpty) document.filePath,
    ];
    _patients.clear();
    _documents.clear();
    _users.clear();
    _userPasswordHashes.clear();
    _auditLogs.clear();
    _generatedReports.clear();
    _certificates.clear();
    _notifications.clear();
    _syncDeletes.clear();
    _purgedPatientIds.clear();
    _lastUserId = null;
    // Incremental pulls must start over, or the next account would skip
    // every audit entry and deletion recorded before these cursors.
    _preferences.removeWhere((key, _) => key.startsWith('sync_cursor:'));
    await _saveToDisk();
    return documentPaths;
  }

  Future<int> getTodayPatientCount({String? clinicId}) async {
    await _ensureLoaded();
    final now = DateTime.now();
    return _patients.values.where((p) {
      if (!_matchesClinic(p.clinicId, clinicId)) return false;
      final createdAt = p.createdAt;
      if (createdAt == null) return false;
      return createdAt.year == now.year &&
          createdAt.month == now.month &&
          createdAt.day == now.day;
    }).length;
  }

  Future<int> getDocumentCount({String? clinicId}) async {
    await _ensureLoaded();
    return _documents.values
        .where((d) => _matchesClinic(d.clinicId, clinicId))
        .length;
  }

  Future<int> getTodayDocumentCount({String? clinicId}) async {
    await _ensureLoaded();
    final now = DateTime.now();
    return _documents.values.where((d) {
      if (!_matchesClinic(d.clinicId, clinicId)) return false;
      final createdAt = d.createdAt;
      if (createdAt == null) return false;
      return createdAt.year == now.year &&
          createdAt.month == now.month &&
          createdAt.day == now.day;
    }).length;
  }

  Future<List<Patient>> getArchivedPatients({String? clinicId}) async {
    await _ensureLoaded();
    return _patients.values
        .where((p) => p.isArchived && _matchesClinic(p.clinicId, clinicId))
        .toList();
  }

  Future<void> archivePatient(String id) async {
    await _ensureLoaded();
    final patient = _patients[id];
    if (patient != null) {
      _patients[id] = patient.copyWith(
        isArchived: true,
        archivedAt: DateTime.now(),
        updatedAt: DateTime.now(),
        syncStatus: patient.syncStatus == 0 ? 2 : patient.syncStatus,
      );
      await _saveToDisk();
    }
  }

  Future<void> restoreArchivedPatient(String id) async {
    await _ensureLoaded();
    final patient = _patients[id];
    if (patient != null) {
      _patients[id] = patient.copyWith(
        isArchived: false,
        archivedAt: null,
        updatedAt: DateTime.now(),
        syncStatus: patient.syncStatus == 0 ? 2 : patient.syncStatus,
      );
      await _saveToDisk();
    }
  }

  Future<int> getArchivedPatientCount({String? clinicId}) async {
    await _ensureLoaded();
    return _patients.values
        .where((p) => p.isArchived && _matchesClinic(p.clinicId, clinicId))
        .length;
  }

  Future<int> getActiveStaffCount({String? clinicId}) async {
    await _ensureLoaded();
    return _users.values
        .where(
          (u) =>
              u.isActive &&
              u.role != UserRole.superAdmin &&
              _matchesClinic(u.clinicId, clinicId),
        )
        .length;
  }

  Future<List<AuditLog>> getAllAuditLogs({String? clinicId}) async {
    await _ensureLoaded();
    final logs = _auditLogs.values
        .where((l) => _matchesClinic(l.clinicId, clinicId))
        .toList();
    logs.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return logs;
  }

  Future<List<AuditLog>> filterAuditLogs({
    AuditAction? action,
    String? userId,
    DateTime? from,
    DateTime? to,
    String? clinicId,
  }) async {
    await _ensureLoaded();
    return _auditLogs.values.where((log) {
      if (!_matchesClinic(log.clinicId, clinicId)) return false;
      if (action != null && log.action != action) return false;
      if (userId != null && log.userId != userId) return false;
      if (from != null && log.timestamp.isBefore(from)) return false;
      if (to != null && log.timestamp.isAfter(to)) return false;
      return true;
    }).toList()..sort((a, b) => b.timestamp.compareTo(a.timestamp));
  }

  Future<int> getFailedLoginCount({Duration? within, String? clinicId}) async {
    await _ensureLoaded();
    final cutoff = within != null
        ? DateTime.now().subtract(within)
        : DateTime.now().subtract(const Duration(days: 7));
    return _auditLogs.values.where((log) {
      if (!_matchesClinic(log.clinicId, clinicId)) return false;
      return log.action == AuditAction.login &&
          log.description?.toLowerCase().contains('failed') == true &&
          log.timestamp.isAfter(cutoff);
    }).length;
  }

  Future<List<Patient>> getRecentlyUpdatedPatients(
    int limit, {
    String? clinicId,
  }) async {
    await _ensureLoaded();
    final active = _patients.values
        .where((p) => !p.isArchived && _matchesClinic(p.clinicId, clinicId))
        .toList();
    active.sort((a, b) {
      final bDate = b.updatedAt ?? b.createdAt;
      final aDate = a.updatedAt ?? a.createdAt;
      if (bDate == null && aDate == null) return 0;
      if (bDate == null) return -1;
      if (aDate == null) return 1;
      return bDate.compareTo(aDate);
    });
    return active.take(limit).toList();
  }

  Future<int> getPendingSyncCount() async {
    await _ensureLoaded();
    final pendingPatients = _patients.values
        .where((p) => (p.syncStatus ?? 0) != 0)
        .length;
    final pendingDocumentSyncCount = _documents.values
        .where((d) => (d.syncStatus ?? 0) != 0)
        .length;
    final pendingUsers = _users.values
        .where((u) => (u.syncStatus ?? 0) != 0)
        .length;
    final pendingAuditLogs = _auditLogs.values.where((l) => !l.isSynced).length;
    return pendingPatients +
        pendingDocumentSyncCount +
        pendingUsers +
        pendingAuditLogs +
        _syncDeletes.length;
  }

  Future<List<Map<String, String>>> getPendingSyncDeletes() async {
    await _ensureLoaded();
    return _syncDeleteJson();
  }

  Future<void> markSyncDeleteComplete(String table, String id) async {
    await _ensureLoaded();
    if (_syncDeletes.remove('$table|$id') != null) await _saveToDisk();
  }

  /// Applies a server-side deletion locally and returns the local document
  /// file paths that the caller must remove from disk.
  Future<List<String>> applyRemoteDelete(String table, String id) async {
    await _ensureLoaded();
    final documentPaths = <String>[];
    void dropDocument(String documentId) {
      final path = _documents.remove(documentId)?.filePath;
      _syncDeletes.remove('documents|$documentId');
      if (path != null && path.trim().isNotEmpty) documentPaths.add(path);
    }

    switch (table) {
      case 'patients':
        _purgedPatientIds.add(id);
        _patients.remove(id);
        // The server removes a deleted patient's documents with it.
        for (final document
            in _documents.values.where((d) => d.patientId == id).toList()) {
          dropDocument(document.id);
        }
      case 'documents':
        dropDocument(id);
      case 'clinics':
        _clinics.remove(id);
        for (final entry in _users.entries.toList()) {
          if (entry.value.clinicId == id) {
            _users[entry.key] = entry.value.copyWith(clearClinicId: true);
          }
        }
      case 'users':
        _users.remove(id);
        _userPasswordHashes.remove(id);
      case 'audit_logs':
        _auditLogs.remove(id);
      case 'notifications':
        _notifications.remove(id);
      case 'generated_reports':
        _generatedReports.remove(id);
      default:
        return documentPaths;
    }
    _syncDeletes.remove('$table|$id');
    await _saveToDisk();
    return documentPaths;
  }

  Future<void> applyRemoteUpsert(String table, Map<String, dynamic> raw) async {
    await _ensureLoaded();
    switch (table) {
      case 'patients':
        if (_purgedPatientIds.contains(raw['id'])) return;
        final patient = Patient.fromJson(raw);
        if (_purgedPatientIds.contains(patient.id)) return;
        final existing = _patients[patient.id];
        if (existing != null &&
            _shouldKeepLocalVersion(
              existing.syncStatus,
              existing.updatedAt,
              patient.updatedAt,
            )) {
          return;
        }
        _patients[patient.id] = patient.copyWith(
          syncStatus: 0,
          serverUpdatedAt: patient.updatedAt,
        );
      case 'documents':
        final document = MedicalDocument.fromJson(raw);
        final existing = _documents[document.id];
        if (existing != null &&
            _shouldKeepLocalVersion(
              existing.syncStatus,
              existing.updatedAt,
              document.updatedAt,
            )) {
          return;
        }
        _documents[document.id] = document.copyWith(
          filePath: existing?.filePath ?? document.filePath,
          syncStatus: 0,
        );
      case 'users':
        final user = User.fromJson(raw);
        final existing = _users[user.id];
        if (existing != null &&
            _shouldKeepLocalVersion(
              existing.syncStatus,
              existing.updatedAt,
              user.updatedAt,
            )) {
          return;
        }
        _users[user.id] = user.copyWith(
          pinHash: existing?.pinHash,
          syncStatus: 0,
        );
      case 'clinics':
        final clinic = Clinic.fromJson(raw);
        final existing = _clinics[clinic.id];
        if (existing != null && _sameClinic(existing, clinic)) return;
        _clinics[clinic.id] = clinic;
      case 'audit_logs':
        final log = _auditLogFromRemote(raw);
        if (_auditLogs.containsKey(log.id)) return;
        _auditLogs[log.id] = log;
      case 'notifications':
        final target = raw['target'] == 'super_admin' ? 'admin' : raw['target'];
        var notification = SystemNotification.fromJson({
          ...raw,
          'target': target,
        });
        final existing = _notifications[notification.id];
        if (existing != null) {
          if (existing.isRead && !notification.isRead) {
            notification = notification.copyWith(isRead: true);
          }
          if (jsonEncode(existing.toJson()) ==
              jsonEncode(notification.toJson())) {
            return;
          }
        }
        _notifications[notification.id] = notification;
      case 'generated_reports':
        final reportId = raw['id'] as String;
        if (raw['deleted_at'] != null) {
          if (_generatedReports.remove(reportId) == null) return;
          break;
        }
        final report = GeneratedReport.fromJson({
          ...raw,
          'file_path': _generatedReports[reportId]?.filePath,
        });
        final existing = _generatedReports[report.id];
        if (existing != null &&
            jsonEncode(existing.toJson()) == jsonEncode(report.toJson())) {
          return;
        }
        _generatedReports[report.id] = report;
      case 'system_settings':
        final value = raw['value'];
        if (value is! Map) {
          throw FormatException(
            'Realtime system_settings row has no JSON value object.',
          );
        }
        final nextSettings = SystemSettings.fromJson({
          ...Map<String, dynamic>.from(value),
          'updated_at': raw['updated_at'] ?? value['updated_at'],
        });
        if (jsonEncode(_systemSettings.toJson()) ==
            jsonEncode(nextSettings.toJson())) {
          return;
        }
        _systemSettings = nextSettings;
      case 'sync_tombstones':
        final entityType = raw['entity_type'] as String?;
        final recordId = raw['record_id'] as String?;
        if (entityType != null && recordId != null) {
          await applyRemoteDelete(entityType, recordId);
          return;
        }
        throw FormatException('Realtime tombstone is missing its entity ID.');
      default:
        throw ArgumentError.value(table, 'table', 'Unsupported realtime table');
    }
    await _saveToDisk();
  }

  bool _shouldKeepLocalVersion(
    int? localSyncStatus,
    DateTime? localUpdatedAt,
    DateTime? remoteUpdatedAt,
  ) {
    if (localSyncStatus != null && localSyncStatus != 0) return true;
    if (localUpdatedAt == null) return false;
    return remoteUpdatedAt == null || !remoteUpdatedAt.isAfter(localUpdatedAt);
  }

  AuditLog _auditLogFromRemote(Map<String, dynamic> raw) {
    final userId = raw['user_id'] as String? ?? 'system';
    final occurredAt = raw['occurred_at'] ?? raw['timestamp'];
    if (occurredAt is! String || DateTime.tryParse(occurredAt) == null) {
      throw FormatException('Realtime audit log has an invalid timestamp.');
    }

    final actionValue = (raw['action']?.toString() ?? '')
        .toLowerCase()
        .replaceAll('_', '');
    final AuditAction action;
    if (actionValue == 'insert' || actionValue.contains('create')) {
      action = AuditAction.create;
    } else if (actionValue.contains('update')) {
      action = AuditAction.update;
    } else if (actionValue.contains('delete')) {
      action = AuditAction.delete;
    } else if (actionValue.contains('login')) {
      action = AuditAction.login;
    } else if (actionValue.contains('logout')) {
      action = AuditAction.logout;
    } else if (actionValue.contains('export')) {
      action = AuditAction.export;
    } else if (actionValue.contains('print')) {
      action = AuditAction.print;
    } else if (actionValue.contains('sync')) {
      action = AuditAction.sync;
    } else if (actionValue.contains('backup')) {
      action = AuditAction.backup;
    } else if (actionValue.contains('restore')) {
      action = AuditAction.restore;
    } else if (actionValue.contains('password')) {
      action = AuditAction.passwordChange;
    } else if (actionValue.contains('pin')) {
      action = AuditAction.pinChange;
    } else if (actionValue.contains('role')) {
      action = AuditAction.roleChange;
    } else if (actionValue.contains('setting')) {
      action = AuditAction.settingsChange;
    } else {
      action = AuditAction.other;
    }
    final user = _users[userId];

    return AuditLog(
      id: raw['id'] as String,
      clinicId: raw['clinic_id'] as String?,
      userId: userId,
      userName: user?.fullName,
      userRole: user?.roleDisplay,
      action: action,
      entityType: raw['entity_type'] as String? ?? 'system',
      entityId: raw['entity_id'] as String?,
      patientId: raw['patient_id'] as String?,
      oldValues: _remoteJsonString(raw['old_values']),
      newValues: _remoteJsonString(raw['new_values']),
      timestamp: DateTime.tryParse(occurredAt) ?? DateTime.now(),
      isSynced: true,
      syncStatus: 0,
    );
  }

  String? _remoteJsonString(dynamic value) {
    if (value == null) return null;
    return value is String ? value : jsonEncode(value);
  }

  Future<SystemSettings> getSystemSettings() async {
    await _ensureLoaded();
    return _systemSettings;
  }

  Future<void> updateSystemSettings(SystemSettings settings) async {
    await _ensureLoaded();
    _systemSettings = settings.copyWith(updatedAt: DateTime.now());
    await _saveToDisk();
    notifySettingsChanges();
  }

  Future<void> replaceSyncedSystemSettings(SystemSettings settings) async {
    await _ensureLoaded();
    if (jsonEncode(_systemSettings.toJson()) == jsonEncode(settings.toJson())) {
      return;
    }
    _systemSettings = settings;
    await _saveToDisk();
    notifySettingsChanges();
  }

  Future<String> generateNextPatientId() async {
    await _ensureLoaded();
    final id = _systemSettings.generateNextPatientId();
    _systemSettings = _systemSettings.copyWith(
      patientIdSequence: _systemSettings.patientIdSequence + 1,
      updatedAt: DateTime.now(),
    );
    await _saveToDisk();
    return id;
  }

  Future<void> insertNotification(SystemNotification notification) async {
    await _ensureLoaded();
    final existing = _notifications[notification.id];
    if (existing != null &&
        jsonEncode(existing.toJson()) == jsonEncode(notification.toJson())) {
      return;
    }
    _notifications[notification.id] = notification;
    await _saveToDisk();
  }

  Future<List<SystemNotification>> getNotifications({
    NotificationTarget? target,
    bool unreadOnly = false,
    String? clinicId,
  }) async {
    await _ensureLoaded();
    return _notifications.values.where((n) {
      if (!_matchesClinic(n.clinicId, clinicId)) return false;
      if (unreadOnly && n.isRead) return false;
      if (target == null) return true;
      return n.target == target || n.target == NotificationTarget.all;
    }).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  Future<int> getUnreadNotificationCount(
    NotificationTarget target, {
    String? clinicId,
  }) async {
    final notifications = await getNotifications(
      target: target,
      unreadOnly: true,
      clinicId: clinicId,
    );
    return notifications.length;
  }

  Future<void> markNotificationRead(String id) async {
    await _ensureLoaded();
    final notification = _notifications[id];
    if (notification != null && !notification.isRead) {
      _notifications[id] = notification.copyWith(isRead: true);
      await _saveToDisk();
    }
  }

  Future<void> markAllNotificationsRead(NotificationTarget target) async {
    await _ensureLoaded();
    var changed = false;
    for (final entry in _notifications.entries) {
      if (!entry.value.isRead &&
          (entry.value.target == target ||
              entry.value.target == NotificationTarget.all)) {
        _notifications[entry.key] = entry.value.copyWith(isRead: true);
        changed = true;
      }
    }
    if (changed) {
      await _saveToDisk();
    }
  }

  Future<void> deleteNotification(String id) async {
    await _ensureLoaded();
    if (_notifications.remove(id) != null) await _saveToDisk();
  }

  Future<List<AuditLog>> getStaffActivityLogs(
    int limit, {
    String? clinicId,
  }) async {
    await _ensureLoaded();
    final logs = _auditLogs.values
        .where(
          (l) =>
              _matchesClinic(l.clinicId, clinicId) &&
              l.action != AuditAction.login &&
              l.action != AuditAction.logout,
        )
        .toList();
    logs.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return logs.take(limit).toList();
  }

  Future<void> close() async {
    await _saveToDisk();
    await _changes.close();
    await _settingsChanges.close();
  }
}

const Object _absent = Object();
