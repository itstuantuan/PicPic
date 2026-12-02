import 'core/app_log.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'features/auth/auth_gate.dart';
import 'features/auth/account_service.dart';
import 'features/business_api.dart';
import 'features/catalog.dart';
import 'features/studio_pages.dart';
import 'features/custom_pose.dart';
import 'features/camera.dart';
import 'features/notebook.dart';
import 'features/membership/apple_subscriptions.dart';
import 'features/pages.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppLog.initialize();
  await Pose.load();
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: AuthGate(
        service: account,
        builder: (logout) {
          final session = account.session!;
          return AccountWorkspace(
            key: ValueKey(session.uid),
            session: session,
            logout: logout,
          );
        },
      ),
    ),
  );
}

class AccountWorkspace extends StatefulWidget {
  const AccountWorkspace({
    super.key,
    required this.session,
    required this.logout,
  });
  final AccountSession session;
  final VoidCallback logout;
  @override
  State<AccountWorkspace> createState() => _AccountWorkspaceState();
}

class _AccountWorkspaceState extends State<AccountWorkspace> {
  AppleSubscriptions? subscriptions;
  late final api = BusinessApi.forSession(widget.session.token);
  late final Future<Database> database = open();
  @override
  void initState() {
    super.initState();
    if (appleSubscriptionsEnabled) {
      subscriptions = AppleSubscriptions(widget.session.token);
    }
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
        child: const PicPic(),
      );
    },
  );
}

class PicPic extends StatefulWidget {
  const PicPic({
    super.key,
    this.demo = const bool.fromEnvironment('PICPIC_DEMO'),
  });
  final bool demo;
  @override
  State<PicPic> createState() => _PicPicState();
}

class _PicPicState extends State<PicPic> {
  late final router = GoRouter(
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => Scaffold(
          body: shell,
          bottomNavigationBar: NavigationBar(
            selectedIndex: shell.currentIndex,
            onDestinationSelected: (i) =>
                shell.goBranch(i, initialLocation: i == shell.currentIndex),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                label: '首页',
              ),
              NavigationDestination(
                icon: Icon(Icons.grid_view_outlined),
                label: '姿势',
              ),
              NavigationDestination(
                icon: Icon(Icons.auto_awesome_outlined),
                label: '创作',
              ),
              NavigationDestination(
                icon: Icon(Icons.person_outline),
                label: '我的',
              ),
            ],
          ),
        ),
        branches: [
          for (final (path, page) in <(String, Widget)>[
            ('/', const HomePage()),
            ('/poses', const LibraryPage()),
            ('/create', const CreatePage()),
            ('/me', const ProfilePage()),
          ])
            StatefulShellBranch(
              routes: [GoRoute(path: path, builder: (_, _) => page)],
            ),
        ],
      ),
      GoRoute(
        path: '/browse',
        builder: (_, s) => LibraryPage(
          initial: s.uri.queryParameters['filter'] ?? '全部',
          standalone: true,
        ),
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
      GoRoute(path: '/settings', builder: (_, _) => const SettingsPage()),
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
    router.routerDelegate.removeListener(recordRoute);
    router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'ViiTorCam',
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
  });
  final Pose pose;
  final bool demo;
  final int? plan;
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
    demo: widget.demo,
    initial: widget.pose,
    onUse: (p) => ref.read(notebookProvider.notifier).use(p.id),
    onSaved: (p, path) =>
        ref.read(notebookProvider.notifier).captured(p.id, path, widget.plan),
  );
}
