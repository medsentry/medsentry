import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/user.dart';
import '../providers/providers.dart';
import '../services/terms_document.dart';
import '../widgets/terms_document_view.dart';

class TermsAcceptanceScreen extends ConsumerStatefulWidget {
  final String? continueTo;

  const TermsAcceptanceScreen({super.key, this.continueTo});

  @override
  ConsumerState<TermsAcceptanceScreen> createState() =>
      _TermsAcceptanceScreenState();
}

class _TermsAcceptanceScreenState extends ConsumerState<TermsAcceptanceScreen> {
  bool _isChecking = true;
  bool _isSaving = false;
  bool _isChecked = false;
  bool _retrySave = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_checkAcceptance());
  }

  Future<void> _checkAcceptance() async {
    final user = ref.read(currentUserProvider);
    if (user == null) {
      if (mounted) context.go('/login');
      return;
    }

    setState(() {
      _isChecking = true;
      _error = null;
      _retrySave = false;
    });
    try {
      final accepted = await ref
          .read(termsAcceptanceServiceProvider)
          .hasAcceptedCurrent(user.id);
      if (!mounted) return;
      if (accepted) {
        context.go(_destination(user));
        return;
      }
      setState(() => _isChecking = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isChecking = false;
        _error =
            'Unable to verify your Terms and Conditions acceptance. '
            'Please retry. Details: $error';
      });
    }
  }

  Future<void> _acceptTerms() async {
    final user = ref.read(currentUserProvider);
    if (user == null || !_isChecked || _isSaving || _isChecking) return;

    setState(() {
      _isSaving = true;
      _error = null;
      _retrySave = false;
    });
    try {
      await ref.read(termsAcceptanceServiceProvider).recordAcceptance(user.id);
      if (mounted) context.go(_destination(user));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error =
            'Unable to save local acceptance. Please retry. Details: $error';
        _retrySave = true;
      });
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _declineTerms() async {
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).logout();
      if (!mounted) return;
      ref.read(currentUserProvider.notifier).state = null;
      context.go('/login');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'Unable to sign out. Please retry. Details: $error';
      });
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  String _destination(User user) {
    final destination = Uri.tryParse(widget.continueTo ?? '');
    if (destination == null ||
        destination.hasScheme ||
        destination.hasAuthority ||
        !destination.path.startsWith('/') ||
        destination.path == '/terms' ||
        destination.path.startsWith('/login')) {
      return user.homePath;
    }
    return destination.toString();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);

    return Scaffold(
      key: const ValueKey('terms-acceptance-screen'),
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text(TermsDocument.title),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Expanded(
                    child: Card(
                      child: const Padding(
                        padding: EdgeInsets.all(20),
                        child: TermsDocumentView(),
                      ),
                    ),
                  ),
                  if (_isChecking) ...[
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        _error!,
                        key: const ValueKey('terms-acceptance-error'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                    if (!_retrySave)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: _isChecking || _isSaving
                              ? null
                              : _checkAcceptance,
                          child: const Text('Retry'),
                        ),
                      ),
                  ],
                  CheckboxListTile(
                    key: const ValueKey('terms-acceptance-checkbox'),
                    value: _isChecked,
                    onChanged: _isChecking || _isSaving || user == null
                        ? null
                        : (value) => setState(() {
                            _isChecked = value == true;
                            _error = null;
                          }),
                    title: const Text(
                      'I have read and accept the Terms and Conditions',
                    ),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: _isSaving ? null : _declineTerms,
                        child: const Text('Decline and Sign Out'),
                      ),
                      const SizedBox(width: 12),
                      FilledButton(
                        onPressed: !_isChecked || _isChecking || _isSaving
                            ? null
                            : _acceptTerms,
                        child: Text(
                          _isSaving
                              ? 'Saving…'
                              : _retrySave
                              ? 'Retry'
                              : 'Accept and Continue',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
