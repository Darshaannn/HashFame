import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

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
        overrides: [
          workspaceRepositoryProvider.overrideWithValue(fake),
        ],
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

    await tester.enterText(
      find.byType(TextFormField).first,
      'Acme Brand',
    );
    await tester.tap(find.text('Create Workspace'));
    await tester.pumpAndSettle();

    expect(fake.lastCreatedName, 'Acme Brand');
    expect(fake.lastIdempotencyKey, isNotNull);
    expect(createdId, 'org-new-1');
  });

  test('WorkspaceState resolves activeWorkspace and ignores unknown IDs', () {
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
    const state = WorkspaceState(
      memberships: [m1, m2],
      activeWorkspaceId: 'org-2',
    );
    expect(state.activeWorkspace?.organizationId, 'org-2');

    const invalidState = WorkspaceState(
      memberships: [m1],
      activeWorkspaceId: 'org-missing',
    );
    expect(invalidState.activeWorkspace, isNull);

    const signedOutState = WorkspaceState();
    expect(signedOutState.memberships, isEmpty);
    expect(signedOutState.activeWorkspaceId, isNull);
  });
}
