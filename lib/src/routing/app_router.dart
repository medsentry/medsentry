import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../screens/login_screen.dart';
import '../screens/password_recovery_screen.dart';
import '../screens/patient_detail_screen.dart';
import '../screens/dashboard_screen.dart';
import '../screens/patients_screen.dart';
import '../screens/documents_screen.dart';
import '../screens/reports_screen.dart';
import '../screens/staff_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/profile_screen.dart';
import '../screens/audit_logs_screen.dart';
import '../screens/archive_screen.dart';
import '../screens/certificates_screen.dart';
import '../screens/sync_screen.dart';
import '../screens/rhu_management_screen.dart';
import '../screens/facility_detail_screen.dart';
import '../screens/terms_acceptance_screen.dart';
import '../screens/certificate_verification_screen.dart';
import '../widgets/app_shell.dart';
import '../providers/providers.dart';
import '../models/user.dart';
import '../navigation/navigation_memory.dart';

bool _canAccessRoute(User user, String path) {
  if (path == '/profile') return true;
  if (path == '/dashboard') return true;
  if (path.startsWith('/rhus')) return user.isSuperAdmin;
  if (path.startsWith('/settings')) return user.canAccessSettings;
  if (path.startsWith('/staff')) return user.canManageStaffAccounts;
  if (path.startsWith('/audit-logs')) return user.canViewAuditLogs;
  if (path.startsWith('/archive')) return user.canManageArchive;
  if (path.startsWith('/sync')) return user.canSyncRecords;
  if (path.startsWith('/certificates')) return user.canGenerateCertificates;
  if (path.startsWith('/reports')) return user.canGenerateReports;
  if (path.startsWith('/documents')) return user.canManageDocuments;
  if (path.startsWith('/patients')) return user.canAccessPatientRecords;
  return true;
}

String? _permittedLocation(User user, String? location) {
  if (location == null || location.isEmpty) return null;
  final uri = Uri.tryParse(location);
  if (uri == null ||
      uri.hasScheme ||
      uri.hasAuthority ||
      !uri.path.startsWith('/') ||
      uri.path == '/terms' ||
      uri.path.startsWith('/login') ||
      !_canAccessRoute(user, uri.path)) {
    return null;
  }
  return uri.toString();
}

String? _intendedLocation(User user, GoRouterState state) {
  if (state.uri.path == '/login') {
    final redirect = _permittedLocation(
      user,
      state.uri.queryParameters['redirect'],
    );
    if (redirect != null) return redirect;
  }

  if (state.uri.path == '/' || state.uri.path == '/login') {
    return _permittedLocation(
      user,
      NavigationMemory.instance.lastLocation(user.id),
    );
  }

  if (state.uri.path == '/terms') {
    return _permittedLocation(user, state.uri.queryParameters['continue']);
  }

  return _permittedLocation(user, state.uri.toString());
}

String _termsLocation(User user, GoRouterState state) {
  final intended = _intendedLocation(user, state);
  if (intended == null) return '/terms';
  return Uri(
    path: '/terms',
    queryParameters: {'continue': intended},
  ).toString();
}

class _RouterRefreshListenable extends ChangeNotifier {
  void trigger() => notifyListeners();
}

Page<void> _noTransitionPage({
  required GoRouterState state,
  required Widget child,
}) {
  return NoTransitionPage<void>(key: state.pageKey, child: child);
}

String appInitialLocationForUri(Uri uri, {required bool isWeb}) {
  if (!isWeb) return '/login';

  if (uri.path == '/verify') {
    return '${uri.path}'
        '${uri.hasQuery ? '?${uri.query}' : ''}'
        '${uri.hasFragment ? '#${uri.fragment}' : ''}';
  }

  final path = uri.path.replaceFirst(RegExp(r'/+$'), '');
  if (path != '/reset-password') return '/login';

  final recoveryUri = uri.replace(path: path);
  return '${recoveryUri.path}'
      '${recoveryUri.hasQuery ? '?${recoveryUri.query}' : ''}'
      '${recoveryUri.hasFragment ? '#${recoveryUri.fragment}' : ''}';
}

// Router provider
final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshListenable = _RouterRefreshListenable();
  ref.listen<User?>(currentUserProvider, (previous, next) {
    if (previous?.id == next?.id &&
        previous?.role == next?.role &&
        previous?.isActive == next?.isActive) {
      return;
    }
    refreshListenable.trigger();
  });
  ref.listen(systemSettingsProvider, (previous, next) {
    final prev = previous?.valueOrNull;
    final curr = next.valueOrNull;
    if (prev != null && curr != null) {
      if (prev.certificatesModuleEnabled == curr.certificatesModuleEnabled &&
          prev.syncModuleEnabled == curr.syncModuleEnabled) {
        return;
      }
    }
    refreshListenable.trigger();
  });
  ref.onDispose(refreshListenable.dispose);

  final initialLocation = appInitialLocationForUri(Uri.base, isWeb: kIsWeb);
  final isPasswordRecoveryLocation = initialLocation.startsWith(
    '/reset-password',
  );

  final router = GoRouter(
    initialLocation: initialLocation,
    overridePlatformDefaultLocation: isPasswordRecoveryLocation,
    refreshListenable: refreshListenable,
    redirect: (context, state) async {
      try {
        if (state.uri.path == '/reset-password' ||
            state.uri.path == '/verify') {
          return null;
        }

        var currentUser = ref.read(currentUserProvider);
        final isLoginRoute = state.uri.path == '/login';

        if (currentUser == null) {
          currentUser = await ref
              .read(authRepositoryProvider)
              .getCurrentUser()
              .timeout(const Duration(seconds: 8));
          if (currentUser != null) {
            ref.read(currentUserProvider.notifier).state = currentUser;
          }
        }

        if (currentUser != null && !currentUser.isActive) {
          await ref.read(authRepositoryProvider).logout();
          ref.read(currentUserProvider.notifier).state = null;
          currentUser = null;
        }

        if (currentUser != null) {
          final bool accepted;
          try {
            accepted = await ref
                .read(termsAcceptanceServiceProvider)
                .hasAcceptedCurrent(currentUser.id);
          } catch (error, stackTrace) {
            debugPrint(
              'Terms acceptance status could not be verified: '
              '$error\n$stackTrace',
            );
            return state.uri.path == '/terms'
                ? null
                : _termsLocation(currentUser, state);
          }

          if (!accepted) {
            return state.uri.path == '/terms'
                ? null
                : _termsLocation(currentUser, state);
          }
          if (state.uri.path == '/terms') {
            return _intendedLocation(currentUser, state) ??
                currentUser.homePath;
          }
        }

        if (currentUser == null && !isLoginRoute) {
          final fullTarget = state.uri.toString();
          if (fullTarget.isNotEmpty &&
              fullTarget != '/' &&
              fullTarget != '/login') {
            return '/login?redirect=${Uri.encodeComponent(fullTarget)}';
          }
          return '/login';
        }

        if (currentUser != null && (isLoginRoute || state.uri.path == '/')) {
          final redirectParam = state.uri.queryParameters['redirect'];
          if (redirectParam != null &&
              redirectParam.isNotEmpty &&
              redirectParam.startsWith('/') &&
              !redirectParam.startsWith('/login')) {
            final target = Uri.decodeComponent(redirectParam);
            if (_canAccessRoute(currentUser, target)) {
              return target;
            }
          }
          // After a restart or sign-in, reopen the screen (and tab) this
          // account last used, when it is still allowed. The module check
          // below runs again on that location.
          final remembered = NavigationMemory.instance.lastLocation(
            currentUser.id,
          );
          if (remembered != null &&
              _canAccessRoute(currentUser, Uri.parse(remembered).path)) {
            return remembered;
          }
          return currentUser.homePath;
        }

        if (currentUser != null && !isLoginRoute) {
          final targetPath = state.uri.path;
          final requiresModuleSettings =
              targetPath.startsWith('/certificates') ||
              targetPath.startsWith('/sync');
          var moduleAccessAllowed = true;
          if (requiresModuleSettings) {
            final settings = await ref
                .read(systemSettingsProvider.future)
                .timeout(const Duration(seconds: 5));
            moduleAccessAllowed =
                !((targetPath.startsWith('/certificates') &&
                        !settings.certificatesModuleEnabled) ||
                    (targetPath.startsWith('/sync') &&
                        !settings.syncModuleEnabled));
          }

          if (!moduleAccessAllowed ||
              !_canAccessRoute(currentUser, targetPath)) {
            return currentUser.homePath;
          }
        }

        return null;
      } catch (e, st) {
        debugPrint('AppRouter redirect error: $e\n$st');
        final currentUser = ref.read(currentUserProvider);
        if (currentUser != null && state.uri.path == currentUser.homePath) {
          return null;
        }
        if (currentUser != null) return currentUser.homePath;
        return state.uri.path == '/login' ? null : '/login';
      }
    },
    routes: [
      GoRoute(
        path: '/',
        redirect: (context, state) =>
            ref.read(currentUserProvider)?.homePath ?? '/login',
      ),
      GoRoute(path: '/queue', redirect: (context, state) => '/patients'),
      GoRoute(
        path: '/queue/:id/soap',
        redirect: (context, state) => '/patients/${state.pathParameters['id']}',
      ),
      GoRoute(
        path: '/login',
        name: 'login',
        builder: (context, state) =>
            LoginScreen(locked: state.uri.queryParameters['locked'] == '1'),
      ),
      GoRoute(
        path: '/reset-password',
        name: 'reset-password',
        builder: (context, state) => const PasswordRecoveryScreen(),
      ),
      GoRoute(
        path: '/terms',
        name: 'terms',
        builder: (context, state) => TermsAcceptanceScreen(
          continueTo: state.uri.queryParameters['continue'],
        ),
      ),
      GoRoute(
        path: '/verify',
        name: 'certificate-verification',
        builder: (context, state) {
          final tokens = state.uri.queryParametersAll['token'];
          return CertificateVerificationScreen(
            token: tokens?.length == 1 ? tokens!.single : '',
          );
        },
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return AppShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/dashboard',
                name: 'dashboard',
                pageBuilder: (context, state) => _noTransitionPage(
                  state: state,
                  child: const DashboardScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/patients',
                name: 'patients',
                pageBuilder: (context, state) => _noTransitionPage(
                  state: state,
                  child: PatientsScreen(
                    openAddPatient:
                        state.uri.queryParameters['action'] == 'add-patient',
                    initialSearch: state.uri.queryParameters['search'],
                  ),
                ),
                routes: [
                  GoRoute(
                    path: ':id',
                    name: 'patient_detail',
                    builder: (context, state) {
                      final patientId = state.pathParameters['id']!;
                      return PatientDetailScreen(patientId: patientId);
                    },
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/documents',
                name: 'documents',
                pageBuilder: (context, state) => _noTransitionPage(
                  state: state,
                  child: const DocumentsScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/certificates',
                name: 'certificates',
                pageBuilder: (context, state) => _noTransitionPage(
                  state: state,
                  child: const CertificatesScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/reports',
                name: 'reports',
                pageBuilder: (context, state) => _noTransitionPage(
                  state: state,
                  child: const ReportsScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/audit-logs',
                name: 'audit_logs',
                pageBuilder: (context, state) => _noTransitionPage(
                  state: state,
                  child: const AuditLogsScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/archive',
                name: 'archive',
                pageBuilder: (context, state) => _noTransitionPage(
                  state: state,
                  child: const ArchiveScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/sync',
                name: 'sync',
                pageBuilder: (context, state) =>
                    _noTransitionPage(state: state, child: const SyncScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/staff',
                name: 'staff',
                pageBuilder: (context, state) =>
                    _noTransitionPage(state: state, child: const StaffScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/settings',
                name: 'settings',
                pageBuilder: (context, state) => _noTransitionPage(
                  state: state,
                  child: const SettingsScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/profile',
                name: 'profile',
                pageBuilder: (context, state) => _noTransitionPage(
                  state: state,
                  child: const ProfileScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/rhus',
                name: 'rhus',
                pageBuilder: (context, state) => _noTransitionPage(
                  state: state,
                  child: const RhuManagementScreen(),
                ),
                routes: [
                  // Covered by the /rhus guard: Super Admin only.
                  GoRoute(
                    path: ':id',
                    name: 'facility_detail',
                    builder: (context, state) => FacilityDetailScreen(
                      clinicId: state.pathParameters['id']!,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      backgroundColor: AppColors.appBackground,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: const Color(0xFFF87171).withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.error_outline_rounded,
                  size: 36,
                  color: Color(0xFFF87171),
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Page Not Found or Navigation Error',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFF3F4F6),
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                state.error?.toString() ??
                    'The requested page could not be located.',
                style: const TextStyle(fontSize: 15, color: Color(0xFF9CA3AF)),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () {
                  final user = ref.read(currentUserProvider);
                  context.go(user?.homePath ?? '/login');
                },
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF34D399),
                  foregroundColor: AppColors.appBackground,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.home_outlined, size: 18),
                label: const Text(
                  'Return to Application',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  // Record each screen the signed-in person opens, tab included, so the
  // next start can return to it.
  void rememberLocation() {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    NavigationMemory.instance.rememberLocation(
      user.id,
      router.routerDelegate.currentConfiguration.uri,
    );
  }

  router.routerDelegate.addListener(rememberLocation);
  ref.onDispose(() => router.routerDelegate.removeListener(rememberLocation));
  return router;
});
