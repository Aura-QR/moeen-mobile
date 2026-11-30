import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:moean/core/theme/colors.dart';
import 'package:moean/core/theme/text_styles.dart';
import 'package:moean/core/utils/constants/routes.dart';
import 'package:moean/features/hader_webview/data/hader_bridge.dart';
import 'package:moean/features/hader_webview/data/madrasati_session_store.dart';
import 'package:moean/features/weekly_plan/presentation/weekly_plan_sheet.dart';

/// Runs the Hader lesson-preparation automation inside the app.
///
/// This replaces the "install a third-party browser + sideload the extension"
/// flow, which cannot work on iOS at all — every iOS browser is WebKit and none
/// can load a Chrome extension. Here the app *is* the browser: it loads
/// Madrasati in a WebView and injects the extension's own `content.js`, so both
/// platforms run the exact same automation code.
///
/// The page is loaded in desktop mode on purpose. `content.js` finds lesson
/// cards with `td.day-cell div[data-data]` and detects the schedule page by
/// looking for `.calendar-table` — selectors written against Madrasati's
/// desktop table. A mobile viewport renders a different layout entirely and
/// those selectors would match nothing.
class HaderWebViewScreen extends StatefulWidget {
  const HaderWebViewScreen({super.key, this.initialUrl});

  /// Defaults to the teacher schedule, which is where the lesson cards live.
  final String? initialUrl;

  @override
  State<HaderWebViewScreen> createState() => _HaderWebViewScreenState();
}

class _HaderWebViewScreenState extends State<HaderWebViewScreen> {
  static const String _defaultUrl = 'https://schools.madrasati.sa/SchoolSchedule';

  /// Compile-time override (`--dart-define=HADER_URL=...`). Madrasati is
  /// geo-restricted to Saudi Arabia, so development outside it needs a
  /// stand-in schedule page to exercise the injected automation against.
  static const String _urlOverride = String.fromEnvironment('HADER_URL');

  static String get _startUrl =>
      _urlOverride.isNotEmpty ? _urlOverride : _defaultUrl;

  /// A desktop Chrome UA, so Madrasati serves the desktop schedule table that
  /// the injected selectors are written against.
  static const String _desktopUserAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

  final GlobalKey _webViewKey = GlobalKey();

  InAppWebViewController? _controller;
  late final HaderBridge _bridge;

  UnmodifiableListView<UserScript>? _userScripts;
  String? _setupError;

  /// True when Madrasati served its signed-out page instead of the schedule.
  bool _madrasatiSignedOut = false;

  /// How many cookies came back from the last launch. Surfaced in the sign-in
  /// prompt because it separates two very different failures: nothing was ever
  /// saved, versus Madrasati refusing a session that was.
  int _restoredCookies = 0;
  double _progress = 0;
  String _statusMessage = 'جارٍ فتح مدرستي…';
  _StatusKind _statusKind = _StatusKind.info;

  @override
  void initState() {
    super.initState();
    _bridge = HaderBridge(
      onAutomationStatus: _onAutomationStatus,
    );
    _prepareUserScripts();
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Script injection
  // ───────────────────────────────────────────────────────────────────────────

  /// Assembles the four scripts that stand in for the extension.
  ///
  /// Order matters: the seed defines the state the shim reads at construction,
  /// the shim installs `chrome.*`, and `content.js` uses both. All of them run
  /// in subframes too, because the automation drives the lesson form through a
  /// hidden same-origin iframe.
  Future<void> _prepareUserScripts() async {
    try {
      // Before anything is loaded: a cookie restored after the first request
      // is too late — Madrasati has already redirected to sign-in by then.
      _restoredCookies = await MadrasatiSessionStore.restore();

      final seed = await _bridge.buildSeed();
      final viewportSource =
          await rootBundle.loadString(HaderAssets.desktopViewport);
      final shimSource = await rootBundle.loadString(HaderAssets.shim);
      final constantsSource = await rootBundle.loadString(HaderAssets.constants);
      final contentSource = await rootBundle.loadString(HaderAssets.content);
      final polishSource =
          await rootBundle.loadString(HaderAssets.mobilePolish);

      final scripts = <UserScript>[
        UserScript(
          groupName: 'hader-viewport',
          source: viewportSource,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: false,
        ),
        UserScript(
          groupName: 'hader-seed',
          source: 'window.__HADER_SEED__ = ${jsonEncode(seed)};',
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: false,
        ),
        UserScript(
          groupName: 'hader-shim',
          source: shimSource,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: false,
        ),
        UserScript(
          groupName: 'hader-constants',
          source: constantsSource,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: false,
        ),
        UserScript(
          groupName: 'hader-content',
          source: contentSource,
          // The extension registers content.js at `document_idle`; document end
          // is the closest match, and content.js polls for late-rendered
          // schedule cards on its own regardless.
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_END,
          forMainFrameOnly: false,
        ),
        UserScript(
          groupName: 'hader-polish',
          source: polishSource,
          // Decorates what content.js renders, so it must come after it. Top
          // frame only: the hidden automation iframe has no UI to tidy.
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_END,
          forMainFrameOnly: true,
        ),
      ];

      if (!mounted) return;
      setState(() => _userScripts = UnmodifiableListView(scripts));
    } catch (error) {
      if (!mounted) return;
      setState(() => _setupError = error.toString());
    }
  }

  void _onAutomationStatus(String status, dynamic detail) {
    if (!mounted) return;
    switch (status) {
      case 'START':
        _setStatus('جارٍ تحضير الدرس…', _StatusKind.working);
        break;
      case 'DONE':
        _setStatus('تم تحضير الدرس بنجاح ✅', _StatusKind.success);
        break;
      case 'ERROR':
        _setStatus('تعذّر إكمال التحضير. حاول مرة أخرى.', _StatusKind.error);
        break;
      default:
        _setStatus('حضر جاهز', _StatusKind.info);
    }
  }

  /// Asks the page whether the teacher is actually signed in to Madrasati.
  ///
  /// Deep-linking to /SchoolSchedule while signed out does not redirect to a
  /// login page — Madrasati serves "هذا المحتوى غير متوفر" with a sign-in link
  /// in its nav. Nothing about that says what to do, and the status bar above
  /// it would otherwise still read "اختر الحصص من الجدول".
  static const String _sessionProbe = """
(function () {
  var cards = document.querySelectorAll(
    'td.day-cell div[data-data], div.cs-lesson-card, [data-data], [data-timetable-id]'
  ).length;
  if (cards > 0) return 'ready';

  var body = (document.body && document.body.innerText) || '';
  var hasLoginLink = !!document.querySelector(
    'a[href*="Login" i], a[href*="signin" i], a[href*="Account/Login" i]'
  );
  var saysUnavailable = body.indexOf('غير متوفر') !== -1;
  var saysLogin = body.indexOf('تسجيل الدخول') !== -1;

  if (saysUnavailable || (saysLogin && hasLoginLink)) return 'signed_out';
  return 'waiting';
})()
""";

  void _scheduleSessionChecks(InAppWebViewController controller) {
    for (final delay in const [
      Duration(seconds: 3),
      Duration(seconds: 9),
      Duration(seconds: 20),
      Duration(seconds: 35),
    ]) {
      Future<void>.delayed(delay, () => _checkMadrasatiSession(controller));
    }
  }

  Future<void> _checkMadrasatiSession(InAppWebViewController controller) async {
    if (!mounted) return;
    try {
      final result = await controller.evaluateJavascript(source: _sessionProbe);
      if (!mounted) return;
      if (result == 'signed_out') {
        setState(() => _madrasatiSignedOut = true);
        _setStatus(
          'سجّل الدخول إلى مدرستي أولاً لعرض جدولك',
          _StatusKind.error,
        );
        return;
      }

      if (result == 'ready') {
        setState(() => _madrasatiSignedOut = false);
        _setStatus('حضر جاهز — اختر الحصص من الجدول', _StatusKind.info);
      }

      // Anything that is not the sign-in page is worth a snapshot, including
      // 'waiting'. Signing in and drawing the schedule are different events:
      // content.js fetches a lesson tree per subject before the cards appear,
      // which routinely outlasts these checks. Tying the snapshot to the cards
      // meant a teacher could sign in, reach their schedule, and still have
      // nothing saved — which is exactly what happened.
      //
      // Saving early is safe because the store refuses to write unless a real
      // auth cookie is present, so a half-loaded page cannot clobber a good
      // session.
      await MadrasatiSessionStore.save();
    } catch (error) {
      debugPrint('[HaderWebView] session probe failed: $error');
    }
  }

  void _setStatus(String message, _StatusKind kind) {
    if (!mounted) return;
    setState(() {
      _statusMessage = message;
      _statusKind = kind;
    });
  }

  // ───────────────────────────────────────────────────────────────────────────
  // UI
  // ───────────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          final navigator = Navigator.of(context);
          // Walk back through Madrasati's own history before leaving the screen,
          // so a teacher deep in the lesson form does not lose their place.
          if (await _controller?.canGoBack() ?? false) {
            await _controller?.goBack();
            return;
          }
          navigator.pop();
        },
        child: Scaffold(
          backgroundColor: ColorsManager.white,
          appBar: AppBar(
            backgroundColor: ColorsManager.white,
            elevation: 0,
            centerTitle: true,
            title: Text(
              'تحضير الدروس',
              style: TextStylesManager.bold20
                  .copyWith(color: ColorsManager.themeActiveAccent),
            ),
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios),
              color: ColorsManager.themeDarkPrimary,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            actions: [
              // Opens the 3-image step guide. It used to live on the
              // now-removed "how do you want to prepare?" screen; teachers
              // reach it from here instead, where they actually need it.
              IconButton(
                icon: const Icon(Icons.help_outline_rounded),
                color: ColorsManager.themeDarkPrimary,
                tooltip: 'كيفية الاستخدام',
                onPressed: () =>
                    Navigator.pushNamed(context, Routes.extensionUsage),
              ),
              IconButton(
                icon: const Icon(Icons.description_outlined),
                color: ColorsManager.themeDarkPrimary,
                tooltip: 'خطة الأسبوع',
                onPressed: () => showWeeklyPlanSheet(context),
              ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded),
                color: ColorsManager.themeDarkPrimary,
                tooltip: 'إعادة تحميل',
                onPressed: () => _controller?.reload(),
              ),
            ],
          ),
          body: SafeArea(child: _buildBody()),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_setupError != null) return _buildSetupError();
    if (_userScripts == null) return _buildLoading();

    return Column(
      children: [
        _buildStatusBar(),
        if (_madrasatiSignedOut) _buildSignInPrompt(),
        if (_progress < 1.0)
          LinearProgressIndicator(
            value: _progress,
            minHeight: 2,
            color: ColorsManager.themeActiveAccent,
            backgroundColor:
                ColorsManager.themeActiveAccent.withValues(alpha: 0.15),
          ),
        Expanded(child: _buildWebView()),
      ],
    );
  }

  Widget _buildWebView() {
    return InAppWebView(
      key: _webViewKey,
      initialUrlRequest: URLRequest(
        url: WebUri(widget.initialUrl ?? _startUrl),
      ),
      initialUserScripts: _userScripts,
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        domStorageEnabled: true,
        databaseEnabled: true,
        // Desktop mode is what keeps content.js's selectors matching — see the
        // class doc above.
        preferredContentMode: UserPreferredContentMode.DESKTOP,
        userAgent: _desktopUserAgent,
        // A desktop table on a phone needs to be pinch-zoomable to be usable.
        useWideViewPort: true,
        loadWithOverviewMode: true,
        builtInZoomControls: true,
        displayZoomControls: false,
        supportZoom: true,
        // The automation opens a hidden same-origin iframe and talks to it with
        // postMessage; it never needs a popup window.
        supportMultipleWindows: false,
        javaScriptCanOpenWindowsAutomatically: false,
        thirdPartyCookiesEnabled: true,
        sharedCookiesEnabled: true,
        useShouldOverrideUrlLoading: true,
        mediaPlaybackRequiresUserGesture: true,
        safeBrowsingEnabled: false,
      ),
      onWebViewCreated: (controller) {
        _controller = controller;
        _bridge.register(controller);
      },
      onLoadStart: (controller, url) {
        _setStatus('جارٍ التحميل…', _StatusKind.info);
      },
      onLoadStop: (controller, url) async {
        if (!mounted) return;
        setState(() => _progress = 1.0);
        _setStatus('حضر جاهز — اختر الحصص من الجدول', _StatusKind.info);
        // The schedule renders after load, and a signed-out teacher gets a
        // "content unavailable" page here rather than a sign-in prompt, so the
        // check runs a moment later and again once the cards have had time.
        _scheduleSessionChecks(controller);
      },
      onProgressChanged: (controller, progress) {
        if (!mounted) return;
        setState(() => _progress = progress / 100);
      },
      shouldOverrideUrlLoading: (controller, action) async {
        final url = action.request.url;
        if (url == null) return NavigationActionPolicy.ALLOW;

        // Anything the web can load is allowed through.
        //
        // This used to be a host allowlist covering Madrasati and the obvious
        // Microsoft domains, and it broke sign-in: the flow also passes through
        // aadcdn.msauth.net, msftauth.net, login.microsoftonline-p.com and the
        // ministry's own identity provider, and cancelling any one of them
        // surfaced as "WebKitErrorDomain code=102 — frame load interrupted"
        // with the teacher stuck on the login page. The sibling
        // MicrosoftLoginScreen restricts nothing and signs in fine.
        //
        // The allowlist was never a security boundary either — this WebView
        // loads a page we do not control, and reaching a Microsoft CDN is not
        // what would make it dangerous. Blocking an unknown scheme still
        // matters, because a `msauth://` or `intent://` redirect would try to
        // leave the app.
        final scheme = url.scheme.toLowerCase();
        return (scheme == 'http' || scheme == 'https')
            ? NavigationActionPolicy.ALLOW
            : NavigationActionPolicy.CANCEL;
      },
      onReceivedError: (controller, request, error) {
        // Subframe failures are routine here — the automation drives a hidden
        // iframe — so only a main-frame failure is worth surfacing.
        if (!(request.isForMainFrame ?? false)) return;
        _setStatus('تعذّر الاتصال بمدرستي: ${error.description}', _StatusKind.error);
      },
      onReceivedHttpError: (controller, request, response) {
        if (!(request.isForMainFrame ?? false)) return;
        if ((response.statusCode ?? 0) >= 500) {
          _setStatus('مدرستي لا تستجيب حالياً (${response.statusCode})',
              _StatusKind.error);
        }
      },
      onConsoleMessage: (controller, message) {
        debugPrint('[HaderWebView] ${message.message}');
      },
    );
  }

  /// Shown when Madrasati served its signed-out page.
  ///
  /// Deep-linking to the schedule while signed out lands on "هذا المحتوى غير
  /// متوفر", which does not tell a teacher what went wrong or what to do. The
  /// button sends them to Madrasati's front door, where its own sign-in flow
  /// takes over.
  Widget _buildSignInPrompt() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      color: ColorsManager.statusWarning.withValues(alpha: 0.10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.lock_outline_rounded,
                  size: 18, color: ColorsManager.statusWarning),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'جلسة مدرستي غير مفعّلة',
                  style: TextStylesManager.bold16
                      .copyWith(color: ColorsManager.themeDarkPrimary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'سجّل الدخول بحساب مايكروسوفت الخاص بك، وسيعود بك حضر إلى الجدول.',
            style: TextStylesManager.bold13
                .copyWith(color: ColorsManager.textBody, height: 1.5),
          ),
          if (_restoredCookies > 0) ...[
            const SizedBox(height: 4),
            // Says which half is at fault without needing a log: cookies came
            // back and Madrasati still refused them, so the session expired on
            // their side rather than never having been saved on ours.
            Text(
              'استُعيدت $_restoredCookies كوكيز من آخر مرة، لكن مدرستي أنهت الجلسة.',
              style: TextStylesManager.bold13.copyWith(
                color: ColorsManager.textBody.withValues(alpha: 0.7),
                height: 1.5,
              ),
            ),
          ],
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 42,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: ColorsManager.themeActiveAccent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () {
                setState(() => _madrasatiSignedOut = false);
                _setStatus('جارٍ فتح صفحة تسجيل الدخول…', _StatusKind.working);
                _controller?.loadUrl(
                  urlRequest: URLRequest(
                    url: WebUri('https://schools.madrasati.sa/'),
                  ),
                );
              },
              icon: const Icon(Icons.login_rounded, size: 18),
              label: Text(
                'تسجيل الدخول إلى مدرستي',
                style: TextStylesManager.bold14.copyWith(color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBar() {
    final color = switch (_statusKind) {
      _StatusKind.success => ColorsManager.statusSuccess,
      _StatusKind.error => ColorsManager.errorColor,
      _StatusKind.working => ColorsManager.statusWaiting,
      _StatusKind.info => ColorsManager.themeActiveAccent,
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: color.withValues(alpha: 0.08),
      child: Row(
        children: [
          if (_statusKind == _StatusKind.working)
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: color),
            )
          else
            Icon(
              switch (_statusKind) {
                _StatusKind.success => Icons.check_circle_rounded,
                _StatusKind.error => Icons.error_rounded,
                _ => Icons.info_rounded,
              },
              size: 16,
              color: color,
            ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _statusMessage,
              style: TextStylesManager.bold14.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoading() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(color: ColorsManager.themeActiveAccent),
          const SizedBox(height: 16),
          Text(
            'جارٍ تجهيز حضر…',
            style: TextStylesManager.bold14
                .copyWith(color: ColorsManager.textBody),
          ),
        ],
      ),
    );
  }

  Widget _buildSetupError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded,
                size: 48, color: ColorsManager.errorColor),
            const SizedBox(height: 16),
            Text(
              'تعذّر تجهيز حضر',
              style: TextStylesManager.bold20
                  .copyWith(color: ColorsManager.themeDarkPrimary),
            ),
            const SizedBox(height: 8),
            Text(
              _setupError ?? '',
              textAlign: TextAlign.center,
              style: TextStylesManager.bold14
                  .copyWith(color: ColorsManager.textBody),
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: () {
                setState(() => _setupError = null);
                _prepareUserScripts();
              },
              child: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      ),
    );
  }
}

enum _StatusKind { info, working, success, error }
