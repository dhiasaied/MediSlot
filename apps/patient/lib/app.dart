import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:medislot_core/medislot_core.dart';

import 'data.dart';
import 'push.dart';
import 'screens/booking.dart';
import 'screens/find.dart';
import 'screens/home.dart';
import 'screens/inbox.dart';
import 'screens/intake.dart';
import 'screens/profile.dart';
import 'screens/visits.dart';
import 'screens/waitlist.dart';
import 'screens/welcome.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final session = ValueNotifier<AsyncValue<AppUser?>>(ref.read(sessionProvider));
  ref
    ..listen(sessionProvider, (_, next) => session.value = next)
    ..onDispose(session.dispose);
  final root = GlobalKey<NavigatorState>();
  int id(GoRouterState s) => int.parse(s.pathParameters['id']!);

  final router = GoRouter(
    navigatorKey: root,
    initialLocation: '/home',
    refreshListenable: session,
    redirect: (context, state) {
      final at = state.matchedLocation, user = session.value;
      if (user.isLoading) return at == '/start' ? null : '/start';
      if (user.valueOrNull == null) return at.startsWith('/welcome') ? null : '/welcome';
      return at == '/start' || at.startsWith('/welcome') ? '/home' : null;
    },
    errorBuilder: (context, state) => Scaffold(
        body: Center(
            child: StateNotice(
                title: 'This page does not exist',
                text: 'The link may be old.',
                action: 'Go home',
                onAction: () => context.go('/home')))),
    routes: [
      GoRoute(path: '/start', builder: (_, __) => const StartScreen()),
      GoRoute(path: '/welcome', builder: (_, __) => const WelcomeScreen(), routes: [
        GoRoute(path: 'sign-in', builder: (_, __) => const SignInScreen()),
        GoRoute(path: 'register', builder: (_, __) => const RegisterScreen()),
      ]),
      StatefulShellRoute.indexedStack(
        builder: (_, __, shell) => PatientShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/home', builder: (_, __) => const HomeScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/find', builder: (_, __) => const FindScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/visits', builder: (_, __) => const VisitsScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/profile', builder: (_, __) => const ProfileScreen())]),
        ],
      ),
      GoRoute(
          path: '/book/:id',
          builder: (_, s) => BookingScreen(practitionerId: id(s), practitioner: s.extra is Practitioner ? s.extra as Practitioner : null)),
      GoRoute(path: '/visit/:id', builder: (_, s) => VisitScreen(id: id(s)), routes: [
        GoRoute(path: 'move', builder: (_, s) => MoveScreen(visitId: id(s))),
        GoRoute(path: 'questions', builder: (_, s) => IntakeScreen(visitId: id(s))),
      ]),
      GoRoute(path: '/inbox', builder: (_, __) => const InboxScreen()),
      GoRoute(path: '/waitlist', builder: (_, __) => const WaitlistScreen()),
      GoRoute(
          path: '/waitlist/join',
          builder: (_, s) => JoinWaitlistScreen(visit: s.extra is Visit ? s.extra as Visit : null)),
      GoRoute(path: '/appearance', builder: (_, __) => const AppearanceScreen()),
      GoRoute(path: '/details', builder: (_, __) => const DetailsScreen()),
      GoRoute(path: '/privacy', builder: (_, __) => const PrivacyScreen()),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

class PatientApp extends ConsumerWidget {
  const PatientApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choice = ref.watch(themeProvider);
    ref.listen(sessionProvider, (before, next) {
      if (next.valueOrNull != null && before?.valueOrNull == null) {
        unawaited(ref.read(pushProvider).enable(
            onMessage: () => refreshVisits(ref),
            onOpen: (visit) => ref.read(routerProvider).push(visit == null ? '/inbox' : '/visit/$visit')));
      }
    });
    return MaterialApp.router(
      title: 'MediSlot',
      debugShowCheckedModeBanner: false,
      theme: choice.theme(dark: false),
      darkTheme: choice.theme(dark: true),
      themeMode: choice.mode,
      routerConfig: ref.watch(routerProvider),
    );
  }
}

class PatientShell extends ConsumerWidget {
  const PatientShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  static const _items = [
    (Icons.home_outlined, Icons.home_rounded, 'Home'),
    (Icons.search_rounded, Icons.search_rounded, 'Find'),
    (Icons.event_note_outlined, Icons.event_note_rounded, 'Visits'),
    (Icons.person_outline_rounded, Icons.person_rounded, 'Profile'),
  ];

  void _go(int i) => shell.goBranch(i, initialLocation: i == shell.currentIndex);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (MediaQuery.sizeOf(context).width < 720) {
      return Scaffold(
        body: SafeArea(bottom: false, child: shell),
        bottomNavigationBar: DecoratedBox(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: context.colors.line))),
          child: NavigationBar(selectedIndex: shell.currentIndex, onDestinationSelected: _go, destinations: [
            for (final (icon, selected, label) in _items)
              NavigationDestination(icon: Icon(icon), selectedIcon: Icon(selected), label: label),
          ]),
        ),
      );
    }
    return Scaffold(
      body: SafeArea(
        child: Row(children: [
          NavigationRail(
              backgroundColor: context.colors.surface,
              indicatorColor: context.colors.tint,
              labelType: NavigationRailLabelType.all,
              leading: const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: BrandMark(size: 42)),
              selectedIndex: shell.currentIndex,
              onDestinationSelected: _go,
              destinations: [
                for (final (icon, selected, label) in _items)
                  NavigationRailDestination(icon: Icon(icon), selectedIcon: Icon(selected), label: Text(label)),
              ]),
          VerticalDivider(color: context.colors.line, width: 1),
          Expanded(child: shell),
        ]),
      ),
    );
  }
}
