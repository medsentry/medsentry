import 'package:flutter_test/flutter_test.dart';
import 'package:medsentry/src/database/simple_database.dart';
import 'package:medsentry/src/database/storage/storage_interface.dart';
import 'package:medsentry/src/models/clinic.dart';
import 'package:medsentry/src/repositories/clinic_repository.dart';
import 'package:medsentry/src/services/audit_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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

void main() {
  test(
    'permanent deletion without a Supabase session preserves the RHU',
    () async {
      final database = SimpleDatabase.withStorageForTesting(
        _MemoryDatabaseStorage(),
      );
      const clinic = Clinic(
        id: 'archived-rhu',
        name: 'Archived RHU',
        code: 'RHU-ARCH',
        status: 'inactive',
        archivedAt: null,
      );
      await database.insertClinic(clinic);
      final repository = ClinicRepository(
        database,
        AuditService(database),
        SupabaseClient('http://127.0.0.1:54321', 'test-key'),
      );

      await expectLater(
        repository.deleteClinic(clinic.id),
        throwsA(isA<StateError>()),
      );

      expect(await database.getClinicById(clinic.id), clinic);
    },
  );
}
