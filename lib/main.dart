import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:moean/core/di/injections.dart';
import 'package:moean/core/network/local/cache_helper.dart';
import 'package:moean/core/network/local/secure_storage_helper.dart';
import 'package:moean/core/models/user_model.dart';
import 'package:moean/core/network/remote/api_service.dart';
import 'package:moean/core/services/madrasati_session_service.dart';
import 'package:moean/core/theme/theme.dart';
import 'package:moean/core/utils/constants/routes.dart';
import 'package:moean/core/utils/constants/constants.dart';
import 'package:moean/core/utils/cubit/theme/theme_cubit.dart';
import 'package:moean/core/utils/cubit/theme/theme_state.dart';
import 'package:moean/core/widgets/app_update_gate.dart';
import 'package:moean/core/widgets/session_monitor_wrapper.dart';
import 'package:moean/core/widgets/email_block_monitor_wrapper.dart';
import 'dart:developer' as developer;
import 'package:moean/core/services/referral_service.dart';
import 'package:moean/core/widgets/web_checkout_gate.dart';

final RouteObserver<ModalRoute> routeObserver = RouteObserver<ModalRoute>();
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );

  await initInjections();

  // Initialize ReferralService safely in the background
  // We do not await it tightly so it doesn't block startup
  ReferralService.init().catchError((e) {
    developer.log('ReferralService init error: $e');
  });

  final bool isDark = CacheHelper.getData(key: 'isDark') ?? false;
  final bool isArabic = CacheHelper.getData(key: 'isArabicLang') ?? true;

  developer.log('Main: Loading translations...');
  final String translation = await rootBundle.loadString(
    'assets/translations/${isArabic ? 'ar' : 'en'}.json',
  );
  developer.log('Main: Translations loaded');

  // ── Restore token from secure storage ──────────────────────────
  final secureStorage = sl<SecureStorageHelper>();
  final String? savedToken = await secureStorage.getToken();

  String initialRoute = Routes.login;

  if (savedToken != null && savedToken.isNotEmpty) {
    // Token found – verify it is still valid via /auth/me
    token = savedToken;
    developer.log('Main: Token found, verifying via /auth/me...');

    // Bounded on purpose. Dio allows 30s to connect and 60s to receive, and
    // runApp() is behind this call — so a slow or unreachable network left the
    // launch icon on screen for up to a minute and a half with nothing moving.
    // A stuck splash is indistinguishable from a broken app.
    Either<String, UserModel>? meResult;
    try {
      meResult = await ApiService.getMe().timeout(const Duration(seconds: 8));
    } on TimeoutException {
      // The token is kept rather than cleared: an unanswered request says
      // nothing about whether it is still valid, and signing a teacher out
      // because their connection was slow is the worse failure. A genuinely
      // expired token is caught by the next request the app makes.
      developer.log('Main: /auth/me timed out, continuing with saved token');
    }

    if (meResult == null) {
      initialRoute = Routes.home;
    } else {
      meResult.fold(
        (error) {
          // 401 or network error – clear token
          developer.log('Main: Token invalid ($error), clearing...');
          token = null;
          secureStorage.deleteToken();
          initialRoute = Routes.home; // start at home
        },
        (user) {
          developer.log('Main: Token valid, user=${user.name}');
          if (user.email == 'admin@moeen.com' ||
              user.email == 'admin@moeen.sa') {
            initialRoute = Routes.adminTeachers;
          } else {
            initialRoute = Routes.home; // start at home
          }
          sl<MadrasatiSessionService>().notifySessionActive();
        },
      );
    }
  } else {
    developer.log('Main: No token found, going to home');
    initialRoute = Routes.home;
  }

  runApp(
    MyApp(
      isDark: isDark,
      isArabic: isArabic,
      translation: translation,
      initialRoute: initialRoute,
    ),
  );
}

class MyApp extends StatelessWidget {
  final bool isDark;
  final bool isArabic;
  final String translation;
  final String initialRoute;

  const MyApp({
    super.key,
    required this.isDark,
    required this.isArabic,
    required this.translation,
    required this.initialRoute,
  });

  @override
  Widget build(BuildContext context) {
    final themeCubit = sl<ThemeCubit>();
    themeCubit
      ..init(isDark: isDark)
      ..initializeLanguage(isArabic: isArabic, translations: translation);

    return MultiBlocProvider(
      providers: [BlocProvider(create: (context) => themeCubit)],
      child: BlocBuilder<ThemeCubit, ThemeState>(
        builder: (context, state) {
          final themeCubit = context.read<ThemeCubit>();

          return MaterialApp(
            navigatorKey: navigatorKey,
            debugShowCheckedModeBanner: false,
            routes: Routes.routes,
            onGenerateRoute: Routes.onGenerateRoute,
            initialRoute: initialRoute,
            theme: ThemesManager.lightTheme,
            darkTheme: ThemesManager.darkTheme,
            locale: themeCubit.isArabicLang
                ? const Locale('ar')
                : const Locale('en'),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            themeMode: themeCubit.isDarkMode ? ThemeMode.dark : ThemeMode.light,
            builder: (context, child) {
              return Directionality(
                textDirection: themeCubit.isArabicLang
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                // SessionMonitorWrapper listens to session expiry globally;
                // EmailBlockMonitorWrapper surfaces paused-trial email refusals;
                // AppUpdateGate prompts once per launch when a newer build
                // is on the store; WebCheckoutGate catches the return from the
                // website's checkout. All sit here so they work on whatever
                // screen the app opened on.
                child: AppUpdateGate(
                  child: WebCheckoutGate(
                    child: SessionMonitorWrapper(
                      child: EmailBlockMonitorWrapper(child: child!),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
