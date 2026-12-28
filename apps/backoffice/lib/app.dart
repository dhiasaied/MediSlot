import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:medislot_core/medislot_core.dart';

import 'screens/account.dart';
import 'screens/insight.dart';
import 'screens/overbooking.dart';
import 'screens/patients.dart';
import 'screens/practice.dart';
import 'screens/reminders.dart';
import 'screens/sign_in.dart';
import 'screens/today.dart';
import 'screens/triage.dart';
import 'screens/waiting.dart';

class Destination {
  const Destination(this.path, this.label, this.icon, this.roles, this.screen);
  final String path, label;
  final IconData icon;
  final Set<UserRole> roles;
  final Widget screen;
}

const _desk = {UserRole.reception, UserRole.nurse, UserRole.admin};
const _staff = {..._desk, UserRole.doctor};

const destinations = [
  Destination('/schedule', 'Schedule', Icons.view_timeline_rounded, _staff, TodayScreen()),
  Destination('/triage', 'Triage', Icons.fact_check_rounded, {UserRole.nurse, UserRole.doctor}, TriageScreen()),
  Destination('/waiting', 'Waiting list', Icons.hourglass_empty_rounded, _desk, WaitingScreen()),
  Destination('/reminders', 'Reminders', Icons.notifications_active_rounded, _desk, RemindersScreen()),
  Destination('/overbooking', 'Overbooking', Icons.layers_rounded, {UserRole.reception, UserRole.admin}, OverbookingScreen()),
  Destination('/patients', 'Patients', Icons.groups_rounded, _staff, PatientsScreen()),
  Destination('/practice', 'Practice', Icons.apartment_rounded, {UserRole.admin}, PracticeScreen()),
  Destination('/model', 'Prediction model', Icons.insights_rounded, {UserRole.admin}, ModelScreen()),
  Destination('/audit', 'Audit log', Icons.policy_rounded, {UserRole.admin}, AuditScreen()),
  Destination('/account', 'Settings', Icons.palette_rounded, _staff, AccountScreen()),
];

List<Destination> destinationsFor(UserRole role) => [for (final d in destinations) if (d.roles.contains(role)) d];

final routerProvider = Provider<GoRouter>((ref) {
  final session = ValueNotifier<AsyncValue<AppUser?>>(ref.read(sessionProvider));
  ref
    ..listen(sessionProvider, (_, next) => session.value = next)
    ..onDispose(session.dispose);
  final router = GoRouter(
    initialLocation: '/schedule',
    refreshListenable: session,
    redirect: (context, state) {
      final at = state.matchedLocation, user = session.value;
      final from = state.uri.queryParameters['from'];
      if (user.isLoading) return at == '/start' ? null : '/start?from=${Uri.encodeComponent(at)}';
      final person = user.valueOrNull;
      if (person == null) return at == '/sign-in' ? null : '/sign-in';
      if (person.role == UserRole.patient) return at == '/patients-only' ? null : '/patients-only';
      final mine = destinationsFor(person.role);
      if (at == '/start' && mine.any((d) => d.path == from)) return from;
      return mine.any((d) => d.path == at) ? null : '/schedule';
    },
    routes: [
      GoRoute(path: '/start', builder: (_, __) => const Scaffold(body: Center(child: BrandMark(size: 84)))),
      GoRoute(path: '/sign-in', builder: (_, __) => const SignInScreen()),
      GoRoute(path: '/patients-only', builder: (_, __) => const PatientsOnlyScreen()),
      ShellRoute(
        builder: (_, state, child) => OfficeShell(location: state.matchedLocation, child: child),
        routes: [
          for (final d in destinations)
            GoRoute(
              path: d.path,
              pageBuilder: (context, state) => CustomTransitionPage(
                  key: state.pageKey,
                  transitionDuration: Duration(milliseconds: context.still ? 0 : 220),
                  child: d.screen,
                  transitionsBuilder: (_, animation, __, child) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                          position: Tween(begin: const Offset(0, .02), end: Offset.zero)
                              .animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
                          child: child))),
            ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

class OfficeApp extends ConsumerWidget {
  const OfficeApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choice = ref.watch(themeProvider);
    return MaterialApp.router(
      title: 'MediSlot back-office',
      debugShowCheckedModeBanner: false,
      theme: choice.theme(dark: false),
      darkTheme: choice.theme(dark: true),
      themeMode: choice.mode,
      routerConfig: ref.watch(routerProvider),
    );
  }
}

class OfficeShell extends ConsumerWidget {
  const OfficeShell({super.key, required this.location, required this.child});
  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    final user = ref.watch(sessionProvider).valueOrNull;
    if (user == null) return const Scaffold();
    if (width < 760) {
      return Scaffold(
        appBar: AppBar(title: const BrandName(size: 28)),
        drawer: Drawer(backgroundColor: context.colors.surface, child: SafeArea(child: _Menu(user: user, location: location, wide: true, inDrawer: true))),
        body: child,
      );
    }
    final wide = width >= 1180;
    return Scaffold(
      body: Row(children: [
        Container(
            width: wide ? 232 : 78,
            decoration: BoxDecoration(color: context.colors.surface, border: Border(right: BorderSide(color: context.colors.line))),
            child: SafeArea(child: _Menu(user: user, location: location, wide: wide))),
        Expanded(child: SafeArea(child: child)),
      ]),
    );
  }
}

class _Menu extends ConsumerWidget {
  const _Menu({required this.user, required this.location, required this.wide, this.inDrawer = false});
  final AppUser user;
  final String location;
  final bool wide, inDrawer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
          padding: EdgeInsets.fromLTRB(wide ? 20 : 0, 20, wide ? 12 : 0, 18),
          child: wide ? const Align(alignment: Alignment.centerLeft, child: BrandName(size: 31)) : const Center(child: BrandMark(size: 38))),
      Expanded(
        child: ListView(padding: const EdgeInsets.symmetric(horizontal: 10), children: [
          for (final d in destinationsFor(user.role))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Tooltip(
                message: wide ? '' : d.label,
                child: Semantics(
                  selected: d.path == location,
                  child: Material(
                    color: d.path == location ? c.tint : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    clipBehavior: Clip.antiAlias,
                    child: TapArea(
                      onTap: () {
                        if (inDrawer) Navigator.pop(context);
                        context.go(d.path);
                      },
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: wide ? 12 : 0, vertical: 12),
                        child: Row(mainAxisAlignment: wide ? MainAxisAlignment.start : MainAxisAlignment.center, children: [
                          Icon(d.icon, size: 22, color: d.path == location ? c.primary : c.muted, semanticLabel: wide ? null : d.label),
                          if (wide) ...[
                            const SizedBox(width: 12),
                            Expanded(child: Text(d.label, style: context.text.titleSmall!.copyWith(color: d.path == location ? c.ink : c.muted))),
                          ],
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ),
      const Divider(),
      Padding(
        padding: const EdgeInsets.all(12),
        child: wide
            ? Row(children: [
                Avatar(user.fullName, size: 38),
                const SizedBox(width: 10),
                Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(user.fullName, style: context.text.labelMedium, overflow: TextOverflow.ellipsis),
                  Text(roleLabel(user.role), style: context.text.labelSmall),
                ])),
                IconButton(tooltip: 'Sign out', onPressed: ref.read(sessionProvider.notifier).signOut, icon: const Icon(Icons.logout_rounded, size: 21)),
              ])
            : Center(
                child: IconButton(
                    tooltip: 'Sign out ${user.fullName}', onPressed: ref.read(sessionProvider.notifier).signOut, icon: const Icon(Icons.logout_rounded, size: 21))),
      ),
    ]);
  }
}

String roleLabel(UserRole role) => switch (role) {
      UserRole.reception => 'Front desk',
      UserRole.nurse => 'Nurse',
      UserRole.doctor => 'Doctor',
      UserRole.admin => 'Administrator',
      UserRole.patient => 'Patient',
    };
