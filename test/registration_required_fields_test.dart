import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medsentry/src/models/models.dart';
import 'package:medsentry/src/providers/providers.dart';
import 'package:medsentry/src/screens/patients_screen.dart';
import 'package:medsentry/src/screens/rhu_management_screen.dart';
import 'package:medsentry/src/screens/settings_screen.dart';
import 'package:medsentry/src/widgets/app_form_dialog.dart';
import 'package:toastification/toastification.dart';

const _requiredFieldsReminder =
    'Fields marked with * are required and must be completed before proceeding.';

User _superAdmin() => User(
  id: 'admin',
  email: 'admin@example.com',
  firstName: 'Test',
  lastName: 'Admin',
  role: UserRole.superAdmin,
  isActive: true,
  pinEnabled: false,
);

Future<void> _enterPatientField(
  WidgetTester tester,
  String label,
  String value,
) async {
  final appField = find.byWidgetPredicate(
    (widget) => widget is AppFormField && widget.label == label,
  );
  final textField = find.descendant(
    of: appField,
    matching: find.byType(TextField),
  );
  await tester.ensureVisible(textField.first);
  await tester.enterText(textField.first, value);
}

Future<void> _selectPatientOption(
  WidgetTester tester,
  String label,
  String option,
) async {
  final appField = find.byWidgetPredicate(
    (widget) => widget is AppFormField && widget.label == label,
  );
  final dropdown = find.descendant(
    of: appField,
    matching: find.byType(DropdownButtonFormField<String>),
  );

  await tester.ensureVisible(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('patient registration shows the required-fields reminder and '
      'marks missing required ZIP code', (tester) async {
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    var patientAdded = false;

    await tester.pumpWidget(
      ProviderScope(
        child: ToastificationWrapper(
          child: MaterialApp(
            theme: buildMedSentryTheme(Brightness.light),
            home: Scaffold(
              body: PatientRegistrationDialog(
                onPatientAdded: () => patientAdded = true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(_requiredFieldsReminder), findsOneWidget);

    await tester.tap(find.text('Register Patient'));
    await tester.pumpAndSettle();

    final zipField = find.byWidgetPredicate(
      (widget) => widget is AppFormField && widget.label == 'ZIP Code',
    );
    expect(zipField, findsOneWidget);
    expect(
      find.descendant(of: zipField, matching: find.text(' *')),
      findsOneWidget,
    );
    expect(find.text('ZIP Code is required.'), findsOneWidget);
    expect(patientAdded, isFalse);
  });

  testWidgets('super admin must choose an RHU when every other patient field '
      'is valid', (tester) async {
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => _superAdmin()),
          clinicsProvider.overrideWith(
            (ref) async => const [
              Clinic(id: 'rhu-test', name: 'RHU Test', code: 'RHU-TEST'),
            ],
          ),
        ],
        child: ToastificationWrapper(
          child: MaterialApp(
            theme: buildMedSentryTheme(Brightness.light),
            home: Scaffold(
              body: PatientRegistrationDialog(onPatientAdded: () {}),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _enterPatientField(tester, 'Last Name (LN)', 'Santos');
    await _enterPatientField(tester, 'First Name (FN)', 'Ana');

    final dateField = find.byWidgetPredicate(
      (widget) => widget is AppFormField && widget.label == 'Date of Birth',
    );
    final dateButton = find.descendant(
      of: dateField,
      matching: find.byType(OutlinedButton),
    );
    await tester.ensureVisible(dateButton);
    await tester.tap(dateButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    await _selectPatientOption(tester, 'Gender', 'Male');
    await _selectPatientOption(tester, 'Civil Status', 'Single');
    await _selectPatientOption(tester, 'Municipality', 'Cantilan');
    await _selectPatientOption(tester, 'Barangay', 'Bugsukan');
    await _enterPatientField(tester, 'Purok / Sitio', 'Purok 1');
    await _enterPatientField(tester, 'Street / House No.', '123 Main Street');
    await _enterPatientField(tester, 'Mobile Number', '09171234567');
    await _enterPatientField(tester, 'Full Name', 'Juan Dela Cruz');
    await _selectPatientOption(tester, 'Relationship', 'Spouse');
    await _enterPatientField(tester, 'Emergency Contact Number', '09181234567');

    await tester.tap(find.text('Register Patient'));
    await tester.pumpAndSettle();

    expect(find.text('RHU is required.'), findsOneWidget);
  });

  testWidgets('user account registration shows the reminder and blocks an '
      'empty account', (tester) async {
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => _superAdmin()),
          clinicsProvider.overrideWith((ref) => Future.value(<Clinic>[])),
        ],
        child: MaterialApp(
          theme: buildMedSentryTheme(Brightness.light),
          home: const Scaffold(body: StaffFormDialog()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(_requiredFieldsReminder), findsOneWidget);

    await tester.tap(find.text('Create User'));
    await tester.pumpAndSettle();

    expect(find.text('Gmail Address is required.'), findsOneWidget);
    expect(find.text('Add User Account'), findsOneWidget);
  });

  testWidgets('RHU registration shows the reminder and blocks an empty '
      'facility', (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => _superAdmin()),
          clinicsProvider.overrideWith((ref) => Future.value(<Clinic>[])),
          usersProvider.overrideWith((ref) => Future.value(<User>[])),
        ],
        child: MaterialApp(
          theme: buildMedSentryTheme(Brightness.light),
          home: const RhuManagementScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add Facility').first);
    await tester.pumpAndSettle();

    expect(find.text(_requiredFieldsReminder), findsOneWidget);

    await tester.tap(find.text('Register Facility'));
    await tester.pumpAndSettle();

    expect(find.text('Facility name is required.'), findsOneWidget);
    expect(find.text('Register Rural Health Unit'), findsOneWidget);
  });
}
