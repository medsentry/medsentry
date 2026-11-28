class TermsSection {
  final String heading;
  final String body;

  const TermsSection({required this.heading, required this.body});
}

abstract final class TermsDocument {
  static const currentVersion = 'draft-2026-11-28-v1';
  static const title = 'Terms and Conditions';
  static const draftNotice = 'Draft for RHU review — not approved';

  static const sections = <TermsSection>[
    TermsSection(
      heading: 'Purpose and permitted use',
      body:
          'MedSentry is provided to authorized Rural Health Unit personnel for '
          'recording and reviewing health-facility information. The RHU must '
          'confirm which roles and tasks are permitted before adopting this draft.',
    ),
    TermsSection(
      heading: 'Account security',
      body:
          'Use only your assigned account. Protect your password, PIN, and '
          'device, and do not let another person sign in as you. Lock or sign '
          'out when the device is unattended. Report a suspected account '
          'compromise to [RHU administrator/contact].',
    ),
    TermsSection(
      heading: 'Patient information',
      body:
          'Access only the records needed for your assigned duties. Do not '
          'copy or disclose patient information except through RHU-approved '
          'processes and for authorized purposes. The RHU must approve final '
          'privacy, disclosure, retention, and patient-rights wording.',
    ),
    TermsSection(
      heading: 'Offline data',
      body:
          'MedSentry may keep encrypted records on a device and synchronize '
          'them when a network connection is available. Keep the device '
          'physically secure. The RHU must approve who may use offline devices '
          'and the applicable backup and retention procedures.',
    ),
    TermsSection(
      heading: 'Accuracy and clinical use',
      body:
          'Check patient identity and record entries before relying on them. '
          'MedSentry is a recordkeeping aid and does not replace professional '
          'judgment or RHU-approved clinical procedures.',
    ),
    TermsSection(
      heading: 'Monitoring and reporting',
      body:
          'Some account activity and changes may be logged for system '
          'security and accountability. Report suspected device loss, '
          'information disclosure, or incorrect records to [RHU contact].',
    ),
    TermsSection(
      heading: 'Approval status',
      body:
          'This text is a review draft, not an approved policy or legal advice. '
          'The partner RHU must approve the final terms, privacy notice, '
          'contacts, and retention rules before production use.',
    ),
  ];
}
