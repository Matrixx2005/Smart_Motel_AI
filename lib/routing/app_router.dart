import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/config/supabase_config.dart';
import '../features/auth/presentation/login_page.dart';
import '../features/auth/presentation/tenant_login_page.dart';
import '../features/chat/presentation/chat_page.dart';
import '../features/auth/presentation/register_page.dart';
import '../features/auth/presentation/reset_password_page.dart';
import '../features/billing/presentation/billing_page.dart';
import '../features/cash_ledger/presentation/cash_ledger_page.dart';
import '../features/dashboard/presentation/dashboard_page.dart';
import '../features/expenses/presentation/expenses_page.dart';
import '../features/maintenance/presentation/maintenance_page.dart';
import '../features/members/presentation/members_page.dart';
import '../features/properties/presentation/onboarding_page.dart';
import '../features/properties/presentation/properties_page.dart';
import '../features/reports/presentation/reports_page.dart';
import '../features/rooms/presentation/rooms_page.dart';
import '../features/rooms/presentation/room_detail_page.dart';
import '../features/services/presentation/services_page.dart';
import '../features/tenant_portal/presentation/tenant_portal_page.dart';
import '../features/tenant_requests/presentation/tenant_requests_page.dart';
import '../features/tenants/presentation/tenants_page.dart';
import '../shared/widgets/app_shell.dart';
import 'go_router_refresh_stream.dart';

/// Provider cho GoRouter. Dùng provider (thay vì biến toàn cục) để
/// router có thể tự dispose `refreshListenable` đúng lúc, và để sau
/// này có thể mock/test dễ hơn.
///
/// AUTH GUARD: `redirect` kiểm tra `Supabase.instance.client.auth.currentSession`
/// mỗi khi route đổi HOẶC khi `refreshListenable` báo có thay đổi (tức
/// là mỗi khi trạng thái đăng nhập đổi — xem `go_router_refresh_stream.dart`).
///   - Chưa đăng nhập mà vào trang cần đăng nhập -> đẩy về /login.
///   - Đã đăng nhập mà vào /login hoặc /register -> đẩy sang /dashboard.
/// Nếu Supabase CHƯA được cấu hình (`SupabaseConfig.isConfigured == false`,
/// tức là chạy `flutter run` không kèm --dart-define), router KHÔNG ép
/// đăng nhập — cho phép xem UI tĩnh của các trang mà không cần backend.
final appRouterProvider = Provider<GoRouter>((ref) {
  final isConfigured = SupabaseConfig.isConfigured;

  bool recoveringPassword = Uri.base.toString().contains('type=recovery');
  GoRouterRefreshStream? refreshStream;
  if (isConfigured) {
    refreshStream = GoRouterRefreshStream(
      Supabase.instance.client.auth.onAuthStateChange.map((event) {
        if (event.event == AuthChangeEvent.passwordRecovery) {
          recoveringPassword = true;
        }
        if (event.event == AuthChangeEvent.signedOut) {
          recoveringPassword = false;
        }
        return event;
      }),
    );
    ref.onDispose(refreshStream.dispose);
  }

  return GoRouter(
    initialLocation: '/login',
    refreshListenable: refreshStream,
    redirect: (context, state) {
      if (!isConfigured) return null;

      final isLoggedIn = Supabase.instance.client.auth.currentSession != null;
      final location = state.matchedLocation;
      final isTenant = Supabase.instance.client.auth.currentUser
              ?.appMetadata['tenant_account'] ==
          true;
      final isAuthRoute = location == '/login' ||
          location == '/register' ||
          location == '/tenant-login';
      final isPortal = location == '/tra-cuu';
      if (isLoggedIn && recoveringPassword && location != '/reset-password') {
        return '/reset-password';
      }
      if (location == '/reset-password') return null;
      if (!isLoggedIn && !isAuthRoute) {
        return isPortal ? '/tenant-login' : '/login';
      }
      if (isLoggedIn && isTenant && !isPortal) return '/tra-cuu';
      if (isLoggedIn && isAuthRoute) return '/dashboard';
      return null;
    },
    routes: [
      GoRoute(
          path: '/reset-password',
          builder: (context, state) => const ResetPasswordPage()),
      GoRoute(
          path: '/tenant-login',
          builder: (context, state) => const TenantLoginPage()),
      GoRoute(path: '/login', builder: (context, state) => const LoginPage()),
      GoRoute(
        path: '/register',
        builder: (context, state) => const RegisterPage(),
      ),
      GoRoute(
        path: '/tra-cuu',
        builder: (context, state) => const TenantPortalPage(),
      ),
      // Ngoài ShellRoute (không có sidebar) vì lúc này người dùng chưa
      // có nhà trọ nào — các mục menu (phòng, hóa đơn...) chưa có ý
      // nghĩa gì để bấm vào.
      GoRoute(
        path: '/onboarding',
        builder: (context, state) => const OnboardingPage(),
      ),
      ShellRoute(
        builder: (context, state, child) {
          return AppShell(currentPath: state.uri.path, child: child);
        },
        routes: [
          GoRoute(
            path: '/dashboard',
            builder: (context, state) => const DashboardPage(),
          ),
          GoRoute(
            path: '/rooms',
            builder: (context, state) =>
                RoomsPage(initialRoomId: state.uri.queryParameters['room']),
            routes: [
              GoRoute(
                path: ':id',
                builder: (context, state) =>
                    RoomDetailPage(roomId: state.pathParameters['id']!),
              ),
            ],
          ),
          GoRoute(
            path: '/tenants',
            builder: (context, state) => TenantsPage(
              key: ValueKey(state.uri.queryParameters['tab']),
              initialTab:
                  state.uri.queryParameters['tab'] == 'contracts' ? 1 : 0,
            ),
          ),
          GoRoute(
            path: '/billing',
            builder: (context, state) => const BillingPage(),
          ),
          GoRoute(
            path: '/services',
            builder: (context, state) => const ServicesPage(),
          ),
          GoRoute(
            path: '/expenses',
            builder: (context, state) => const ExpensesPage(),
          ),
          GoRoute(
            path: '/cash-ledger',
            builder: (context, state) => const CashLedgerPage(),
          ),
          GoRoute(
            path: '/reports',
            builder: (context, state) => const ReportsPage(),
          ),
          GoRoute(
            path: '/members',
            builder: (context, state) => const MembersPage(),
          ),
          GoRoute(
            path: '/maintenance',
            builder: (context, state) => const MaintenancePage(),
          ),
          GoRoute(
            path: '/properties',
            builder: (context, state) => const PropertiesPage(),
          ),
          GoRoute(
            path: '/messages',
            builder: (context, state) => const ChatPage(),
          ),
          GoRoute(
            path: '/tenant-requests',
            builder: (context, state) => const TenantRequestsPage(),
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      body: Center(child: Text('Không tìm thấy trang: ${state.uri.path}')),
    ),
  );
});
