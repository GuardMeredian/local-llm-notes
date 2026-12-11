/// Навигация и оболочка приложения: вход, три роли, три разных каркаса.
///
/// Пациент — мобильный одноэкранный дневник с нижней навигацией.
/// Куратор и врач — десктопный кабинет с боковой навигацией и таблицами.
library;

import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'core/offline_store.dart';
import 'core/session.dart';
import 'core/theme.dart';
import 'features/curator/kpi_screen.dart';
import 'features/curator/patients_screen.dart';
import 'features/curator/queue_screen.dart';
import 'features/doctor/doctor_patient_screen.dart';
import 'features/doctor/doctor_patients_screen.dart';
import 'features/patient/diary_screen.dart';
import 'features/patient/history_screen.dart';
import 'features/patient/plan_screen.dart';
import 'state/stores.dart';
import 'widgets/common.dart';

Future<void> runDponcall() async {
  WidgetsFlutterBinding.ensureInitialized();
  final session = await Session.bootstrap();
  runApp(DponcallApp(session: session));
}

class DponcallApp extends StatelessWidget {
  const DponcallApp({required this.session, super.key});

  final Session session;

  @override
  Widget build(BuildContext context) {
    return SessionScope(
      notifier: session,
      child: MaterialApp.router(
        title: 'Диспансер на связи',
        debugShowCheckedModeBanner: false,
        theme: dpTheme(),
        routerConfig: buildRouter(session),
      ),
    );
  }
}

/// Правила доступа к маршрутам. Вынесено из `buildRouter`, чтобы
/// перенаправления можно было проверить тестом без запуска приложения.
String? appRedirect(Session session, GoRouterState state) {
  final signedIn = session.signedIn;
  final location = state.matchedLocation;
  final atLogin = location == '/login';
  if (!session.ready) return null;
  if (!signedIn && !atLogin) return '/login';
  if (signedIn && atLogin) return homePathFor(session.role);
  if (!signedIn) return null;

  // Role guard: маршрут чужой роли закрыт (например, врач не должен видеть
  // «Кабинет куратора»). Сервер данные и так отсеет, но и интерфейс не
  // должен врать.
  final home = homePathFor(session.role);
  if (!location.startsWith(home)) return home;
  return null;
}

/// Маршрут по умолчанию для роли.
String homePathFor(Role? role) => switch (role) {
      Role.patient => '/patient',
      Role.curator => '/curator',
      Role.doctor => '/doctor',
      null => '/login',
    };

/// --------------------------------------------------------------- роутер

GoRouter buildRouter(Session session) {
  return GoRouter(
    initialLocation: '/login',
    // Без этого redirect не перепроверяется при логине/логауте/протухшем
    // токене: экран роли остаётся открытым с невалидной сессией.
    refreshListenable: session,
    redirect: (BuildContext context, GoRouterState state) => appRedirect(session, state),
    routes: <RouteBase>[
      GoRoute(path: '/login', builder: (BuildContext c, GoRouterState s) => const LoginScreen()),
      ShellRoute(
        builder: (BuildContext c, GoRouterState s, Widget child) => PatientShell(child: child),
        routes: <RouteBase>[
          GoRoute(path: '/patient', builder: (BuildContext c, GoRouterState s) => const DiaryScreen()),
          GoRoute(
            path: '/patient/history',
            builder: (BuildContext c, GoRouterState s) => const PatientHistoryScreen(),
          ),
          GoRoute(
            path: '/patient/plan',
            builder: (BuildContext c, GoRouterState s) => const PatientPlanScreen(),
          ),
        ],
      ),
      ShellRoute(
        builder: (BuildContext c, GoRouterState s, Widget child) => CuratorShell(child: child),
        routes: <RouteBase>[
          GoRoute(
            path: '/curator',
            redirect: (BuildContext c, GoRouterState s) => '/curator/queue',
          ),
          GoRoute(
            path: '/curator/queue',
            builder: (BuildContext c, GoRouterState s) => const RedZoneQueueScreen(),
          ),
          GoRoute(
            path: '/curator/patients',
            builder: (BuildContext c, GoRouterState s) => const CuratorPatientsScreen(),
          ),
          GoRoute(
            path: '/curator/kpi',
            builder: (BuildContext c, GoRouterState s) => const KpiScreen(),
          ),
        ],
      ),
      ShellRoute(
        builder: (BuildContext c, GoRouterState s, Widget child) => DoctorShell(child: child),
        routes: <RouteBase>[
          GoRoute(path: '/doctor', redirect: (BuildContext c, GoRouterState s) => '/doctor/patients'),
          GoRoute(
            path: '/doctor/patients',
            builder: (BuildContext c, GoRouterState s) => const DoctorPatientsScreen(),
          ),
          GoRoute(
            path: '/doctor/patient/:id',
            builder: (BuildContext c, GoRouterState s) =>
                DoctorPatientScreen(patientId: s.pathParameters['id']!),
          ),
        ],
      ),
    ],
  );
}

/// ------------------------------------------------------------- экран входа

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _login = TextEditingController();
  final _password = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _login.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit({String? login, String? password}) async {
    final session = SessionScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final problem = await session.login(
      login ?? _login.text,
      password ?? _password.text,
    );
    if (!mounted) return;
    if (problem != null) {
      setState(() {
        _busy = false;
        _error = problem;
      });
      return;
    }
    context.go(homePathFor(session.role));
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Text(
                  'Диспансер на связи',
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, height: 1.1),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Дневник самоконтроля для пациента на диспансерном учёте '
                  'и кабинет медсестры-куратора.',
                  style: TextStyle(fontSize: 13.5, color: DpColors.muted, height: 1.4),
                ),
                const SizedBox(height: 22),
                TextField(
                  controller: _login,
                  autofocus: true,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Логин', prefixIcon: Icon(Icons.person_outline)),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _password,
                  obscureText: true,
                  onSubmitted: (_) => _submit(),
                  decoration: const InputDecoration(
                    labelText: 'Пароль',
                    prefixIcon: Icon(Icons.lock_outline_rounded),
                  ),
                ),
                if (_error != null) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(_error!, style: const TextStyle(color: DpColors.red, fontSize: 13)),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _busy ? null : () => _submit(),
                  child: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Войти'),
                ),
                const SizedBox(height: 18),
                if (session.serverUnreachable)
                  const ErrorPanel(message: 'Сервер недоступен. Дневник пациента работает офлайн.')
                else if (session.demoAccounts.isNotEmpty) ...<Widget>[
                  const SectionHeader('Демо-доступы', subtitle: 'Пароль у всех: demo'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final a in session.demoAccounts)
                        OutlinedButton.icon(
                          onPressed: _busy ? null : () => _submit(login: a.login, password: 'demo'),
                          icon: Icon(
                            switch (a.role) {
                              'curator' => Icons.support_agent_rounded,
                              'doctor' => Icons.medical_services_outlined,
                              _ => Icons.person_outline_rounded,
                            },
                            size: 17,
                          ),
                          label: Text('${a.name.split(' ').first} · ${a.role}'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 40),
                            textStyle: const TextStyle(fontSize: 13),
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                const DisclaimerNote(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// ------------------------------------------------- оболочка пациента

class PatientShell extends StatefulWidget {
  const PatientShell({required this.child, super.key});

  final Widget child;

  @override
  State<PatientShell> createState() => _PatientShellState();
}

class _PatientShellState extends State<PatientShell> {
  PatientStore? _store;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_store == null) {
      final session = SessionScope.of(context);
      final patientId = session.user?.patientId;
      if (patientId != null) {
        _store = PatientStore(
          api: session.api,
          session: session,
          offline: PatientOfflineStore(session.prefs, session.api, patientId),
        );
        WidgetsBinding.instance.addPostFrameCallback((_) => _store?.load());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = _store;
    if (store == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return PatientScope(
      notifier: store,
      child: ScaffoldWithBottomNav(child: widget.child),
    );
  }
}

/// Нижняя навигация пациента: дневник / история / назначения.
class ScaffoldWithBottomNav extends StatelessWidget {
  const ScaffoldWithBottomNav({required this.child, super.key});

  final Widget child;

  static const List<(String, String, IconData)> tabs = <(String, String, IconData)>[
    ('/patient', 'Дневник', Icons.add_circle_outline_rounded),
    ('/patient/history', 'История', Icons.show_chart_rounded),
    ('/patient/plan', 'Назначения', Icons.assignment_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final current = GoRouterState.of(context).matchedLocation;
    return Scaffold(
      body: SafeArea(child: child),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tabIndexOf(tabs, current),
        height: 66,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: (int i) => context.go(tabs[i].$1),
        destinations: <NavigationDestination>[
          for (final t in tabs)
            NavigationDestination(icon: Icon(t.$3), label: t.$2),
        ],
      ),
    );
  }
}

/// ------------------------------------------- оболочка куратора и врача

class CuratorShell extends StatefulWidget {
  const CuratorShell({required this.child, super.key});

  final Widget child;

  @override
  State<CuratorShell> createState() => _CuratorShellState();
}

class _CuratorShellState extends State<CuratorShell> {
  CuratorStore? _store;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_store != null) return;
    final session = SessionScope.of(context);
    _store = CuratorStore(api: session.api, session: session)
      ..startLive()
      ..refresh();
  }

  @override
  void dispose() {
    _store?.stopLive();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    return CuratorScope(
      notifier: _store!,
      child: RoleScaffold(
        title: 'Кабинет куратора',
        subtitle: session.user?.name ?? '',
        tabs: const <(String, String, IconData)>[
          ('/curator/queue', 'Красные зоны', Icons.emergency_outlined),
          ('/curator/patients', 'Пациенты', Icons.groups_outlined),
          ('/curator/kpi', 'KPI', Icons.insights_outlined),
        ],
        child: widget.child,
      ),
    );
  }
}

class DoctorShell extends StatefulWidget {
  const DoctorShell({required this.child, super.key});

  final Widget child;

  @override
  State<DoctorShell> createState() => _DoctorShellState();
}

class _DoctorShellState extends State<DoctorShell> {
  DoctorStore? _store;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_store != null) return;
    final session = SessionScope.of(context);
    _store = DoctorStore(api: session.api, session: session)..loadList();
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    return DoctorScope(
      notifier: _store!,
      child: RoleScaffold(
        title: 'Кабинет врача',
        subtitle: session.user?.name ?? '',
        tabs: const <(String, String, IconData)>[
          ('/doctor/patients', 'Пациенты', Icons.groups_outlined),
        ],
        child: widget.child,
      ),
    );
  }
}

/// Индекс активной вкладки: совпадение по префиксу пути.
int tabIndexOf(List<(String, String, IconData)> tabs, String path) {
  for (var i = 0; i < tabs.length; i++) {
    if (path.startsWith(tabs[i].$1)) return i;
  }
  return 0;
}

/// Каркас рабочего места сотрудника: слева разделы, сверху — статус связи.
class RoleScaffold extends StatelessWidget {
  const RoleScaffold({
    required this.title,
    required this.subtitle,
    required this.tabs,
    required this.child,
    super.key,
  });

  final String title;
  final String subtitle;
  final List<(String, String, IconData)> tabs;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final current = GoRouterState.of(context).matchedLocation;
    final wide = isWide(context);

    Future<void> logout() async {
      await session.logout();
      if (context.mounted) context.go('/login');
    }

    final navList = NavigationRail(
      extended: wide,
      selectedIndex: tabIndexOf(tabs, current),
      labelType: wide ? NavigationRailLabelType.none : NavigationRailLabelType.all,
      onDestinationSelected: (int i) => context.go(tabs[i].$1),
      leading: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(title,
                style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: DpColors.ink)),
            if (wide)
              Text(subtitle, style: const TextStyle(fontSize: 12, color: DpColors.muted)),
          ],
        ),
      ),
      trailing: Expanded(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: IconButton(
              tooltip: 'Выйти',
              onPressed: logout,
              icon: const Icon(Icons.logout_rounded),
            ),
          ),
        ),
      ),
      destinations: <NavigationRailDestination>[
        for (final t in tabs)
          NavigationRailDestination(icon: Icon(t.$3), label: Text(t.$2)),
      ],
    );

    return Scaffold(
      body: Row(
        children: <Widget>[
          navList,
          const VerticalDivider(width: 1),
          Expanded(child: SafeArea(child: child)),
        ],
      ),
    );
  }
}
