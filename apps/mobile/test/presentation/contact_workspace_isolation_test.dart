import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ggs_mobile/app/providers.dart';
import 'package:ggs_mobile/demo/demo_repositories.dart';
import 'package:ggs_mobile/demo/demo_store.dart';
import 'package:ggs_mobile/features/account/domain/account.dart';
import 'package:ggs_mobile/features/auth/presentation/session_controller.dart';
import 'package:ggs_mobile/features/contact/domain/contact_models.dart';
import 'package:ggs_mobile/features/contact/presentation/my_outreach_screen.dart';
import 'package:ggs_mobile/features/contact/presentation/widgets/contact_request_dialog.dart';
import 'package:ggs_mobile/features/workspace/domain/workspace.dart';
import 'package:ggs_mobile/features/workspace/presentation/workspace_controller.dart';

class _FakeSessionController extends SessionController {
  _FakeSessionController(this._state);
  final SessionState _state;

  @override
  SessionState build() => _state;
}

class _FakeWorkspaceController extends WorkspaceController {
  _FakeWorkspaceController(this._initial);
  final WorkspaceState _initial;

  @override
  Future<WorkspaceState> build() async => _initial;

  void setWorkspace(String orgId) {
    final current = state.value ?? _initial;
    state = AsyncData(current.copyWith(activeWorkspaceId: orgId));
  }
}

SessionState _sessionFor({
  required String userId,
  required ProfessionalRole role,
}) {
  final now = DateTime.now();
  return SessionState(
    SessionPhase.ready,
    snapshot: AccountSnapshot(
      Account(
        id: userId,
        displayName: 'Test User',
        accountState: AccountState.active,
        updatedAt: now,
        primaryRoleLabel: role,
      ),
      fetchedAt: now,
    ),
  );
}

void main() {
  group('ContactRequestDialog Workspace Association', () {
    testWidgets('Agency request sends correct organization ID and name', (
      tester,
    ) async {
      final store = DemoStore.instance;
      store.reset();
      final repo = DemoContactOutreachRepository(store);
      const orgId = 'org_agency_1';
      const orgName = 'Apex Talent Agency';

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionProvider.overrideWith(
              () => _FakeSessionController(
                _sessionFor(
                  userId: 'agency_user_1',
                  role: ProfessionalRole.agency,
                ),
              ),
            ),
            workspaceControllerProvider.overrideWith(
              () => _FakeWorkspaceController(
                const WorkspaceState(
                  activeWorkspaceId: orgId,
                  memberships: [
                    WorkspaceMembership(
                      organizationId: orgId,
                      name: orgName,
                      type: 'agency',
                      role: 'owner',
                    ),
                  ],
                ),
              ),
            ),
            contactOutreachRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: ContactRequestDialog(
                isRegistered: true,
                recipientCreatorId: 'creator_1',
                recipientDisplayName: 'Aisha',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextFormField).at(1),
        'Looking for 2 festive reels.',
      );
      await tester.ensureVisible(find.text('Send Request'));
      await tester.tap(find.text('Send Request'));
      await tester.pumpAndSettle();

      final sent = await repo.listSentOutreach(
        userId: 'agency_user_1',
        organizationId: orgId,
      );
      expect(sent.length, 1);
      expect(sent.first.senderOrganizationId, orgId);
      expect(sent.first.senderOrganizationName, orgName);
    });

    testWidgets('Brand request sends correct organization ID and name', (
      tester,
    ) async {
      final store = DemoStore.instance;
      store.reset();
      final repo = DemoContactOutreachRepository(store);
      const orgId = 'org_brand_1';
      const orgName = 'Nova Beauty Brand';

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionProvider.overrideWith(
              () => _FakeSessionController(
                _sessionFor(
                  userId: 'brand_user_1',
                  role: ProfessionalRole.brandMarketer,
                ),
              ),
            ),
            workspaceControllerProvider.overrideWith(
              () => _FakeWorkspaceController(
                const WorkspaceState(
                  activeWorkspaceId: orgId,
                  memberships: [
                    WorkspaceMembership(
                      organizationId: orgId,
                      name: orgName,
                      type: 'brand',
                      role: 'owner',
                    ),
                  ],
                ),
              ),
            ),
            contactOutreachRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: ContactRequestDialog(
                isRegistered: true,
                recipientCreatorId: 'creator_1',
                recipientDisplayName: 'Aisha',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextFormField).at(1),
        'Brand collaboration for launch.',
      );
      await tester.ensureVisible(find.text('Send Request'));
      await tester.tap(find.text('Send Request'));
      await tester.pumpAndSettle();

      final sent = await repo.listSentOutreach(
        userId: 'brand_user_1',
        organizationId: orgId,
      );
      expect(sent.length, 1);
      expect(sent.first.senderOrganizationId, orgId);
      expect(sent.first.senderOrganizationName, orgName);
    });

    testWidgets('Missing session prevents submission', (tester) async {
      final store = DemoStore.instance;
      store.reset();
      final repo = DemoContactOutreachRepository(store);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionProvider.overrideWith(
              () => _FakeSessionController(
                const SessionState(SessionPhase.unauthenticated),
              ),
            ),
            contactOutreachRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: ContactRequestDialog(
                isRegistered: true,
                recipientCreatorId: 'creator_1',
                recipientDisplayName: 'Aisha',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextFormField).at(1),
        'Should not send.',
      );
      await tester.ensureVisible(find.text('Send Request'));
      await tester.tap(find.text('Send Request'));
      await tester.pumpAndSettle();

      expect(
        find.text('Please sign in to send a contact request.'),
        findsOneWidget,
      );
    });

    testWidgets('Missing required workspace prevents submission', (
      tester,
    ) async {
      final store = DemoStore.instance;
      store.reset();
      final repo = DemoContactOutreachRepository(store);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionProvider.overrideWith(
              () => _FakeSessionController(
                _sessionFor(
                  userId: 'agency_user_1',
                  role: ProfessionalRole.agency,
                ),
              ),
            ),
            workspaceControllerProvider.overrideWith(
              () => _FakeWorkspaceController(const WorkspaceState()),
            ),
            contactOutreachRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: ContactRequestDialog(
                isRegistered: true,
                recipientCreatorId: 'creator_1',
                recipientDisplayName: 'Aisha',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextFormField).at(1),
        'Should not send without workspace.',
      );
      await tester.ensureVisible(find.text('Send Request'));
      await tester.tap(find.text('Send Request'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Please select an active workspace before sending a request.',
        ),
        findsOneWidget,
      );
    });
  });

  group('MyOutreachScreen Workspace Isolation', () {
    testWidgets('Switching from workspace A to B clears A results', (
      tester,
    ) async {
      final store = DemoStore.instance;
      store.reset();
      final repo = DemoContactOutreachRepository(store);

      await repo.sendContactRequest(
        senderUserId: 'user_1',
        senderOrganizationId: 'org_a',
        senderOrganizationName: 'Org A',
        recipientCreatorId: 'c1',
        recipientDisplayName: 'Creator Alpha',
        isRegisteredCreator: true,
        requestType: ContactRequestType.brandCollaboration,
        collaborationRequirement: 'Req A',
      );
      await repo.sendContactRequest(
        senderUserId: 'user_1',
        senderOrganizationId: 'org_b',
        senderOrganizationName: 'Org B',
        recipientCreatorId: 'c2',
        recipientDisplayName: 'Creator Beta',
        isRegisteredCreator: true,
        requestType: ContactRequestType.brandCollaboration,
        collaborationRequirement: 'Req B',
      );

      final fakeWs = _FakeWorkspaceController(
        const WorkspaceState(
          activeWorkspaceId: 'org_a',
          memberships: [
            WorkspaceMembership(
              organizationId: 'org_a',
              name: 'Org A',
              type: 'agency',
              role: 'owner',
            ),
            WorkspaceMembership(
              organizationId: 'org_b',
              name: 'Org B',
              type: 'agency',
              role: 'owner',
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionProvider.overrideWith(
              () => _FakeSessionController(
                _sessionFor(userId: 'user_1', role: ProfessionalRole.agency),
              ),
            ),
            workspaceControllerProvider.overrideWith(() => fakeWs),
            contactOutreachRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(home: MyOutreachScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.text('Creator Alpha'), findsOneWidget);
      expect(find.text('Creator Beta'), findsNothing);

      fakeWs.setWorkspace('org_b');
      await tester.pumpAndSettle();

      expect(find.text('Creator Alpha'), findsNothing);
      expect(find.text('Creator Beta'), findsOneWidget);
    });
  });
}
