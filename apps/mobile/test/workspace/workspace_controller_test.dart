import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:hashfame_mobile/features/workspace/domain/workspace.dart';
import 'package:hashfame_mobile/features/workspace/presentation/create_workspace_form.dart';
import 'package:hashfame_mobile/features/workspace/presentation/workspace_controller.dart';

class FakeWorkspaceDataSource implements WorkspaceDataSource {
  FakeWorkspaceDataSource({this.memberships = const []});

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
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('CreateWorkspaceForm validates and calls createOrganization', (
    tester,
  ) async {
    final fake = FakeWorkspaceDataSource();
    String? createdId;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceDataSourceProvider.overrideWithValue(fake),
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
}
