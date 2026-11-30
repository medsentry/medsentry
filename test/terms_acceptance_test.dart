import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medsentry/src/database/simple_database.dart';
import 'package:medsentry/src/database/storage/storage_interface.dart';
import 'package:medsentry/src/services/terms_acceptance_service.dart';
import 'package:medsentry/src/services/terms_document.dart';
import 'package:medsentry/src/widgets/terms_document_view.dart';

class _ToggleFailureDatabaseStorage implements DatabaseStorage {
  String? store;
  bool failWrites = false;
  int writeAttempts = 0;

  @override
  Future<String?> readStore() async => store;

  @override
  Future<void> writeStore(String jsonString) async {
    writeAttempts++;
    if (failWrites) throw StateError('Local store unavailable');
    store = jsonString;
  }

  @override
  Future<String> createBackup(String jsonString, {String? passphrase}) async =>
      jsonString;

  @override
  void setCustomStoreFile(dynamic file) {}
}

void main() {
  late Directory tempDirectory;
  late File storeFile;
  late SimpleDatabase database;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDirectory = await Directory.systemTemp.createTemp(
      'medsentry_terms_test',
    );
    storeFile = File('${tempDirectory.path}/store.json');
    database = SimpleDatabase();
    await database.useStoreFileForTesting(storeFile);
  });

  tearDown(() async {
    if (await tempDirectory.exists()) {
      await tempDirectory.delete(recursive: true);
    }
  });

  test('acceptance_is_persisted_after_store_reload', () async {
    await database.setAcceptedTermsVersion('user-a', 'draft-2026-11-28-v1');

    await database.useStoreFileForTesting(storeFile);

    expect(
      await database.getAcceptedTermsVersion('user-a'),
      'draft-2026-11-28-v1',
    );
  });

  test('acceptance_is_scoped_to_user_id', () async {
    await database.setAcceptedTermsVersion('user-a', 'draft-2026-11-28-v1');

    expect(await database.getAcceptedTermsVersion('user-b'), isNull);
  });

  test(
    'new_policy_version_invalidates_only_that_accounts_acceptance',
    () async {
      final oldPolicy = TermsAcceptanceService(
        database,
        policyVersion: 'draft-2026-10-01-v1',
      );
      await oldPolicy.recordAcceptance('user-a');
      await TermsAcceptanceService(database).recordAcceptance('user-b');

      final currentPolicy = TermsAcceptanceService(database);

      expect(await currentPolicy.hasAcceptedCurrent('user-a'), isFalse);
      expect(await currentPolicy.hasAcceptedCurrent('user-b'), isTrue);
    },
  );

  test(
    'failed_acceptance_write_does_not_change_state_and_can_be_retried',
    () async {
      final storage = _ToggleFailureDatabaseStorage()..failWrites = true;
      final failedDatabase = SimpleDatabase.withStorageForTesting(storage);
      final terms = TermsAcceptanceService(failedDatabase);

      await expectLater(
        terms.recordAcceptance('user-a'),
        throwsA(isA<StateError>()),
      );

      expect(await terms.hasAcceptedCurrent('user-a'), isFalse);
      expect(
        await TermsAcceptanceService(
          SimpleDatabase.withStorageForTesting(storage),
        ).hasAcceptedCurrent('user-a'),
        isFalse,
      );
      expect(storage.writeAttempts, 1);

      storage.failWrites = false;
      await terms.recordAcceptance('user-a');

      expect(storage.writeAttempts, 2);
      expect(
        await TermsAcceptanceService(
          SimpleDatabase.withStorageForTesting(storage),
        ).hasAcceptedCurrent('user-a'),
        isTrue,
      );
    },
  );

  test('record_acceptance_stores_current_version', () async {
    await TermsAcceptanceService(database).recordAcceptance('user-a');

    expect(
      await database.getAcceptedTermsVersion('user-a'),
      'draft-2026-11-28-v1',
    );
  });

  testWidgets('current_terms_are_marked_as_draft', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: TermsDocumentView())),
    );

    expect(find.text('Draft for RHU review — not approved'), findsOneWidget);
    expect(find.text(TermsDocument.title), findsOneWidget);
  });
}
