import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/certificate_verification.dart';
import '../providers/providers.dart';
import '../utils/context_extensions.dart';

class CertificateVerificationScreen extends ConsumerStatefulWidget {
  const CertificateVerificationScreen({super.key, required this.token});

  final String token;

  @override
  ConsumerState<CertificateVerificationScreen> createState() =>
      _CertificateVerificationScreenState();
}

class _CertificateVerificationScreenState
    extends ConsumerState<CertificateVerificationScreen> {
  static final _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$',
  );

  late Future<CertificateVerificationResult> _verification;

  @override
  void initState() {
    super.initState();
    _verification = _lookup();
  }

  Future<CertificateVerificationResult> _lookup() async {
    if (!_uuidPattern.hasMatch(widget.token)) {
      return const CertificateVerificationResult(
        status: CertificateVerificationStatus.notFound,
      );
    }
    return ref
        .read(certificateVerificationServiceProvider)
        .verify(widget.token);
  }

  void _retry() {
    setState(() {
      _verification = _lookup();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final foreground = isDark
        ? AppColors.textPrimary
        : AppColors.lightTextPrimary;

    return Scaffold(
      key: const ValueKey('certificate-verification-screen'),
      appBar: AppBar(
        title: const Text('Certificate verification'),
        centerTitle: false,
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontalPadding = constraints.maxWidth < 480 ? 16.0 : 28.0;
            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: horizontalPadding,
                vertical: 28,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'MedSentry',
                        style: TextStyle(
                          color: AppColors.accent(isDark),
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Check a certificate',
                        style: theme.textTheme.headlineMedium?.copyWith(
                          color: foreground,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'This page checks the current MedSentry verification record.',
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: isDark
                              ? AppColors.textSecondary
                              : AppColors.lightTextSecondary,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 24),
                      FutureBuilder<CertificateVerificationResult>(
                        future: _verification,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState !=
                                  ConnectionState.done &&
                              !snapshot.hasError) {
                            return _buildLoading(context);
                          }
                          if (snapshot.hasError) {
                            return _buildError(context);
                          }
                          final result = snapshot.data;
                          if (result == null) {
                            return _buildError(context);
                          }
                          return _buildResult(context, result);
                        },
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'A valid result confirms the registry entry is issued and not revoked. It is not a digital signature, independent license validation, or confirmation of the certificate’s medical contents.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: isDark
                              ? AppColors.textSecondary
                              : AppColors.lightTextSecondary,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildLoading(BuildContext context) {
    return _stateCard(
      context,
      icon: Icons.search_rounded,
      color: context.semanticColors.info,
      background: context.semanticColors.info.withValues(alpha: 0.10),
      title: 'Checking certificate…',
      description: 'Connecting to the MedSentry verification registry.',
      child: const Center(
        child: Padding(
          padding: EdgeInsets.only(top: 20),
          child: CircularProgressIndicator(),
        ),
      ),
    );
  }

  Widget _buildError(BuildContext context) {
    return _stateCard(
      context,
      icon: Icons.cloud_off_outlined,
      color: context.semanticColors.critical,
      background: context.semanticColors.criticalBg,
      title: 'Unable to verify certificate',
      description:
          'The verification service could not be reached. Please try again.',
      child: Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: _retry,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Retry verification'),
        ),
      ),
    );
  }

  Widget _buildResult(
    BuildContext context,
    CertificateVerificationResult result,
  ) {
    final semanticColors = context.semanticColors;
    final Color color;
    final Color background;
    final IconData icon;
    final String title;
    final String description;

    switch (result.status) {
      case CertificateVerificationStatus.valid:
        color = semanticColors.normal;
        background = semanticColors.normalBg;
        icon = Icons.verified_outlined;
        title = 'Valid';
        description =
            'This certificate is recorded as issued and has not been revoked.';
      case CertificateVerificationStatus.revoked:
        color = semanticColors.critical;
        background = semanticColors.criticalBg;
        icon = Icons.gpp_bad_outlined;
        title = 'Revoked';
        description =
            'This certificate’s verification has been revoked. Do not rely on it as current.';
      case CertificateVerificationStatus.pending:
        color = semanticColors.warning;
        background = semanticColors.warningBg;
        icon = Icons.hourglass_top_rounded;
        title = 'Pending';
        description =
            'The issuer has not completed this certificate’s issuance.';
      case CertificateVerificationStatus.notFound:
        color = semanticColors.neutral;
        background = semanticColors.neutralBg;
        icon = Icons.search_off_rounded;
        title = 'Not found';
        description =
            'No current verification record was found for this certificate.';
    }

    final showDetails =
        result.status == CertificateVerificationStatus.valid ||
        result.status == CertificateVerificationStatus.revoked;

    return _stateCard(
      context,
      icon: icon,
      color: color,
      background: background,
      title: title,
      description: description,
      child: showDetails ? _buildPublicDetails(context, result) : null,
    );
  }

  Widget _stateCard(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required Color background,
    required String title,
    required String description,
    Widget? child,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: isDark ? AppColors.cardSurface : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: background,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: color, size: 26),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: color,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        description,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: isDark
                              ? AppColors.textSecondary
                              : AppColors.lightTextSecondary,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (child != null) ...[const SizedBox(height: 24), child],
          ],
        ),
      ),
    );
  }

  Widget _buildPublicDetails(
    BuildContext context,
    CertificateVerificationResult result,
  ) {
    final details = <(String, String?)>[
      ('Certificate number', result.certificateNumber),
      ('Certificate type', result.certificateType),
      ('Issuing clinic', result.clinicName),
      ('Issue date', result.issueDate),
      ('Issuer', result.issuerName),
      ('License number', result.issuerLicense),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < details.length; index++) ...[
          if (index > 0) const Divider(height: 20),
          _PublicDetail(label: details[index].$1, value: details[index].$2),
        ],
      ],
    );
  }
}

class _PublicDetail extends StatelessWidget {
  const _PublicDetail({required this.label, required this.value});

  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: isDark
                ? AppColors.textSecondary
                : AppColors.lightTextSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        SelectableText(
          value ?? '',
          style: theme.textTheme.bodyLarge?.copyWith(
            color: isDark ? AppColors.textPrimary : AppColors.lightTextPrimary,
          ),
        ),
      ],
    );
  }
}
