import 'package:ggs_mobile/features/account/domain/account.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ggs_mobile/app/router.dart';
import 'package:ggs_mobile/features/auth/presentation/session_controller.dart';

void main() {
  const signedOut = SessionState(SessionPhase.unauthenticated);
  const loading = SessionState(SessionPhase.loading);

  test('signed-out users return to welcome from private routes', () {
    for (final path in [
      '/applications',
      '/campaigns',
      '/discover',
      '/settings',
    ]) {
      expect(routeRedirect(signedOut, path), '/welcome', reason: path);
    }
    expect(routeRedirect(signedOut, '/welcome'), isNull);
  });

  test('the regular app cannot enter the demo launcher', () {
    expect(routeRedirect(loading, '/demo'), '/startup');
    expect(routeRedirect(signedOut, '/demo'), '/welcome');
  });

  test('a retired launcher link respects the authenticated account role', () {
    final now = DateTime.utc(2026);
    for (final role in [
      ProfessionalRole.brandMarketer,
      ProfessionalRole.creator,
      ProfessionalRole.agency,
    ]) {
      final account = Account(
        id: 'test-user',
        displayName: 'Test',
        primaryRoleLabel: role,
        accountState: AccountState.active,
        updatedAt: now,
      );
      final ready = SessionState(
        SessionPhase.ready,
        snapshot: AccountSnapshot(account, fetchedAt: now),
      );
      expect(routeRedirect(ready, '/demo'), homePath(role));
      expect(routeRedirect(ready, homePath(role)), isNull);
    }
  });
}
