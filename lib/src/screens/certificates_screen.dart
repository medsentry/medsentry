import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../models/models.dart';
import '../providers/providers.dart';
import '../services/app_notification.dart';
import '../services/certificate_service.dart';
import '../services/certificate_verification_service.dart';
import '../widgets/app_form_dialog.dart';
import '../navigation/navigation_memory.dart';
import '../widgets/layout/responsive_layout.dart';
import '../widgets/loading_state.dart';
import '../widgets/scrolling_tab_layout.dart';

class CertificatesScreen extends ConsumerStatefulWidget {
  const CertificatesScreen({super.key});

  @override
  ConsumerState<CertificatesScreen> createState() => _CertificatesScreenState();
}

class _CertificatesScreenState extends ConsumerState<CertificatesScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  static const _tabs = TabMemory('certificates', ['issue', 'registry']);
  CertificateType _selectedType = CertificateType.medicalCertificate;
  String? _selectedPatientId;
  final _purposeController = TextEditingController();
  final _requesterController = TextEditingController();
  final _findingsController = TextEditingController();
  final _recommendationsController = TextEditingController();
  final _restDaysController = TextEditingController();
  final _searchArchiveController = TextEditingController();
  bool _isGenerating = false;
  IssuedCertificate? _certificateNeedingArchive;
  String? _archiveRetryError;
  ScaffoldMessengerState? _scaffoldMessenger;

  @override
  void initState() {
    super.initState();
    // Opens on the tab in the address, else the one last used here.
    _tabController = _tabs.createController(context: context, vsync: this);
    _purposeController.addListener(_onFieldChanged);
    _requesterController.addListener(_onFieldChanged);
    _findingsController.addListener(_onFieldChanged);
    _recommendationsController.addListener(_onFieldChanged);
    _restDaysController.addListener(_onFieldChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scaffoldMessenger = ScaffoldMessenger.maybeOf(context);
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    if (_certificateNeedingArchive != null) {
      _scaffoldMessenger?.hideCurrentMaterialBanner();
    }
    _tabController.dispose();
    _purposeController.dispose();
    _requesterController.dispose();
    _findingsController.dispose();
    _recommendationsController.dispose();
    _restDaysController.dispose();
    _searchArchiveController.dispose();
    super.dispose();
  }

  Patient? _resolveSelectedPatient(List<Patient> patients) {
    if (_selectedPatientId == null) return null;
    for (final p in patients) {
      if (p.id == _selectedPatientId) return p;
    }
    return null;
  }

  void _applyPreset({
    required String purpose,
    required String findings,
    required String recommendations,
    String restDays = '',
  }) {
    _purposeController.text = purpose;
    _findingsController.text = findings;
    _recommendationsController.text = recommendations;
    _restDaysController.text = restDays;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Applied preset: $purpose'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final archiveAsync = ref.watch(issuedCertificatesProvider);
    final archiveCount = archiveAsync.valueOrNull?.length ?? 0;

    return ResponsiveContentContainer(
      padding: ResponsiveLayout.pagePadding(context),
      child: Builder(
        builder: (context) {
          final tabView = TabBarView(
            controller: _tabController,
            // Kept alive so the form and the registry search survive a
            // switch between tabs.
            children: [
              KeepAliveTab(child: _buildIssuanceTab(context, isDark)),
              KeepAliveTab(
                child: _buildArchiveTab(context, isDark, archiveAsync),
              ),
            ],
          );

          // The whole page scrolls with the open tab, not just the tab.
          return ScrollingTabLayout(
            header: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.cardSurface : Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isDark
                        ? AppColors.borderSubtle
                        : AppColors.lightBorder,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.verified_outlined,
                      size: 22,
                      color: isDark
                          ? AppColors.textSecondary
                          : AppColors.lightTextSecondary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Medical Certificates & Clearances',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.2,
                              color: isDark
                                  ? AppColors.textPrimary
                                  : AppColors.lightTextPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Issue verified medical certificates, return-to-work clearances, and patient summaries',
                            style: TextStyle(
                              fontSize: 13,
                              color: isDark
                                  ? AppColors.textSecondary
                                  : AppColors.lightTextSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.cardSurface : Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isDark
                        ? AppColors.borderSubtle
                        : AppColors.lightBorder,
                  ),
                ),
                // Wraps onto a second line on phones instead of overflowing.
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 4,
                  children: [
                    Icon(
                      Icons.query_stats_rounded,
                      size: 15,
                      color: isDark
                          ? AppColors.textTertiary
                          : AppColors.lightTextSecondary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '$archiveCount active certificates',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: isDark
                            ? AppColors.textPrimary
                            : AppColors.lightTextPrimary,
                      ),
                    ),
                    Text(
                      ' · ',
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark
                            ? AppColors.textTertiary
                            : AppColors.lightTextMuted,
                      ),
                    ),
                    Text(
                      'Based on DOH AO No. 2021-0037',
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark
                            ? AppColors.textSecondary
                            : AppColors.lightTextSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            tabBar: TabBar(
              controller: _tabController,
              isScrollable: true,
              labelColor: isDark
                  ? AppColors.primaryEmerald
                  : AppColors.primaryEmeraldDark,
              unselectedLabelColor: isDark
                  ? AppColors.textSecondary
                  : AppColors.lightTextSecondary,
              indicatorColor: isDark
                  ? AppColors.primaryEmerald
                  : AppColors.primaryEmeraldDark,
              indicatorWeight: 2,
              // Shorter labels on phones so both tabs fit on screen.
              tabs: [
                Tab(
                  icon: const Icon(Icons.edit_document, size: 16),
                  child: Text(
                    ResponsiveLayout.isMobile(context)
                        ? 'Issue certificate'
                        : 'Issue Certificate & Live Preview',
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
                Tab(
                  icon: const Icon(Icons.history_edu, size: 16),
                  child: Text(
                    ResponsiveLayout.isMobile(context)
                        ? 'Registry ($archiveCount)'
                        : 'Issued Registry ($archiveCount)',
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
              ],
            ),
            tabView: tabView,
          );
        },
      ),
    );
  }

  Widget _buildIssuanceTab(BuildContext context, bool isDark) {
    final isMobile = ResponsiveLayout.isMobile(context);
    final settingsAsync = ref.watch(systemSettingsProvider);
    final settings = settingsAsync.valueOrNull;

    if (isMobile) {
      return SingleChildScrollView(
        child: Column(
          children: [
            _buildCertificateForm(context, isDark, settings),
            const SizedBox(height: 20),
            _buildLivePreviewCard(context, isDark, settings),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 6,
            child: _buildCertificateForm(context, isDark, settings),
          ),
          const SizedBox(width: 20),
          Expanded(
            flex: 5,
            child: _buildLivePreviewCard(context, isDark, settings),
          ),
        ],
      ),
    );
  }

  Widget _buildCertificateForm(
    BuildContext context,
    bool isDark,
    SystemSettings? settings,
  ) {
    final patientsAsync = ref.watch(patientsProvider);
    final patients = patientsAsync.valueOrNull ?? const <Patient>[];
    final selectedPatient = _resolveSelectedPatient(patients);

    return Container(
      padding: EdgeInsets.all(ResponsiveLayout.isMobile(context) ? 14 : 18),
      decoration: BoxDecoration(
        color: isDark ? AppColors.cardSurface : Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? AppColors.borderSubtle : AppColors.lightBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.assignment_outlined,
                size: 18,
                color: isDark
                    ? AppColors.textSecondary
                    : AppColors.lightTextSecondary,
              ),
              const SizedBox(width: 8),
              Text(
                'Document Parameters',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: isDark
                      ? AppColors.textPrimary
                      : AppColors.lightTextPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            children: CertificateType.values.map((type) {
              return ChoiceChip(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                label: Text(
                  type.displayName,
                  style: const TextStyle(fontSize: 13),
                ),
                selected: _selectedType == type,
                onSelected: (_) => setState(() => _selectedType = type),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          if (_selectedType == CertificateType.medicalCertificate) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.inputSurface
                    : AppColors.lightAppBackground,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isDark
                      ? AppColors.borderSubtle
                      : AppColors.lightBorder,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.bolt,
                        size: 15,
                        color: isDark
                            ? AppColors.pending
                            : const Color(0xFFD97706),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          '1-Click Clinical Presets',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                            color: isDark
                                ? AppColors.textPrimary
                                : AppColors.lightTextPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Tap to prefill findings',
                          textAlign: TextAlign.end,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark
                                ? AppColors.textTertiary
                                : AppColors.lightTextMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ActionChip(
                        avatar: const Icon(Icons.work_outline, size: 14),
                        label: const Text(
                          'Fit to Work',
                          style: TextStyle(fontSize: 13),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        side: BorderSide(
                          color: isDark
                              ? AppColors.borderSubtle
                              : AppColors.lightBorderActive,
                        ),
                        onPressed: () => _applyPreset(
                          purpose: 'Employment & Return-to-Work Clearance',
                          findings:
                              'Physical examination shows patient is afebrile, alert, conscious, ambulatory, with stable vital signs. Cardiopulmonary findings are normal with no residual signs of communicable illness.',
                          recommendations:
                              'Fit to resume normal employment and occupational duties. Practice proper hand hygiene.',
                        ),
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.school_outlined, size: 14),
                        label: const Text(
                          'School / P.E.',
                          style: TextStyle(fontSize: 13),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        side: BorderSide(
                          color: isDark
                              ? AppColors.borderSubtle
                              : AppColors.lightBorderActive,
                        ),
                        onPressed: () => _applyPreset(
                          purpose: 'School Readmission & P.E. Clearance',
                          findings:
                              'Patient was evaluated and found physically fit with normal heart and lung sounds. No contraindications to academic or physical activity.',
                          recommendations:
                              'Cleared to attend classes and participate in physical education and sports activities.',
                        ),
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.bed_outlined, size: 14),
                        label: const Text(
                          'Bed Rest (3 Days)',
                          style: TextStyle(fontSize: 13),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        side: BorderSide(
                          color: isDark
                              ? AppColors.borderSubtle
                              : AppColors.lightBorderActive,
                        ),
                        onPressed: () => _applyPreset(
                          purpose: 'Medical Excusal / Sick Leave',
                          findings:
                              'Patient presented with acute upper respiratory tract symptoms, low-grade fever, and malaise. Physical evaluation indicates need for convalescence.',
                          recommendations:
                              'Home isolation, prescribed medication compliance, adequate hydration, and strict bed rest for 3 consecutive days.',
                          restDays: '3',
                        ),
                      ),
                      ActionChip(
                        avatar: const Icon(
                          Icons.local_hospital_outlined,
                          size: 14,
                        ),
                        label: const Text(
                          'Referral Slip',
                          style: TextStyle(fontSize: 13),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        side: BorderSide(
                          color: isDark
                              ? AppColors.borderSubtle
                              : AppColors.lightBorderActive,
                        ),
                        onPressed: () => _applyPreset(
                          purpose:
                              'Tertiary Level Evaluation & Diagnostic Work-up',
                          findings:
                              'Clinical findings warrant advanced diagnostic work-up and specialized medical management unavailable at the primary RHU tier.',
                          recommendations:
                              'Advised prompt transfer and clinical evaluation at the Provincial/District Hospital.',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          Text(
            'Target Patient',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: isDark
                  ? AppColors.textPrimary
                  : AppColors.lightTextPrimary,
            ),
          ),
          const SizedBox(height: 8),
          patientsAsync.when(
            skipLoadingOnReload: true,
            data: (patientsList) => AppSearchableDropdown<Patient>(
              label: 'Patient',
              hint: 'Search patient by name, ID, phone, or barangay...',
              value: _resolveSelectedPatient(patientsList),
              items: patientsList,
              itemLabel: (p) => '${p.fullName} (${p.id})',
              itemSubtitle: (p) =>
                  'Age: ${p.age ?? 'N/A'} • ${p.gender ?? ''} • Brgy. ${p.barangay ?? 'N/A'}',
              itemLeading: (p) => Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.inputSurface
                      : AppColors.lightElevatedSurface,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isDark
                        ? AppColors.borderSubtle
                        : AppColors.lightBorder,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  p.initials,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isDark
                        ? AppColors.textPrimary
                        : AppColors.lightTextPrimary,
                  ),
                ),
              ),
              searchMatcher: (p, q) {
                final haystack = [
                  p.fullName,
                  p.id,
                  p.contactNumber ?? '',
                  p.barangay ?? '',
                  p.philHealthNumber ?? '',
                ].join(' ').toLowerCase();
                return haystack.contains(q);
              },
              onChanged: (p) {
                setState(() => _selectedPatientId = p?.id);
              },
            ),
            loading: () => const LinearProgressIndicator(),
            error: (error, _) => AppErrorState(
              title: 'Patient list could not be loaded',
              error: error,
              onRetry: () => ref.invalidate(patientsProvider),
            ),
          ),
          if (selectedPatient != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.inputSurface
                    : AppColors.lightAppBackground,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isDark
                      ? AppColors.borderSubtle
                      : AppColors.lightBorderActive,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.person_outline,
                    size: 15,
                    color: isDark
                        ? AppColors.primaryEmerald
                        : AppColors.primaryEmeraldDark,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Selected: ${selectedPatient.fullName} | Age ${selectedPatient.age ?? "—"} | ${selectedPatient.gender ?? "—"} | Brgy. ${selectedPatient.barangay ?? "Unspecified"}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: isDark
                            ? AppColors.textPrimary
                            : AppColors.lightTextPrimary,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _selectedPatientId = null),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                    ),
                    child: const Text('Change', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),
          ],
          if (_selectedType == CertificateType.medicalCertificate) ...[
            const SizedBox(height: 16),
            TextField(
              controller: _purposeController,
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                labelText: 'Purpose *',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(
                    color: isDark
                        ? AppColors.borderSubtle
                        : AppColors.lightBorderActive,
                  ),
                ),
                hintText:
                    'e.g. Employment, School clearance, Legal, Sick leave',
                prefixIcon: const Icon(Icons.flag_outlined, size: 16),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _requesterController,
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                labelText: 'Name of Person Requesting (optional)',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(
                    color: isDark
                        ? AppColors.borderSubtle
                        : AppColors.lightBorderActive,
                  ),
                ),
                hintText: 'Enter the requester name',
                prefixIcon: const Icon(Icons.person_outline, size: 16),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _findingsController,
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                labelText: 'Clinical Findings & Examination Observations *',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(
                    color: isDark
                        ? AppColors.borderSubtle
                        : AppColors.lightBorderActive,
                  ),
                ),
                hintText:
                    'e.g. Afebrile, BP 120/80 mmHg, clear breath sounds...',
                prefixIcon: const Icon(
                  Icons.medical_services_outlined,
                  size: 16,
                ),
              ),
              maxLines: 3,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _recommendationsController,
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                labelText: 'Medical Recommendations & Plan *',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(
                    color: isDark
                        ? AppColors.borderSubtle
                        : AppColors.lightBorderActive,
                  ),
                ),
                hintText:
                    'e.g. Fit to work, rest for 3 days, avoid heavy lifting...',
                prefixIcon: const Icon(Icons.thumb_up_alt_outlined, size: 16),
              ),
              maxLines: 3,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _restDaysController,
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                labelText: 'Recommended Rest Days (optional)',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(
                    color: isDark
                        ? AppColors.borderSubtle
                        : AppColors.lightBorderActive,
                  ),
                ),
                hintText: 'e.g. 3',
                prefixIcon: const Icon(Icons.hotel_outlined, size: 16),
              ),
              keyboardType: TextInputType.number,
            ),
          ],
          const SizedBox(height: 24),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent(
                    Theme.of(context).brightness == Brightness.dark,
                  ),
                  foregroundColor:
                      Theme.of(context).brightness == Brightness.dark
                      ? AppColors.textOnEmerald
                      : Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed:
                    _isGenerating ||
                        _certificateNeedingArchive != null ||
                        selectedPatient == null
                    ? null
                    : () => _generate(
                        context,
                        settings,
                        selectedPatient,
                        exportPdf: false,
                      ),
                icon: _isGenerating
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.print_outlined, size: 16),
                label: Text(
                  _isGenerating ? 'Generating...' : 'Generate & Print',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  side: BorderSide(
                    color: isDark
                        ? AppColors.borderSubtle
                        : AppColors.lightBorderActive,
                  ),
                ),
                onPressed:
                    _isGenerating ||
                        _certificateNeedingArchive != null ||
                        selectedPatient == null
                    ? null
                    : () => _generate(
                        context,
                        settings,
                        selectedPatient,
                        exportPdf: true,
                      ),
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                label: const Text(
                  'Export PDF',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLivePreviewCard(
    BuildContext context,
    bool isDark,
    SystemSettings? settings,
  ) {
    final user = ref.watch(currentUserProvider);
    final clinics = ref.watch(clinicsProvider).valueOrNull ?? const <Clinic>[];
    final patients =
        ref.watch(patientsProvider).valueOrNull ?? const <Patient>[];
    final selectedPatient = _resolveSelectedPatient(patients);

    final targetClinicId = selectedPatient?.clinicId ?? user?.clinicId;
    Clinic? matchedClinic;
    if (targetClinicId != null) {
      for (final c in clinics) {
        if (c.id == targetClinicId) {
          matchedClinic = c;
          break;
        }
      }
    }

    final clinicName = matchedClinic?.name.isNotEmpty == true
        ? matchedClinic!.name
        : (settings?.clinicName.isNotEmpty == true
              ? settings!.clinicName
              : 'Rural Health Unit');
    final clinicAddress = matchedClinic?.address?.isNotEmpty == true
        ? matchedClinic!.address!
        : (settings?.clinicAddress.isNotEmpty == true
              ? settings!.clinicAddress
              : 'Surigao del Sur');
    final municipalityLabel = matchedClinic?.municipality?.isNotEmpty == true
        ? matchedClinic!.municipality!.toUpperCase()
        : clinicAddress.toUpperCase();
    final signatoryName = user?.fullName.isNotEmpty == true
        ? user!.fullName
        : 'Attending Health Officer';
    final signatoryRole = user?.roleDisplayName ?? 'Health Officer';
    final licenseNo = user?.licenseNumber?.trim();

    if (_selectedType == CertificateType.medicalCertificate) {
      return _buildMedicalCertificatePreview(
        isDark: isDark,
        settings: settings,
        clinicName: clinicName,
        clinicAddress: clinicAddress,
        selectedPatient: selectedPatient,
        signatoryName: signatoryName,
        signatoryRole: signatoryRole,
        licenseNumber: licenseNo,
      );
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? AppColors.cardSurface : Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? AppColors.borderSubtle : AppColors.lightBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.preview_outlined,
                size: 16,
                color: isDark
                    ? AppColors.textSecondary
                    : AppColors.lightTextSecondary,
              ),
              const SizedBox(width: 8),
              Text(
                'LIVE DOCUMENT PREVIEW',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 11,
                  letterSpacing: 0.8,
                  color: isDark
                      ? AppColors.textSecondary
                      : AppColors.lightTextSecondary,
                ),
              ),
              const SizedBox(width: 8),
              const Spacer(),
              // Long clinic names truncate instead of pushing the row wide.
              Flexible(
                flex: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppColors.inputSurface
                        : AppColors.lightElevatedSurface,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: isDark
                          ? AppColors.borderSubtle
                          : AppColors.lightBorderActive,
                    ),
                  ),
                  child: Text(
                    'A4 Standard • $clinicName',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      color: isDark
                          ? AppColors.textSecondary
                          : AppColors.lightTextSecondary,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            decoration: BoxDecoration(
              color: isDark ? AppColors.modalSurface : Colors.white,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: isDark
                    ? AppColors.borderActive
                    : AppColors.lightBorderActive,
                width: 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Text(
                  'Republic of the Philippines',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'DEPARTMENT OF HEALTH • $municipalityLabel',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  clinicName.toUpperCase(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
                Text(
                  clinicAddress,
                  style: TextStyle(
                    fontSize: 9,
                    color: isDark
                        ? AppColors.textMuted
                        : AppColors.lightTextMuted,
                  ),
                ),
                const SizedBox(height: 12),
                Divider(
                  thickness: 1.5,
                  color: isDark ? AppColors.border : Colors.grey.shade400,
                ),
                const SizedBox(height: 14),
                Text(
                  _selectedType == CertificateType.medicalCertificate
                      ? 'MEDICAL CERTIFICATE'
                      : 'PATIENT RECORD SUMMARY',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2,
                    decoration: TextDecoration.underline,
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'Date: ${DateFormat('MMMM d, yyyy').format(DateTime.now())}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'TO WHOM IT MAY CONCERN:',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: 12),
                if (selectedPatient == null)
                  Container(
                    padding: const EdgeInsets.all(24),
                    alignment: Alignment.center,
                    child: Column(
                      children: [
                        Icon(
                          Icons.touch_app_outlined,
                          size: 36,
                          color: isDark
                              ? AppColors.textMuted
                              : AppColors.lightTextMuted,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Select a patient on the left to see live document preview with official certification text.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark
                                ? AppColors.textMuted
                                : AppColors.lightTextMuted,
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'This is to certify that ${selectedPatient.fullName.toUpperCase()}, '
                      '${selectedPatient.age ?? "—"} years of age, ${selectedPatient.gender ?? "—"}, '
                      'resident of Barangay ${selectedPatient.barangay ?? clinicAddress}, '
                      'was clinically examined and attended to at this health facility on '
                      '${DateFormat('MMMM d, yyyy').format(DateTime.now())}.',
                      textAlign: TextAlign.justify,
                      style: const TextStyle(fontSize: 12, height: 1.6),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (_selectedType == CertificateType.medicalCertificate) ...[
                    _buildPreviewRow(
                      'PURPOSE:',
                      _purposeController.text.trim().isEmpty
                          ? '[Specify Purpose]'
                          : _purposeController.text.trim(),
                    ),
                    const SizedBox(height: 10),
                    _buildPreviewRow(
                      'CLINICAL FINDINGS:',
                      _findingsController.text.trim().isEmpty
                          ? '[Specify Findings]'
                          : _findingsController.text.trim(),
                    ),
                    const SizedBox(height: 10),
                    _buildPreviewRow(
                      'RECOMMENDATIONS:',
                      _recommendationsController.text.trim().isEmpty
                          ? '[Specify Recommendations]'
                          : _recommendationsController.text.trim(),
                    ),
                    if (_restDaysController.text.trim().isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _buildPreviewRow(
                        'MEDICAL REST:',
                        'Patient is advised to observe ${_restDaysController.text.trim()} day(s) of bed rest for full recovery.',
                      ),
                    ],
                  ],
                  const SizedBox(height: 28),
                  Align(
                    alignment: Alignment.centerRight,
                    child: SizedBox(
                      width: 220,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Container(
                            height: 38,
                            alignment: Alignment.bottomCenter,
                            child: const Text(
                              '[Digitally Signed / E-Signature]',
                              style: TextStyle(
                                fontSize: 9,
                                fontStyle: FontStyle.italic,
                                color: Colors.blueGrey,
                              ),
                            ),
                          ),
                          Container(
                            height: 1,
                            color: isDark
                                ? AppColors.borderActive
                                : Colors.black87,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            signatoryName,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            signatoryRole,
                            style: const TextStyle(fontSize: 10),
                          ),
                          if (licenseNo != null && licenseNo.isNotEmpty)
                            Text(
                              'PRC License No. $licenseNo',
                              style: const TextStyle(fontSize: 9),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? AppColors.inputSurface
                          : AppColors.lightAppBackground,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: isDark
                            ? AppColors.borderSubtle
                            : AppColors.lightBorder,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          size: 13,
                          color: isDark
                              ? AppColors.primaryEmerald
                              : AppColors.primaryEmeraldDark,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Preview only • Authentication and authorization are not verified here.',
                            style: TextStyle(
                              fontSize: 9,
                              color: isDark
                                  ? AppColors.textTertiary
                                  : AppColors.lightTextMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSealPlaceholder(double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.blueGrey.shade400),
      ),
      alignment: Alignment.center,
      child: const Text(
        'SEAL\nPLACEHOLDER',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Colors.blueGrey,
          fontSize: 6,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _buildQrPlaceholder(double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        border: Border.all(color: Colors.blueGrey.shade500),
      ),
      alignment: Alignment.center,
      child: const Text(
        'QR\nNOT ACTIVE',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Colors.blueGrey,
          fontSize: 7,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _buildMedicalCertificatePreview({
    required bool isDark,
    required SystemSettings? settings,
    required String clinicName,
    required String clinicAddress,
    required Patient? selectedPatient,
    required String signatoryName,
    required String signatoryRole,
    required String? licenseNumber,
  }) {
    final province = settings?.province ?? '';
    final municipality = settings?.municipality ?? '';
    final clinicContact = settings?.clinicContact ?? '';
    final issuedAt = DateTime.now();
    final examDate = selectedPatient?.lastVisitDate;
    final address = selectedPatient?.address?.trim().isNotEmpty == true
        ? selectedPatient!.address!.trim()
        : [
            selectedPatient?.barangay,
            selectedPatient?.city,
            selectedPatient?.province,
          ].where((part) => part?.trim().isNotEmpty == true).join(', ');
    final paperText = const Color(0xFF202020);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? AppColors.cardSurface : Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? AppColors.borderSubtle : AppColors.lightBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.preview_outlined,
                size: 16,
                color: isDark
                    ? AppColors.textSecondary
                    : AppColors.lightTextSecondary,
              ),
              const SizedBox(width: 8),
              Text(
                'LIVE DOCUMENT PREVIEW',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 11,
                  letterSpacing: 0.8,
                  color: isDark
                      ? AppColors.textSecondary
                      : AppColors.lightTextSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AspectRatio(
            aspectRatio: 210 / 297,
            child: Container(
              color: Colors.white,
              foregroundDecoration: BoxDecoration(
                border: Border.all(color: const Color(0xFFB8B8B8)),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      FittedBox(
                        fit: BoxFit.fill,
                        child: SizedBox(
                          width: 400,
                          height: 566,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: Text(
                                    'DRAFT - NOT VALID',
                                    style: TextStyle(
                                      color: Colors.red.shade800,
                                      fontSize: 8,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    _buildSealPlaceholder(38),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Column(
                                        children: [
                                          Text(
                                            'Republic of the Philippines',
                                            style: TextStyle(
                                              color: paperText,
                                              fontSize: 9,
                                            ),
                                          ),
                                          if (province.trim().isNotEmpty)
                                            Text(
                                              'PROVINCE OF ${province.toUpperCase()}',
                                              style: TextStyle(
                                                color: paperText,
                                                fontSize: 8,
                                              ),
                                            ),
                                          Text(
                                            clinicName.toUpperCase(),
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: paperText,
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          if (municipality.trim().isNotEmpty)
                                            Text(
                                              municipality,
                                              style: TextStyle(
                                                color: paperText,
                                                fontSize: 8,
                                              ),
                                            ),
                                          Text(
                                            clinicAddress,
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: paperText,
                                              fontSize: 8,
                                            ),
                                          ),
                                          if (clinicContact.trim().isNotEmpty)
                                            Text(
                                              'Tel. No. $clinicContact',
                                              style: TextStyle(
                                                color: paperText,
                                                fontSize: 8,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    _buildSealPlaceholder(38),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Divider(height: 1, color: Colors.grey.shade700),
                                const SizedBox(height: 4),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: SizedBox(
                                    width: 180,
                                    child: Column(
                                      children: [
                                        _previewDocumentField(
                                          'Certificate No.',
                                          'Assigned on issue',
                                        ),
                                        _previewDocumentField(
                                          'HRN',
                                          selectedPatient?.id ?? '',
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: SizedBox(
                                    width: 180,
                                    child: _previewDocumentField(
                                      'Date',
                                      DateFormat(
                                        'MMMM d, yyyy',
                                      ).format(issuedAt),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Center(
                                  child: Column(
                                    children: [
                                      Text(
                                        'MEDICAL CERTIFICATE',
                                        style: TextStyle(
                                          color: paperText,
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      Text(
                                        'DRAFT COPY',
                                        style: TextStyle(
                                          color: paperText,
                                          fontSize: 8,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'This is to certify that',
                                  style: TextStyle(
                                    color: paperText,
                                    fontSize: 8,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                _previewDocumentField(
                                  'Patient Name',
                                  selectedPatient?.fullName ?? '',
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    Expanded(
                                      child: _previewDocumentField(
                                        'Age',
                                        selectedPatient?.age?.toString() ?? '',
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: _previewDocumentField(
                                        'Sex',
                                        selectedPatient?.gender ?? '',
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: _previewDocumentField(
                                        'Status',
                                        selectedPatient?.civilStatus ?? '',
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                _previewDocumentField(
                                  'Citizenship',
                                  'Not recorded',
                                ),
                                const SizedBox(height: 4),
                                _previewDocumentField(
                                  'Residing at',
                                  address.isEmpty ? 'Not recorded' : address,
                                ),
                                const SizedBox(height: 4),
                                _previewDocumentField(
                                  'Examined on',
                                  examDate == null
                                      ? 'Not recorded'
                                      : DateFormat(
                                          'MMMM d, yyyy',
                                        ).format(examDate),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'with the following findings and/or diagnosis:',
                                  style: TextStyle(
                                    color: paperText,
                                    fontSize: 8,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                _previewDocumentField(
                                  '',
                                  _findingsController.text.trim().isEmpty
                                      ? '[Specify findings]'
                                      : _findingsController.text.trim(),
                                  maxLines: 2,
                                ),
                                if (_restDaysController.text.trim().isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 5),
                                    child: Text(
                                      'Recommended rest: ${_restDaysController.text.trim()} day(s)',
                                      style: TextStyle(
                                        color: paperText,
                                        fontSize: 8,
                                      ),
                                    ),
                                  ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Text(
                                      'Issued at the request of',
                                      style: TextStyle(
                                        color: paperText,
                                        fontSize: 7,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: _previewDocumentField(
                                        '',
                                        _requesterController.text.trim().isEmpty
                                            ? 'Not recorded'
                                            : _requesterController.text.trim(),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'for',
                                      style: TextStyle(
                                        color: paperText,
                                        fontSize: 7,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                _previewDocumentField(
                                  '',
                                  _purposeController.text.trim().isEmpty
                                      ? '[Specify purpose]'
                                      : _purposeController.text.trim(),
                                  maxLines: 2,
                                ),
                                const SizedBox(height: 4),
                                _previewDocumentField(
                                  'Recommendations',
                                  _recommendationsController.text.trim().isEmpty
                                      ? '[Specify recommendations]'
                                      : _recommendationsController.text.trim(),
                                  maxLines: 2,
                                ),
                                const Spacer(),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: SizedBox(
                                    width: 170,
                                    child: Column(
                                      children: [
                                        const SizedBox(height: 12),
                                        Container(
                                          height: 1,
                                          color: Colors.grey.shade700,
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          signatoryName,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: paperText,
                                            fontSize: 8,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        Text(
                                          signatoryRole,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: paperText,
                                            fontSize: 7,
                                          ),
                                        ),
                                        if (licenseNumber?.isNotEmpty == true)
                                          Text(
                                            'License No. $licenseNumber',
                                            style: TextStyle(
                                              color: paperText,
                                              fontSize: 7,
                                            ),
                                          ),
                                        const SizedBox(height: 5),
                                        Text(
                                          'DRAFT - NOT VALID FOR OFFICIAL USE',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: Colors.red.shade800,
                                            fontSize: 7,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    _buildSealPlaceholder(66),
                                    _buildQrPlaceholder(66),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Align(
                                  alignment: Alignment.bottomLeft,
                                  child: Text(
                                    'NOT VALID WITHOUT AUTHORIZED SIGN-OFF',
                                    style: TextStyle(
                                      color: Colors.red.shade800,
                                      fontSize: 6,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (selectedPatient == null)
                        Center(
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            color: Colors.white.withValues(alpha: 0.92),
                            child: const Text(
                              'Select a patient to preview',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                      IgnorePointer(
                        child: Center(
                          child: Transform.rotate(
                            angle: -math.pi / 6,
                            child: Text(
                              'DRAFT - NOT VALID',
                              style: TextStyle(
                                color: Colors.red.withValues(alpha: 0.16),
                                fontSize: constraints.maxWidth * 0.09,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 2,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _previewDocumentField(String label, String value, {int maxLines = 1}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (label.isNotEmpty) ...[
          Text(
            '$label: ',
            style: const TextStyle(fontSize: 7, color: Color(0xFF202020)),
          ),
          const SizedBox(width: 3),
        ],
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: 15),
            padding: const EdgeInsets.only(bottom: 2),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Colors.black54)),
            ),
            child: Text(
              value,
              maxLines: maxLines,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 7, color: Color(0xFF202020)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPreviewRow(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 140,
          child: Text(
            label,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ),
        Expanded(
          child: Text(value, style: const TextStyle(fontSize: 11, height: 1.4)),
        ),
      ],
    );
  }

  Widget _buildArchiveTab(
    BuildContext context,
    bool isDark,
    AsyncValue<List<IssuedCertificate>> archiveAsync,
  ) {
    final query = _searchArchiveController.text.trim().toLowerCase();
    final currentUser = ref.watch(currentUserProvider);
    final canDelete = currentUser?.permissions.canDeletePatientRecords ?? false;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.cardSurface : Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? AppColors.borderSubtle : AppColors.lightBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _searchArchiveController,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 11,
              ),
              hintText:
                  'Search issued records by certificate ID, patient name, or purpose...',
              hintStyle: TextStyle(
                fontSize: 14,
                color: isDark
                    ? AppColors.textTertiary
                    : AppColors.lightTextMuted,
              ),
              prefixIcon: Icon(
                Icons.search_rounded,
                size: 18,
                color: isDark
                    ? AppColors.textTertiary
                    : AppColors.lightTextSecondary,
              ),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 40,
                minHeight: 40,
              ),
              suffixIcon: _searchArchiveController.text.isNotEmpty
                  ? IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.clear_rounded, size: 16),
                      onPressed: () {
                        _searchArchiveController.clear();
                        setState(() {});
                      },
                    )
                  : null,
              filled: true,
              fillColor: isDark ? AppColors.inputSurface : Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(
                  color: isDark
                      ? AppColors.borderSubtle
                      : AppColors.lightBorderActive,
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(
                  color: isDark
                      ? AppColors.borderSubtle
                      : AppColors.lightBorderActive,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(
                  color: AppColors.primaryEmerald,
                  width: 1.5,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: archiveAsync.when(
              skipLoadingOnReload: true,
              data: (records) {
                final filtered = records.where((rec) {
                  if (query.isEmpty) return true;
                  return rec.patientName.toLowerCase().contains(query) ||
                      rec.patientId.toLowerCase().contains(query) ||
                      rec.id.toLowerCase().contains(query) ||
                      (rec.purpose ?? '').toLowerCase().contains(query) ||
                      rec.issuedBy.toLowerCase().contains(query);
                }).toList();

                if (filtered.isEmpty) {
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 36,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? AppColors.inputSurface
                          : AppColors.lightAppBackground,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isDark
                            ? AppColors.borderSubtle
                            : AppColors.lightBorder,
                      ),
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.folder_open_outlined,
                            size: 32,
                            color: isDark
                                ? AppColors.textTertiary
                                : AppColors.lightTextMuted,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            query.isEmpty
                                ? 'No certificates have been issued yet'
                                : 'No certificates found matching "$query"',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? AppColors.textPrimary
                                  : AppColors.lightTextPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            query.isEmpty
                                ? 'Issued medical certificates and patient summaries will appear here.'
                                : 'Try clearing the search query to see all issued certificates.',
                            style: TextStyle(
                              fontSize: 13,
                              color: isDark
                                  ? AppColors.textSecondary
                                  : AppColors.lightTextSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return ListView.builder(
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final item = filtered[index];
                    final canRevoke =
                        item.verificationId != null &&
                        item.status.toLowerCase() != 'revoked' &&
                        currentUser?.isActive == true &&
                        (currentUser?.id == item.issuedByUserId ||
                            (currentUser?.isAdmin == true &&
                                currentUser?.clinicId == item.clinicId));

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark ? AppColors.inputSurface : Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isDark
                              ? AppColors.borderSubtle
                              : AppColors.lightBorder,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Header Row: Type Badge + Cert ID + Action Buttons
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? AppColors.inputSurface
                                      : AppColors.lightAppBackground,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: isDark
                                        ? AppColors.borderSubtle
                                        : AppColors.lightBorderActive,
                                  ),
                                ),
                                child: Text(
                                  item.certificateType,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: isDark
                                        ? AppColors.textSecondary
                                        : AppColors.lightTextSecondary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'ID: ${item.id}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontFamily: 'monospace',
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                  fontWeight: FontWeight.w500,
                                  color: isDark
                                      ? AppColors.textTertiary
                                      : AppColors.lightTextMuted,
                                ),
                              ),
                              const Spacer(),
                              // Actions
                              OutlinedButton.icon(
                                onPressed: () => _reissueArchivedCertificate(
                                  context,
                                  item,
                                  exportPdf: false,
                                ),
                                icon: const Icon(
                                  Icons.print_outlined,
                                  size: 14,
                                ),
                                label: const Text(
                                  'Print',
                                  style: TextStyle(fontSize: 13),
                                ),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  side: BorderSide(
                                    color: isDark
                                        ? AppColors.borderSubtle
                                        : AppColors.lightBorderActive,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              OutlinedButton.icon(
                                onPressed: () => _reissueArchivedCertificate(
                                  context,
                                  item,
                                  exportPdf: true,
                                ),
                                icon: const Icon(
                                  Icons.picture_as_pdf_outlined,
                                  size: 14,
                                ),
                                label: const Text(
                                  'Export PDF',
                                  style: TextStyle(fontSize: 13),
                                ),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  side: BorderSide(
                                    color: isDark
                                        ? AppColors.borderSubtle
                                        : AppColors.lightBorderActive,
                                  ),
                                ),
                              ),
                              if (canRevoke)
                                IconButton(
                                  tooltip: 'Revoke Verification',
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(
                                    Icons.gpp_bad_outlined,
                                    size: 18,
                                  ),
                                  color: Theme.of(context).colorScheme.error,
                                  onPressed: () =>
                                      _revokeCertificate(context, item),
                                ),
                              if (canDelete) ...[
                                const SizedBox(width: 4),
                                IconButton(
                                  tooltip: 'Move to Archive',
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 26,
                                    minHeight: 26,
                                  ),
                                  icon: const Icon(
                                    Icons.archive_outlined,
                                    size: 16,
                                    color: AppColors.primaryEmerald,
                                  ),
                                  onPressed: () =>
                                      _archiveCertificate(context, item),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 10),

                          // Patient Name & Details
                          Row(
                            children: [
                              Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? AppColors.cardSurface
                                      : AppColors.lightElevatedSurface,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: isDark
                                        ? AppColors.borderSubtle
                                        : AppColors.lightBorder,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  item.patientName.isNotEmpty
                                      ? item.patientName[0].toUpperCase()
                                      : 'P',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: isDark
                                        ? AppColors.textPrimary
                                        : AppColors.lightTextPrimary,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.patientName,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: isDark
                                            ? AppColors.textPrimary
                                            : AppColors.lightTextPrimary,
                                      ),
                                    ),
                                    if (item.patientId.isNotEmpty)
                                      Text(
                                        'Patient ID: ${item.patientId}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                          color: isDark
                                              ? AppColors.textTertiary
                                              : AppColors.lightTextMuted,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),

                          // Purpose Highlight
                          if (item.purpose != null &&
                              item.purpose!.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Purpose: ${item.purpose}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                color: isDark
                                    ? AppColors.textSecondary
                                    : AppColors.lightTextSecondary,
                              ),
                            ),
                          ],

                          // Metadata Footer: Issued By Doctor, License, 12h Timestamp
                          const SizedBox(height: 8),
                          Divider(
                            height: 1,
                            color: isDark
                                ? AppColors.borderSubtle
                                : AppColors.lightElevatedSurface,
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Icon(
                                Icons.person_outline,
                                size: 13,
                                color: isDark
                                    ? AppColors.textTertiary
                                    : AppColors.lightTextMuted,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                item.issuedBy.isNotEmpty
                                    ? item.issuedBy
                                    : 'Attending Officer',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: isDark
                                      ? AppColors.textSecondary
                                      : AppColors.lightTextSecondary,
                                ),
                              ),
                              if (item.licenseNumber != null &&
                                  item.licenseNumber!.isNotEmpty) ...[
                                Text(
                                  ' (PRC #${item.licenseNumber})',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                    color: isDark
                                        ? AppColors.textTertiary
                                        : AppColors.lightTextMuted,
                                  ),
                                ),
                              ],
                              const Spacer(),
                              Icon(
                                Icons.access_time,
                                size: 12,
                                color: isDark
                                    ? AppColors.textTertiary
                                    : AppColors.lightTextMuted,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                DateFormat(
                                  'MMM d, yyyy · h:mm a',
                                ).format(item.issuedAt),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                  color: isDark
                                      ? AppColors.textSecondary
                                      : AppColors.lightTextSecondary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => AppErrorState(
                title: 'Failed to load issued certificates',
                error: error,
                onRetry: () => ref.invalidate(issuedCertificatesProvider),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _archiveCertificate(
    BuildContext context,
    IssuedCertificate certificate,
  ) async {
    final userId = ref.read(currentUserProvider)?.id ?? 'system';
    final archived = await AppConfirmDialog.show(
      context,
      title: 'Move Certificate to Archive',
      message:
          'Move the certificate for ${certificate.patientName} to Archive? It can be restored later.',
      confirmLabel: 'Move to Archive',
      cancelLabel: 'Cancel',
      busyLabel: 'Archiving…',
      doneLabel: 'Archived',
      icon: Icons.archive_outlined,
      type: ConfirmDialogType.warning,
      action: () => ref
          .read(recordArchiveServiceProvider)
          .setCertificateArchived(
            certificate,
            archived: true,
            actorUserId: userId,
          ),
    );
    if (!archived) return;

    ref.invalidate(issuedCertificatesProvider);
    ref.invalidate(archivedCertificatesProvider);
    AppNotification.success(
      title: 'Certificate archived',
      message:
          '${certificate.certificateType} for ${certificate.patientName} can be restored from Archive.',
    );
  }

  Future<void> _revokeCertificate(
    BuildContext context,
    IssuedCertificate certificate,
  ) async {
    final verificationId = certificate.verificationId;
    if (verificationId == null) return;

    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'Revoke Certificate',
      message:
          'Revoke verification for certificate ${certificate.id}? Future scans will show it as revoked.',
      confirmLabel: 'Revoke Certificate',
      cancelLabel: 'Cancel',
      busyLabel: 'Revoking…',
      doneLabel: 'Revoked',
      icon: Icons.gpp_bad_outlined,
      type: ConfirmDialogType.danger,
      isDestructive: true,
      action: () => ref
          .read(certificateVerificationServiceProvider)
          .revoke(verificationId),
    );
    if (!confirmed) return;

    try {
      await ref
          .read(databaseProvider)
          .insertIssuedCertificate(certificate.copyWith(status: 'Revoked'));
    } catch (error) {
      ref.invalidate(issuedCertificatesProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Certificate was revoked on the server, but its local status could not be updated: $error',
            ),
          ),
        );
      }
      return;
    }

    ref.invalidate(issuedCertificatesProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Certificate ${certificate.id} was revoked.')),
      );
    }
  }

  Future<void> _retryCertificateArchive() async {
    final certificate = _certificateNeedingArchive;
    if (!mounted || certificate == null || _isGenerating) return;

    setState(() {
      _isGenerating = true;
      _archiveRetryError = null;
    });
    try {
      await ref.read(databaseProvider).insertIssuedCertificate(certificate);
      if (!mounted) return;
      setState(() {
        _certificateNeedingArchive = null;
        _archiveRetryError = null;
      });
      ScaffoldMessenger.of(context).hideCurrentMaterialBanner();
      ref.invalidate(issuedCertificatesProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Certificate ${certificate.id} is now saved locally. You can print or export it from the registry.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _archiveRetryError = error.toString());
      _showArchiveRetryBanner(context);
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }

  void _showArchiveRetryBanner(BuildContext context) {
    ScaffoldMessenger.of(context)
      ..hideCurrentMaterialBanner()
      ..showMaterialBanner(
        MaterialBanner(
          content: Text(
            'Certificate is issued but not archived locally: $_archiveRetryError',
          ),
          actions: [
            TextButton(
              onPressed: _retryCertificateArchive,
              child: const Text('Retry archive'),
            ),
          ],
        ),
      );
  }

  Future<void> _reissueArchivedCertificate(
    BuildContext context,
    IssuedCertificate item, {
    required bool exportPdf,
  }) async {
    try {
      final service = ref.read(certificateServiceProvider);
      final db = ref.read(databaseProvider);
      final clinicSettings = await ref.read(systemSettingsProvider.future);

      var patient = await db.getPatientById(item.patientId);
      patient ??= Patient(
        id: item.patientId,
        firstName: item.patientName,
        lastName: '',
        clinicId: item.clinicId,
      );

      final certType = item.certificateType.toLowerCase().contains('summary')
          ? CertificateType.patientSummary
          : CertificateType.medicalCertificate;

      final pdfBytes = await service.generateCertificate(
        type: certType,
        patient: patient,
        settings: clinicSettings,
        purpose: item.purpose,
        requesterName: item.requesterName,
        findings: item.findings,
        recommendations: item.recommendations,
        restDays: item.restDays,
        issuedBy: item.issuedBy,
        issuedByTitle: 'Attending Health Officer',
        licenseNumber: item.licenseNumber,
        certificateNumber: item.id,
        issuedAt: item.issuedAt,
        verificationUrl: item.verificationToken == null
            ? null
            : verificationUrlForToken(item.verificationToken!),
      );

      final filename = '${item.id}_${item.patientName}'.replaceAll(
        RegExp(r'[^A-Za-z0-9_-]'),
        '_',
      );

      if (exportPdf) {
        final path = await ref
            .read(fileExporterProvider)
            .saveBinaryFile(
              filename: '$filename.pdf',
              bytes: pdfBytes,
              dialogTitle: 'Export ${item.certificateType} as PDF',
            );
        if (path == null) return;
      } else {
        await service.printCertificate(pdfBytes, filename);
      }

      await ref
          .read(auditServiceProvider)
          .logAction(
            action: exportPdf ? AuditAction.export : AuditAction.print,
            entityType: AuditEntityTypes.certificate,
            entityId: item.id,
            details:
                '${exportPdf ? "Exported" : "Re-printed"} certificate ${item.id} for ${item.patientName}',
          );

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              exportPdf
                  ? 'Certificate ${item.id} exported as PDF.'
                  : 'Certificate ${item.id} sent to print.',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to process certificate: $e')),
        );
      }
    }
  }

  Future<void> _generate(
    BuildContext context,
    SystemSettings? settings,
    Patient selectedPatient, {
    required bool exportPdf,
  }) async {
    if (_selectedType == CertificateType.medicalCertificate &&
        (_purposeController.text.trim().isEmpty ||
            _findingsController.text.trim().isEmpty ||
            _recommendationsController.text.trim().isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please complete all required fields (Purpose, Clinical Findings, and Medical Recommendations).',
          ),
        ),
      );
      return;
    }
    if (_certificateNeedingArchive != null) return;
    setState(() => _isGenerating = true);
    var phase = 'certificate issuance';
    var certificateIssued = false;
    var recordArchived = false;
    try {
      final service = ref.read(certificateServiceProvider);
      final user = ref.read(currentUserProvider);
      final clinicSettings =
          settings ?? await ref.read(systemSettingsProvider.future);

      if (clinicSettings == null) {
        throw StateError('Clinic settings are unavailable.');
      }

      final restDays = int.tryParse(_restDaysController.text.trim());
      final purposeText = _purposeController.text.trim().isEmpty
          ? 'General Clearance'
          : _purposeController.text.trim();
      final findingsText = _findingsController.text.trim().isEmpty
          ? null
          : _findingsController.text.trim();
      final recommendationsText = _recommendationsController.text.trim().isEmpty
          ? null
          : _recommendationsController.text.trim();
      final issuerName = user?.fullName.isNotEmpty == true
          ? user!.fullName
          : 'Attending Health Officer';
      final issuedAt = DateTime.now();
      final isMedicalCertificate =
          _selectedType == CertificateType.medicalCertificate;
      final issuance = isMedicalCertificate
          ? await ref
                .read(certificateVerificationServiceProvider)
                .requestIssuance(
                  certificateType: _selectedType.displayName,
                  issueDate: issuedAt,
                )
          : null;
      final certId =
          issuance?.certificateNumber ??
          'CERT-${issuedAt.year}-${const Uuid().v4().substring(0, 6).toUpperCase()}';

      phase = 'PDF generation';
      final pdfBytes = await service.generateCertificate(
        type: _selectedType,
        patient: selectedPatient,
        settings: clinicSettings,
        purpose: purposeText,
        requesterName: _requesterController.text.trim().isEmpty
            ? null
            : _requesterController.text.trim(),
        findings: findingsText,
        recommendations: recommendationsText,
        restDays: restDays,
        issuedBy: issuerName,
        issuedByTitle: user?.roleDisplayName ?? 'Health Officer',
        licenseNumber: user?.licenseNumber,
        certificateNumber: certId,
        issuedAt: issuedAt,
        verificationUrl: issuance == null
            ? null
            : verificationUrlForToken(issuance.verificationToken),
      );

      if (issuance != null) {
        phase = 'server finalization';
        await ref
            .read(certificateVerificationServiceProvider)
            .finalizeIssuance(issuance.verificationId);
        certificateIssued = true;
      }

      final newRecord = IssuedCertificate(
        id: certId,
        patientId: selectedPatient.id,
        patientName: selectedPatient.fullName,
        certificateType: _selectedType.displayName,
        purpose: purposeText,
        requesterName: _requesterController.text.trim().isEmpty
            ? null
            : _requesterController.text.trim(),
        findings: findingsText,
        recommendations: recommendationsText,
        restDays: restDays,
        issuedAt: issuedAt,
        issuedBy: issuerName,
        licenseNumber: user?.licenseNumber,
        clinicId: selectedPatient.clinicId ?? user?.clinicId,
        verificationId: issuance?.verificationId,
        verificationToken: issuance?.verificationToken,
        issuedByUserId: issuance?.issuerUserId,
      );

      if (issuance != null) {
        phase = 'local archive';
        try {
          await ref.read(databaseProvider).insertIssuedCertificate(newRecord);
        } catch (error) {
          if (mounted && context.mounted) {
            setState(() {
              _certificateNeedingArchive = newRecord;
              _archiveRetryError = error.toString();
            });
            _showArchiveRetryBanner(context);
          }
          return;
        }
        recordArchived = true;
        ref.invalidate(issuedCertificatesProvider);
      }

      final filename = '${_selectedType.displayName}_${selectedPatient.id}'
          .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

      phase = exportPdf ? 'PDF export' : 'printing';
      if (exportPdf) {
        final path = await ref
            .read(fileExporterProvider)
            .saveBinaryFile(
              filename: '$filename.pdf',
              bytes: pdfBytes,
              dialogTitle: 'Export ${_selectedType.displayName} as PDF',
            );
        if (path == null) return;
      } else {
        await service.printCertificate(pdfBytes, filename);
      }

      if (issuance == null) {
        phase = 'local archive';
        await ref.read(databaseProvider).insertIssuedCertificate(newRecord);
        recordArchived = true;
        ref.invalidate(issuedCertificatesProvider);
      }

      phase = 'audit logging';
      await ref
          .read(auditServiceProvider)
          .logAction(
            action: exportPdf ? AuditAction.export : AuditAction.print,
            entityType: AuditEntityTypes.certificate,
            entityId: certId,
            details:
                'Issued ${_selectedType.displayName} ($certId) for ${selectedPatient.fullName}',
          );

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              exportPdf
                  ? '${_selectedType.displayName} ($certId) exported and recorded.'
                  : '${_selectedType.displayName} ($certId) sent to print and recorded.',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              certificateIssued && recordArchived
                  ? 'Certificate was issued and archived, but $phase failed: $e'
                  : 'Failed during $phase: $e',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }
}
