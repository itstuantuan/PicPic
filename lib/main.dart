import 'package:flutter_localizations/flutter_localizations.dart';
import 'features/language_settings.dart';
import 'core/app_log.dart';
import 'core/client_analytics.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'dart:convert';

import 'home_tab_bar.dart';
import 'features/welcome_notice.dart';
import 'shoot_session.dart';

import 'package:sqflite/sqflite.dart';

import 'features/auth/auth_gate.dart';
import 'features/auth/account_service.dart';
import 'features/business_api.dart';
import 'features/catalog.dart';
import 'features/onboarding.dart';
import 'features/studio_pages.dart';
import 'features/custom_pose.dart';
import 'features/camera.dart';
import 'features/notebook.dart';
import 'features/membership/apple_subscriptions.dart';
import 'features/pages.dart';

Widget statusBarForTheme(BuildContext context, Widget? child) =>
    AnnotatedRegion<SystemUiOverlayStyle>(
      value: Theme.of(context).brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: ValueListenableBuilder(valueListenable: appLanguage, child: child, builder: (context, lang, subtree) => Localizations.override(context: context, locale: lang.locale, delegates: GlobalMaterialLocalizations.delegates, child: subtree!)),
    );

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  configureIOSCamera();
  await Pose.load();
  bool showIntro = true;
  try {
    showIntro = await onboardingStorage.read(key: profileKey) == null;
  } on Exception {
    // Allow launch when device storage is temporarily unavailable.
  }
  try {
    await loadAppLanguage();
  } on Exception {
    // Keep the default language when device storage is unavailable.
  }
  String? freshLogin;
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      builder: statusBarForTheme,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: ink),
        scaffoldBackgroundColor: paper,
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: blush,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      home: WelcomeNoticeGate(
        onReady: AppLog.initialize,
        child: AuthGate(
          service: account,
          showOnboarding: showIntro,
          onInteractiveLogin: (value) => freshLogin = value.uid,
          builder: (logout, unauthorized) {
            final session = account.session!;
            final interactive = freshLogin == session.uid;
            freshLogin = null;
            return AccountWorkspace(
              key: ValueKey(session.uid),
              session: session,
              interactiveLogin: interactive,
              logout: logout,
              unauthorized: unauthorized,
            );
          },
        ),
      ),
    ),
  );
}

class AccountWorkspace extends StatefulWidget {
  const AccountWorkspace({
    super.key,
    required this.session,
    this.interactiveLogin = false,
    required this.logout,
    required this.unauthorized,
  });
  final bool interactiveLogin;
  final AccountSession session;
  final VoidCallback logout, unauthorized;
  @override
  State<AccountWorkspace> createState() => _AccountWorkspaceState();
}

class _AccountWorkspaceState extends State<AccountWorkspace> {
  late final bool interactiveLogin;
  AppleSubscriptions? subscriptions;
  late final api = BusinessApi.forSession(account.businessToken ?? '');
  late final Future<Database> database = open();
  @override
  void initState() {
    super.initState();
    interactiveLogin = widget.interactiveLogin;
    if (appleSubscriptionsEnabled) {
      subscriptions = AppleSubscriptions(
        account.businessToken ?? '',
        onUnauthorized: widget.unauthorized,
      );
    }
    ClientAnalytics.userId = widget.session.uid;
    AppLog.attach(api);
  }

  Future<Database> open() async {
    final key = base64Url.encode(utf8.encode(widget.session.uid));
    final db = await openNotebook(path: 'viitorcam-$key.sqlite');
    final custom = await db.query('custom_poses');
    if (mounted) {
      for (final pose in Pose.values.where((p) => p.category == '自定义')) {
        Pose.rigs.remove(pose.id);
      }
      Pose.values.removeWhere((p) => p.category == '自定义');
      for (final row in custom) {
        Pose.registerCustom(row);
      }
    }
    return db;
  }

  @override
  void dispose() {
    subscriptions?.dispose();
    ClientAnalytics.userId = null;
    AppLog.attach(null);
    api?.close();
    database.then((db) => db.close(), onError: (_) {});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      AppleSubscriptionScope(notifier: subscriptions, child: workspace());

  Widget workspace() => FutureBuilder<Database>(
    future: database,
    builder: (context, s) {
      if (s.hasError) {
        return const Scaffold(body: Center(child: Text('无法打开账号数据')));
      }
      if (!s.hasData) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      return ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(s.data!),
          businessProvider.overrideWithValue(api),
          logoutProvider.overrideWithValue(widget.logout),
        ],
        child: PicPic(interactiveLogin: interactiveLogin),
      );
    },
  );
}

class PicPic extends StatefulWidget {
  const PicPic({
    super.key,
    this.interactiveLogin = false,
    this.demo = const bool.fromEnvironment('PICPIC_DEMO'),
  });
  final bool interactiveLogin;
  final bool demo;
  @override
  State<PicPic> createState() => _PicPicState();
}

class _PicPicState extends State<PicPic> {
  ShootSession? _pendingCamera;
  bool _openingCamera = false;

  ShootSession _takeCamera() {
    final session = _pendingCamera ?? ShootSession();
    _pendingCamera = null;
    return session;
  }

  Future<void> _openCamera(BuildContext context) async {
    if (_openingCamera) return;
    _openingCamera = true;
    try {
      if (!widget.demo) _pendingCamera = ShootSession();
      await context.push('/camera/${Pose.formal.first.id}');
    } finally {
      _pendingCamera?.dispose();
      _pendingCamera = null;
      _openingCamera = false;
    }
  }

  late final router = GoRouter(
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) =>
            AnnotatedRegion<SystemUiOverlayStyle>(
              value: SystemUiOverlayStyle.dark,
              child: Scaffold(
                body: shell,
                extendBody: true,
                bottomNavigationBar: HomeTabBar(
                  profileSelected: shell.currentIndex == 1,
                  onCamera: () => _openCamera(context),
                  onPoses: () => shell.goBranch(0),
                  onProfile: () => shell.goBranch(1),
                ),
              ),
            ),
        branches: [
          for (final (path, page) in <(String, Widget)>[
            ('/', HomePage(interactiveLogin: widget.interactiveLogin)),
            ('/me', const ProfilePage()),
          ])
            StatefulShellBranch(
              routes: [GoRoute(path: path, builder: (_, _) => page)],
            ),
        ],
      ),
      GoRoute(
        path: '/my-photo-plan',
        builder: (_, _) => const SavedPhotoPlanPage(),
      ),
      GoRoute(
        path: '/profile-tools',
        builder: (_, _) => const ProfileToolsPage(),
      ),
      GoRoute(path: '/create', builder: (_, _) => const CreatePage()),
      GoRoute(
        path: '/browse',
        builder: (_, s) =>
            BrowsePage(initial: s.uri.queryParameters['filter'] ?? '全部'),
      ),
      GoRoute(
        path: '/pose/:id',
        builder: (_, s) => PoseDetail(Pose.find(s.pathParameters['id']!)!),
      ),
      GoRoute(
        path: '/camera/:id',
        builder: (_, s) => ShootPage(
          pose: Pose.find(s.pathParameters['id']!)!,
          demo: widget.demo,
          acquireCamera: _takeCamera,
          plan: int.tryParse(s.uri.queryParameters['plan'] ?? ''),
        ),
      ),
      GoRoute(path: '/plans', builder: (_, _) => const PlansPage()),
      GoRoute(
        path: '/plans/new',
        builder: (_, s) => NewPlanPage(initial: s.uri.queryParameters['pose']),
      ),
      GoRoute(
        path: '/plans/:id',
        builder: (_, s) => PlanDetail(int.parse(s.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/ai/edit',
        builder: (_, _) => const StudioPage(scene: false),
      ),
      GoRoute(
        path: '/ai/scene',
        builder: (_, _) => const StudioPage(scene: true),
      ),
      GoRoute(path: '/ai/history', builder: (_, _) => const HistoryPage()),
      GoRoute(
        path: '/ai/task/:id',
        builder: (_, s) => JobPage(s.pathParameters['id']!),
      ),
      GoRoute(path: '/custom', builder: (_, _) => const CustomPosePage()),
      GoRoute(path: '/photos', builder: (_, _) => const PhotoPage()),
    ],
  );
  String? lastRoute;
  void recordRoute() {
    final route = router.state.fullPath;
    if (route != null && route != lastRoute) {
      lastRoute = route;
      AppLog.event('screen_view', route);
    }
  }

  @override
  void initState() {
    super.initState();
    router.routerDelegate.addListener(recordRoute);
  }

  @override
  void dispose() {
    _pendingCamera?.dispose();
    _pendingCamera = null;
    router.routerDelegate.removeListener(recordRoute);
    router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'ViiTor Cam',
    builder: statusBarForTheme,
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: const ColorScheme.dark(
        surface: Color(0xff171717),
        primary: Color(0xffeee9df),
        onPrimary: Color(0xff282622),
      ),
      scaffoldBackgroundColor: const Color(0xff141414),
      useMaterial3: true,
      navigationBarTheme: const NavigationBarThemeData(
        height: 66,
        backgroundColor: Color(0xff191919),
        indicatorColor: Color(0xff42403c),
      ),
    ),
    routerConfig: router,
  );
}

class ShootPage extends ConsumerStatefulWidget {
  const ShootPage({
    super.key,
    required this.pose,
    required this.demo,
    this.plan,
    this.acquireCamera,
  });
  final Pose pose;
  final bool demo;
  final int? plan;
  final ShootSession Function()? acquireCamera;
  @override
  ConsumerState<ShootPage> createState() => _ShootPageState();
}

class _ShootPageState extends ConsumerState<ShootPage> {
  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref.read(notebookProvider.notifier).use(widget.pose.id),
    );
  }

  @override
  Widget build(BuildContext context) => Viewfinder(
    showFilterControls: true,
    demo: widget.demo,
    acquireCamera: widget.acquireCamera,
    initial: widget.pose,
    onUse: (p) => ref.read(notebookProvider.notifier).use(p.id),
    onSaved: (p, path) =>
        ref.read(notebookProvider.notifier).captured(p.id, path, widget.plan),
  );
}
