import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/config/supabase_config.dart';
import 'core/constants/app_constants.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_mode_provider.dart';
import 'routing/app_router.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Chỉ khởi tạo Supabase khi đã có URL/key (truyền qua --dart-define,
  // xem run_web.bat). Nếu chưa cấu hình, app vẫn chạy được để xem UI,
  // nhưng router sẽ không ép đăng nhập và các màn hình gọi dữ liệu thật
  // sẽ chưa hoạt động (xem app_router.dart).
  if (SupabaseConfig.isConfigured) {
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.anonKey,
    );
  }

  SharedPreferences? preferences;
  try {
    preferences = await SharedPreferences.getInstance();
  } catch (_) {
    // The theme remains usable when browser storage is unavailable.
  }
  runApp(ProviderScope(
    overrides: [themePreferencesProvider.overrideWithValue(preferences)],
    child: const NhaTroApp(),
  ));
}

class NhaTroApp extends ConsumerWidget {
  const NhaTroApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.arcticLight,
      darkTheme: AppTheme.arctic,
      themeMode: ref.watch(themeModeProvider),
      themeAnimationDuration:
          (MediaQuery.maybeOf(context)?.disableAnimations ?? false)
              ? Duration.zero
              : const Duration(milliseconds: 200),
      routerConfig: router,
    );
  }
}
