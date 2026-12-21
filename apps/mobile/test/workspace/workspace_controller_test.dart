import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ggs_mobile/app/providers.dart';
import 'package:ggs_mobile/core/config/app_config.dart';
import 'package:ggs_mobile/features/account/domain/account.dart';
import 'package:ggs_mobile/features/auth/domain/session_models.dart';
import 'package:ggs_mobile/features/auth/presentation/session_controller.dart';
import 'package:ggs_mobile/features/workspace/domain/workspace.dart';
import 'package:ggs_mobile/features/workspace/domain/workspace_repository.dart';
import 'package:ggs_mobile/features/workspace/presentation/create_workspace_form.dart';
import 'package:ggs_mobile/features/workspace/presentation/workspace_controller.dart';

class FakeWorkspaceRepository implements WorkspaceRepository {
  FakeWorkspaceRepository({this.memberships = const []});

  List<WorkspaceMembership> memberships;
  String? lastCreatedName;
  String? lastIdempotencyKey;

  @override
  Future<List<WorkspaceMembership>> fetchActiveMemberships(
    String accountId,
  ) async {
    return memberships;
  }

  @override
  Future<String> createOrganization({
    required String type,
    required String name,
    String? websiteDomain,
    required String idempotencyKey,
  }) async {
    lastCreatedName = name;
    lastIdempotencyKey = idempotencyKey;
    const newId = 'org-new-1';
    memberships = [
      ...memberships,
      WorkspaceMembership(
        organizationId: newId,
        name: name.trim(),
        type: type,
        role: 'owner',
        websiteDomain: websiteDomain,
      ),
    ];
    return newId;
  }
}

class _FakeSessionController extends SessionController {
  _FakeSessionController(this._initial);
  final SessionState _initial;

  @override
  SessionState build() => _initial;

  void signOutLocal() {
    state = const SessionState(status: SessionStatus.signedOut);
  }
}

SessionState _authenticatedSession(String accountId) {
  return SessionState(
    status: SessionStatus.authenticated,
    snapshot: SessionSnapshot(
      account: Account(
        id: accountId,
        email: '$accountId@example.com',
        displayName: 'Test User',
        accountState: AccountState.active,
        primaryRoleLabel: ProfessionalRole.brand,
      ),
    ),
  );
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('CreateWorkspaceForm validates and calls createOrganization', (
    tester,
  ) async {
    final fake = FakeWorkspaceRepository();
    String? createdId;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [workspaceRepositoryProvider.overrideWithValue(fake)],
        child: MaterialApp(
          home: Scaffold(
            body: CreateWorkspaceForm(
              organizationType: 'brand',
              onCreated: (id) => createdId = id,
            ),
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextFormField).first, 'Acme Brand');
    await tester.tap(find.text('Create Workspace'));
    await tester.pumpAndSettle();

    expect(fake.lastCreatedName, 'Acme Brand');
    expect(fake.lastIdempotencyKey, isNotNull);
    expect(createdId, 'org-new-1');
  });

  test('WorkspaceController loads, switches, persists, handles invalid saved ID, and clears on sign-out', () async {
    const m1 = WorkspaceMembership(
      organizationId: 'org-1',
      name: 'Org One',
      type: 'brand',
      role: 'owner',
    );
    const m2 = WorkspaceMembership(
      organizationId: 'org-2',
      name: 'Org Two',
      type: 'agency',
      role: 'editor',
    );
    FlutterSecureStorage.setMockInitialValues({
      'active_workspace_local_user-1': 'org-invalid',
    });

    final fakeRepo = FakeWorkspaceRepository(memberships: [m1, m2]);
    final sessionCtrl = _FakeSessionController(_authenticatedSession('user-1'));

    final container = ProviderContainer(
      overrides: [
        configProvider.overrideWithValue(
          const AppConfig(
            environment: AppEnvironment.local,
            supabaseUrl: 'https://example.supabase.co',
            supabaseAnonKey: 'anon',
            authRedirectUrl: 'ggs://auth',
          ),
        ),
        sessionProvider.overrideWith(() => sessionCtrl),
        workspaceRepositoryProvider.overrideWithValue(fakeRepo),
      ],
    );
    addTearDown(container.dispose);

    // Invalid saved ID falls back to first active membership
    final initial = await container.read(workspaceControllerProvider.future);
    expect(initial.activeWorkspaceId, 'org-1');

    // Switch workspace and verify persistence
    await container
        .read(workspaceControllerProvider.notifier)
        .selectWorkspace('org-2');
    expect(container.read(sharedActiveOrganizationIdProvider), 'org-2');

    // Sign out clears workspace state
    sessionCtrl.signOutLocal();
    final afterSignOut = await container.read(
      workspaceControllerProvider.future,
    );
    expect(afterSignOut.memberships, isEmpty);
    expect(afterSignOut.activeWorkspaceId, isNull);
  });
}
