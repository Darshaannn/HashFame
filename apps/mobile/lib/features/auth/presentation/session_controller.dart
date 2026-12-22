import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/telemetry/analytics_service.dart';
import '../../account/domain/account.dart';
import '../../workspace/presentation/workspace_controller.dart';
import '../domain/auth_repository.dart';

enum SessionPhase {
  loading,
  unauthenticated,
  onboarding,
  ready,
  restricted,
  error,
}

class SessionState {
  const SessionState(this.phase, {this.snapshot, this.failure});
  final SessionPhase phase;
  final AccountSnapshot? snapshot;
  final AppFailure? failure;
}

final sessionProvider = NotifierProvider<SessionController, SessionState>(
  SessionController.new,
);
final selectedRoleProvider = NotifierProvider<SelectedRole, ProfessionalRole?>(
  SelectedRole.new,
);

class SelectedRole extends Notifier<ProfessionalRole?> {
  @override
  ProfessionalRole? build() => null;
  void choose(ProfessionalRole role) {
    if (!role.canSelfRegister) throw AppFailure(FailureKind.authorization);
    state = role;
    unawaited(ref.read(analyticsProvider).event(AnalyticsEvent.roleSelected));
  }

  void clear() => state = null;
}

class SessionController extends Notifier<SessionState> {
  int _generation = 0;
  Future<void>? _pending;
  bool _loggingOut = false;
  @override
  SessionState build() {
    final auth = ref.read(authRepositoryProvider);
    final subscription = auth.events.listen(
      (event) {
        if (_loggingOut) return;
        if (event == SessionEvent.signedOut || event == SessionEvent.invalid) {
          unawaited(
            _signedOut(
              event == SessionEvent.invalid
                  ? AppFailure(FailureKind.authentication)
                  : null,
            ),
          );
        } else {
          unawaited(refresh());
        }
      },
      onError: (Object error, StackTrace stack) {
        unawaited(_signedOut(mapFailure(error)));
      },
    );
    ref.onDispose(subscription.cancel);
    final generation = _generation;
    Future.microtask(() async {
      if (ref.mounted && generation == _generation) await _restore();
    });
    return const SessionState(SessionPhase.loading);
  }

  Future<void> _restore() async {
    final generation = _generation;
    try {
      await ref.read(authRepositoryProvider).restore();
      if (ref.mounted && generation == _generation) await refresh();
    } catch (error) {
      if (ref.mounted && generation == _generation) {
        await _signedOut(mapFailure(error));
      }
    }
  }

  Future<void> _signedOut(AppFailure? failure) async {
    _generation++;
    _pending = null;
    final previousId = state.snapshot?.account.id;
    ref.read(selectedRoleProvider.notifier).clear();
    state = SessionState(SessionPhase.unauthenticated, failure: failure);
    final accounts = ref.read(accountRepositoryProvider);
    await Future.wait([
      accounts.clearCache(),
      if (previousId != null && ref.exists(configProvider))
        WorkspaceController.forgetSelection(ref, previousId),
    ]);
  }

  Future<void> refresh() {
    if (_loggingOut) return Future.value();
    final pending = _pending;
    if (pending != null) return pending;
    final next = _refresh();
    _pending = next;
    return next.whenComplete(() {
      if (identical(_pending, next)) _pending = null;
    });
  }

  Future<void> _refresh() async {
    final auth = ref.read(authRepositoryProvider);
    final userId = auth.userId;
    if (userId == null) {
      await _signedOut(null);
      return;
    }
    final generation = _generation;
    try {
      final snapshot = await ref
          .read(analyticsProvider)
          .trace('account_load', ref.read(accountRepositoryProvider).load);
      if (!ref.mounted || generation != _generation) return;
      if (auth.userId != userId) return;
      final account = snapshot.account;
      state = SessionState(switch (account.accountState) {
        AccountState.onboarding => SessionPhase.onboarding,
        AccountState.active =>
          account.canEnterHome ? SessionPhase.ready : SessionPhase.error,
        _ => SessionPhase.restricted,
      }, snapshot: snapshot);
    } catch (error) {
      if (!ref.mounted || generation != _generation) return;
      final failure = mapFailure(error);
      if (failure.kind == FailureKind.authentication) {
        try {
          await auth.logout();
        } finally {
          await _signedOut(failure);
        }
      } else {
        state = SessionState(SessionPhase.error, failure: failure);
        await ref.read(analyticsProvider).failure(failure);
      }
    }
  }

  Future<void> logout() async {
    if (_loggingOut) return;
    _loggingOut = true;
    _generation++;
    _pending = null;
    final auth = ref.read(authRepositoryProvider);
    try {
      AppFailure? failure;
      try {
        await auth.logout();
      } catch (error) {
        failure = mapFailure(error);
      }
      if (!ref.mounted) return;
      await _signedOut(failure);
      if (ref.mounted) {
        await ref.read(analyticsProvider).event(AnalyticsEvent.logout);
      }
      if (failure != null) throw failure;
    } finally {
      _loggingOut = false;
    }
  }
}
