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

GoRouter _buildTestRouter() {
  return GoRouter(
    initialLocation: '/tab0',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AuthenticatedNavShell(navigationShell: navigationShell),
        branches: [
          for (var i = 0; i < 5; i++)
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/tab$i',
                  builder: (_, _) => Center(child: Text('Tab $i')),
                ),
              ],
            ),
        ],
      ),
    ],
  );
}

void main() {
  testWidgets('Creator sees 5 creator tabs and switches branches', (
    tester,
  ) async {
    final router = _buildTestRouter();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(
            () => _FakeSessionController(_sessionFor(ProfessionalRole.creator)),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Discover Work'), findsOneWidget);
    expect(find.text('My Work'), findsOneWidget);
    expect(find.text('Inbox'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);

    await tester.tap(find.text('My Work'));
    await tester.pumpAndSettle();
    expect(find.text('Tab 2'), findsOneWidget);
  });

  testWidgets('Brand sees 5 brand tabs and switches branches', (tester) async {
    final router = _buildTestRouter();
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

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Discover'), findsOneWidget);
    expect(find.text('Campaigns'), findsOneWidget);
    expect(find.text('Inbox'), findsOneWidget);
    expect(find.text('Workspace'), findsOneWidget);

    await tester.tap(find.text('Campaigns'));
    await tester.pumpAndSettle();
    expect(find.text('Tab 2'), findsOneWidget);
  });
}
