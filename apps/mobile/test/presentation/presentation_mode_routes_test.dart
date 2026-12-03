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

  test('the presentation build can still show its role selector', () {
    expect(routeRedirect(loading, '/demo', demoAllowed: true), isNull);
    expect(routeRedirect(signedOut, '/demo', demoAllowed: true), isNull);
  });
}
