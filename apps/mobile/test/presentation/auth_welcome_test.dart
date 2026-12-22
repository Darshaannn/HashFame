import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ggs_mobile/app/providers.dart';
import 'package:ggs_mobile/core/config/app_config.dart';
import 'package:ggs_mobile/app/router.dart';
import 'package:ggs_mobile/features/account/domain/account.dart';
import 'package:ggs_mobile/features/account/presentation/account_controller.dart';
import 'package:ggs_mobile/features/auth/presentation/auth_controller.dart';
import 'package:ggs_mobile/features/auth/presentation/session_controller.dart';

import '../support/fakes.dart';

void main() {
  late FakeAuth auth;
  late FakeAccounts accounts;
  late ProviderContainer container;

  setUp(() {
    auth = FakeAuth();
    accounts = FakeAccounts();
    container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        accountRepositoryProvider.overrideWithValue(accounts),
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
      ],
    );
    addTearDown(container.dispose);
  });

  for (final create in [true, false]) {
    final label = create ? 'Create Account' : 'Log In';
    testWidgets('$label uses the correct OTP mode', (tester) async {
      final router = container.read(routerProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Create Account'), findsOneWidget);
      expect(find.text('Log In'), findsOneWidget);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/auth');
      await tester.enterText(find.byType(EditableText), 'test@example.com');
      await tester.ensureVisible(find.text('Send sign-in code'));
      await tester.tap(find.text('Send sign-in code'));
      await tester.pumpAndSettle();
      expect(auth.otpCalls, 1);
      expect(auth.createRequested, create);
      expect(find.text('Verify code'), findsOneWidget);
    });
  }

  for (final role in [
    ProfessionalRole.creator,
    ProfessionalRole.brandMarketer,
    ProfessionalRole.agency,
  ]) {
    test('$role keeps its dashboard until logout', () async {
      accounts.account = sampleAccount(role: role);
      final session = container.read(sessionProvider.notifier);
      await Future<void>.delayed(Duration.zero);
      final form = container.read(authFormProvider.notifier);
      await form.sendOtp('test@example.com', create: true);
      await form.verify('test@example.com', '123456');
      await Future<void>.delayed(Duration.zero);
      final ready = container.read(sessionProvider);
      expect(routeRedirect(ready, '/auth'), homePath(role));
      expect(accounts.account.primaryRoleLabel, role);
      container.read(selectedRoleProvider.notifier).choose(role);
      await session.logout();
      expect(auth.userId, isNull);
      expect(container.read(selectedRoleProvider), isNull);
      final guest = container.read(sessionProvider);
      expect(guest.snapshot, isNull);
      expect(routeRedirect(guest, homePath(role)), '/welcome');
      expect(routeRedirect(guest, '/welcome'), isNull);
    });
  }

  test('Incomplete accounts resume setup once after verification', () async {
    const setup = AccountState.onboarding;
    accounts.account = sampleAccount(role: null, state: setup);
    container.read(sessionProvider);
    await Future<void>.delayed(Duration.zero);
    final form = container.read(authFormProvider.notifier);
    await form.sendOtp('test@example.com');
    await form.verify('test@example.com', '123456');
    await Future<void>.delayed(Duration.zero);
    final incomplete = container.read(sessionProvider);
    expect(routeRedirect(incomplete, '/auth'), '/onboarding');
    final actions = container.read(accountActionProvider.notifier);
    await actions.onboard('Test Creator', ProfessionalRole.creator);
    final ready = container.read(sessionProvider);
    expect(routeRedirect(ready, '/onboarding'), '/home/creator');
  });
}
