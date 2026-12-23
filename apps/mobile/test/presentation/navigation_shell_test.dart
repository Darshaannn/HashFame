import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:ggs_mobile/app/authenticated_nav_shell.dart';
import 'package:ggs_mobile/features/account/domain/account.dart';
import 'package:ggs_mobile/features/auth/presentation/session_controller.dart';

class _FakeSessionController extends SessionController {
  _FakeSessionController(this._initial);
  final SessionState _initial;

  @override
  SessionState build() => _initial;
}

SessionState _sessionFor(ProfessionalRole role) {
  final now = DateTime.now();
  return SessionState(
    SessionPhase.ready,
    snapshot: AccountSnapshot(
      Account(
        id: 'user-1',
        displayName: 'Test User',
        accountState: AccountState.active,
        updatedAt: now,
        primaryRoleLabel: role,
      ),
      fetchedAt: now,
    ),
  );
}

GoRouter _buildRoleRouter(String initialLocation) {
  return GoRouter(
    initialLocation: initialLocation,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AuthenticatedNavShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home/creator',
                builder: (_, _) =>
                    const Center(child: Text('dest:/home/creator')),
              ),
              GoRoute(
                path: '/home/brand_marketer',
                builder: (_, _) =>
                    const Center(child: Text('dest:/home/brand_marketer')),
              ),
              GoRoute(
                path: '/home/agency',
                builder: (_, _) =>
                    const Center(child: Text('dest:/home/agency')),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/discover',
                builder: (_, _) => const Center(child: Text('dest:/discover')),
              ),
              GoRoute(
                path: '/opportunities',
                builder: (_, _) =>
                    const Center(child: Text('dest:/opportunities')),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/campaigns',
                builder: (_, _) => const Center(child: Text('dest:/campaigns')),
              ),
              GoRoute(
                path: '/applications',
                builder: (_, _) =>
                    const Center(child: Text('dest:/applications')),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/outreach',
                builder: (_, _) => const Center(child: Text('dest:/outreach')),
              ),
              GoRoute(
                path: '/creator/contact-requests',
                builder: (_, _) =>
                    const Center(child: Text('dest:/creator/contact-requests')),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/profile',
                builder: (_, _) => const Center(child: Text('dest:/profile')),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

void main() {
  testWidgets(
    'Creator navigates to all 5 creator defaults with 1 NavigationBar',
    (tester) async {
      final router = _buildRoleRouter('/home/creator');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionProvider.overrideWith(
              () =>
                  _FakeSessionController(_sessionFor(ProfessionalRole.creator)),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('dest:/home/creator'), findsOneWidget);

      await tester.tap(find.text('Discover Work'));
      await tester.pumpAndSettle();
      expect(find.text('dest:/opportunities'), findsOneWidget);

      await tester.tap(find.text('My Work'));
      await tester.pumpAndSettle();
      expect(find.text('dest:/applications'), findsOneWidget);

      await tester.tap(find.text('Inbox'));
      await tester.pumpAndSettle();
      expect(find.text('dest:/creator/contact-requests'), findsOneWidget);

      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      expect(find.text('dest:/profile'), findsOneWidget);
    },
  );

  testWidgets('Brand navigates to all 5 brand defaults with 1 NavigationBar', (
    tester,
  ) async {
    final router = _buildRoleRouter('/home/brand_marketer');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(
            () => _FakeSessionController(
              _sessionFor(ProfessionalRole.brandMarketer),
            ),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('dest:/home/brand_marketer'), findsOneWidget);

    await tester.tap(find.text('Discover'));
    await tester.pumpAndSettle();
    expect(find.text('dest:/discover'), findsOneWidget);

    await tester.tap(find.text('Campaigns'));
    await tester.pumpAndSettle();
    expect(find.text('dest:/campaigns'), findsOneWidget);

    await tester.tap(find.text('Inbox'));
    await tester.pumpAndSettle();
    expect(find.text('dest:/outreach'), findsOneWidget);

    await tester.tap(find.text('Workspace'));
    await tester.pumpAndSettle();
    expect(find.text('dest:/profile'), findsOneWidget);
  });

  testWidgets(
    'Agency navigates to all 5 agency defaults with 1 NavigationBar',
    (tester) async {
      final router = _buildRoleRouter('/home/agency');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionProvider.overrideWith(
              () =>
                  _FakeSessionController(_sessionFor(ProfessionalRole.agency)),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('dest:/home/agency'), findsOneWidget);

      await tester.tap(find.text('Discover'));
      await tester.pumpAndSettle();
      expect(find.text('dest:/discover'), findsOneWidget);

      await tester.tap(find.text('Campaigns'));
      await tester.pumpAndSettle();
      expect(find.text('dest:/campaigns'), findsOneWidget);

      await tester.tap(find.text('Inbox'));
      await tester.pumpAndSettle();
      expect(find.text('dest:/outreach'), findsOneWidget);

      await tester.tap(find.text('Workspace'));
      await tester.pumpAndSettle();
      expect(find.text('dest:/profile'), findsOneWidget);
    },
  );

  testWidgets(
    'Agency navigates to all 5 agency defaults with 1 NavigationBar',
    (tester) async {
      final router = _buildRoleRouter('/home/agency');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionProvider.overrideWith(
              () =>
                  _FakeSessionController(_sessionFor(ProfessionalRole.agency)),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('dest:/home/agency'), findsOneWidget);

      await tester.tap(find.text('Discover'));
      await tester.pumpAndSettle();
      expect(find.text('dest:/discover'), findsOneWidget);

      await tester.tap(find.text('Campaigns'));
      await tester.pumpAndSettle();
      expect(find.text('dest:/campaigns'), findsOneWidget);

      await tester.tap(find.text('Inbox'));
      await tester.pumpAndSettle();
      expect(find.text('dest:/outreach'), findsOneWidget);

      await tester.tap(find.text('Workspace'));
      await tester.pumpAndSettle();
      expect(find.text('dest:/profile'), findsOneWidget);
    },
  );
}
