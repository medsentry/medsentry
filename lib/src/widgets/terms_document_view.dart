import 'package:flutter/material.dart';

import '../services/terms_document.dart';

class TermsDocumentView extends StatelessWidget {
  const TermsDocumentView({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.tertiaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              TermsDocument.draftNotice,
              style: theme.textTheme.titleSmall?.copyWith(
                color: colors.onTertiaryContainer,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(TermsDocument.title, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(
            'Version ${TermsDocument.currentVersion}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          for (final section in TermsDocument.sections) ...[
            Text(section.heading, style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(section.body, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }
}
