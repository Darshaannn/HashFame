import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:ggs_mobile/app/providers.dart';
import 'package:ggs_mobile/core/config/app_config.dart';
import 'package:ggs_mobile/features/auth/presentation/auth_screens.dart';
import 'package:ggs_mobile/features/auth/presentation/session_controller.dart';

class _FakeSessionController extends SessionController {
  @override
  SessionState build() => const SessionState(SessionPhase.unauthenticated);
}

void main() {
  testWidgets(
    'WelcomeScreen provides separate Create Account and Log In actions',
    (tester) async {
      final router = GoRouter(
        initialLocation: '/welcome',
        routes: [
          GoRoute(path: '/welcome', builder: (_, _) => const WelcomeScreen()),
          GoRoute(
            path: '/roles',
            builder: (_, _) => const Scaffold(body: Text('route:/roles')),
          ),
          GoRoute(
            path: '/auth',
            builder: (_, _) => const Scaffold(body: Text('route:/auth')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            configProvider.overrideWithValue(
              const AppConfig(
                environment: AppEnvironment.local,
                name: 'GGs',
                supabaseUrl: 'https://example.supabase.co',
                publishableKey: 'anon',
                redirectUrl: 'ggs://auth',
                supportUrl: 'https://example.com/support',
              ),
            ),
            sessionProvider.overrideWith(_FakeSessionController.new),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Create Account'), findsOneWidget);
      expect(find.text('Log In'), findsOneWidget);

      await tester.tap(find.text('Log In'));
      await tester.pumpAndSettle();
      expect(find.text('route:/auth'), findsOneWidget);
    },
  );
}
