import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ggs_mobile/app/providers.dart';
import 'package:ggs_mobile/demo/demo_repositories.dart';
import 'package:ggs_mobile/demo/demo_store.dart';
import 'package:ggs_mobile/features/collaboration/domain/active_collaboration.dart';
import 'package:ggs_mobile/features/collaboration/presentation/collaboration_controller.dart';
import 'package:ggs_mobile/features/collaboration/presentation/collaboration_workspace_screen.dart';
import 'package:ggs_mobile/features/workspace/domain/workspace.dart';
import 'package:ggs_mobile/features/workspace/presentation/workspace_controller.dart';

class _FailingOnceCollaborationRepository extends DemoCollaborationRepository {
  _FailingOnceCollaborationRepository(super.store);
  bool failNext = true;

  @override
  Future<CollaborationDeliverableSubmission> submitDeliverable({
    required String collaborationId,
    required String deliverableTitle,
    required String contentLink,
    String? creatorNotes,
  }) async {
    if (failNext) {
      failNext = false;
      throw Exception('Network error');
    }
    return super.submitDeliverable(
      collaborationId: collaborationId,
      deliverableTitle: deliverableTitle,
      contentLink: contentLink,
      creatorNotes: creatorNotes,
    );
  }
}

void main() {
  group('Collaboration Lifecycle', () {
    test('supports initial submission, revision request, revised submission, approval, and completion', () async {
      final store = DemoStore.instance;
      store.reset();
      final collabId = store.collaborations.keys.first;
      final repo = DemoCollaborationRepository(store);

      final container = ProviderContainer(
        overrides: [
          collaborationRepositoryProvider.overrideWithValue(repo),
          activityRepositoryProvider.overrideWithValue(
            DemoActivityRepository(store),
          ),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(
        collaborationActionControllerProvider.notifier,
      );

      // 1. Initial submission
      final submitted = await controller.submitDeliverable(
        collaborationId: collabId,
        deliverableTitle: 'Instagram Reel v1',
        contentLink: 'https://drive.google.com/file/d/v1',
        creatorNotes: 'First cut',
      );
      expect(submitted, isTrue);

      var collab = await repo.getCollaboration(collabId);
      expect(collab.submissions, isNotEmpty);
      final firstSub = collab.submissions.first;
      expect(firstSub.status, DeliverableSubmissionStatus.submitted);

      // 2. Revision request
      final revisedReq = await controller.reviewDeliverable(
        collaborationId: collabId,
        submissionId: firstSub.id,
        action: 'request_revision',
        feedback: 'Please brighten the intro.',
      );
      expect(revisedReq, isTrue);

      collab = await repo.getCollaboration(collabId);
      expect(
        collab.submissions.firstWhere((s) => s.id == firstSub.id).status,
        DeliverableSubmissionStatus.revisionRequested,
      );

      // 3. Revised submission
      final resubmitted = await controller.submitDeliverable(
        collaborationId: collabId,
        deliverableTitle: 'Instagram Reel v2',
        contentLink: 'https://drive.google.com/file/d/v2',
        creatorNotes: 'Brightened intro',
      );
      expect(resubmitted, isTrue);

      collab = await repo.getCollaboration(collabId);
      final secondSub = collab.submissions.firstWhere(
        (s) => s.deliverableTitle == 'Instagram Reel v2',
      );
      expect(secondSub.status, DeliverableSubmissionStatus.submitted);

      // 4. Approval
      final approved = await controller.reviewDeliverable(
        collaborationId: collabId,
        submissionId: secondSub.id,
        action: 'approve',
        feedback: 'Looks great!',
      );
      expect(approved, isTrue);

      collab = await repo.getCollaboration(collabId);
      expect(
        collab.submissions.firstWhere((s) => s.id == secondSub.id).status,
        DeliverableSubmissionStatus.approved,
      );

      // 5. Successful completion
      final completed = await controller.completeCollaboration(
        collaborationId: collabId,
        notes: 'All deliverables approved',
      );
      expect(completed, isTrue);

      collab = await repo.getCollaboration(collabId);
      expect(collab.status, ActiveCollaborationStatus.completed);
    });

    test(
      'rejects premature completion when no deliverables are approved',
      () async {
        final store = DemoStore.instance;
        store.reset();
        final collabId = store.collaborations.keys.first;
        // Clear any pre-seeded approved submissions
        store.submissions[collabId] = [];
        final repo = DemoCollaborationRepository(store);

        await expectLater(
          () => repo.completeCollaboration(collaborationId: collabId),
          throwsA(isA<Exception>()),
        );
      },
    );

    test('surfaces failure and succeeds on retry', () async {
      final store = DemoStore.instance;
      store.reset();
      final collabId = store.collaborations.keys.first;
      final repo = _FailingOnceCollaborationRepository(store);

      final container = ProviderContainer(
        overrides: [
          collaborationRepositoryProvider.overrideWithValue(repo),
          activityRepositoryProvider.overrideWithValue(
            DemoActivityRepository(store),
          ),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(
        collaborationActionControllerProvider.notifier,
      );

      final firstAttempt = await controller.submitDeliverable(
        collaborationId: collabId,
        deliverableTitle: 'Retry Reel',
        contentLink: 'https://drive.google.com/file/d/retry',
      );
      expect(firstAttempt, isFalse);
      expect(
        container.read(collaborationActionControllerProvider).hasError,
        isTrue,
      );

      final retryAttempt = await controller.submitDeliverable(
        collaborationId: collabId,
        deliverableTitle: 'Retry Reel',
        contentLink: 'https://drive.google.com/file/d/retry',
      );
      expect(retryAttempt, isTrue);
      expect(
        container.read(collaborationActionControllerProvider).hasError,
        isFalse,
      );
    });
  });

  group('CollaborationWorkspaceScreen Permissions & Validation', () {
    Widget buildWorkspace({
      required DemoStore store,
      required String collabId,
      required String role,
    }) {
      final collab = store.collaborations[collabId]!;
      return ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(DemoAuthRepository(store)),
          collaborationRepositoryProvider.overrideWithValue(
            DemoCollaborationRepository(store),
          ),
          activityRepositoryProvider.overrideWithValue(
            DemoActivityRepository(store),
          ),
          workspaceControllerProvider.overrideWith(
            () => _FakeWorkspaceController(
              WorkspaceState(
                activeWorkspaceId: collab.organizationId,
                memberships: [
                  WorkspaceMembership(
                    organizationId: collab.organizationId,
                    name: 'Test Org',
                    type: 'brand',
                    role: role,
                  ),
                ],
              ),
            ),
          ),
        ],
        child: MaterialApp(
          home: CollaborationWorkspaceScreen(collaborationId: collabId),
        ),
      );
    }

    testWidgets('viewer cannot see review or complete actions', (tester) async {
      final store = DemoStore.instance;
      store.reset();
      final collabId = store.collaborations.keys.first;
      store.collaborations[collabId] = store.collaborations[collabId]!.copyWith(
        status: ActiveCollaborationStatus.approved,
      );

      await tester.pumpWidget(
        buildWorkspace(store: store, collabId: collabId, role: 'viewer'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Complete'), findsNothing);
      await tester.tap(find.text('Deliverables'));
      await tester.pumpAndSettle();
      expect(find.text('Approve Content'), findsNothing);
      expect(find.text('Request Revision'), findsNothing);
    });

    testWidgets(
      'authorized editor sees review actions only on latest submission and rejects empty revision feedback',
      (tester) async {
        final store = DemoStore.instance;
        store.reset();
        final collabId = store.collaborations.keys.first;
        // Seed two versions for the same deliverable
        store.submissions[collabId] = [
          CollaborationDeliverableSubmission(
            id: 'sub_old',
            collaborationId: collabId,
            deliverableTitle: 'Reel',
            contentLink: 'https://example.com/v1',
            status: DeliverableSubmissionStatus.submitted,
            submittedAt: DateTime(2026, 12, 1),
            version: 1,
          ),
          CollaborationDeliverableSubmission(
            id: 'sub_new',
            collaborationId: collabId,
            deliverableTitle: 'Reel',
            contentLink: 'https://example.com/v2',
            status: DeliverableSubmissionStatus.submitted,
            submittedAt: DateTime(2026, 12, 2),
            version: 2,
          ),
        ];

        await tester.pumpWidget(
          buildWorkspace(store: store, collabId: collabId, role: 'editor'),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Deliverables'));
        await tester.pumpAndSettle();

        // Only 1 set of review buttons (for v2, not superseded v1)
        expect(find.text('Request Revision'), findsOneWidget);
        expect(find.text('Approve Content'), findsOneWidget);

        // Empty revision feedback shows inline validation
        await tester.tap(find.text('Request Revision'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Send Feedback'));
        await tester.pumpAndSettle();
        expect(find.text('Please enter revision feedback.'), findsOneWidget);
      },
    );

    testWidgets('cancelled collaboration is read-only', (tester) async {
      final store = DemoStore.instance;
      store.reset();
      final collabId = store.collaborations.keys.first;
      store.collaborations[collabId] = store.collaborations[collabId]!.copyWith(
        status: ActiveCollaborationStatus.cancelled,
      );

      await tester.pumpWidget(
        buildWorkspace(store: store, collabId: collabId, role: 'owner'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Complete'), findsNothing);
      await tester.tap(find.text('Deliverables'));
      await tester.pumpAndSettle();
      expect(find.text('Approve Content'), findsNothing);
    });
  });
}

class _FakeWorkspaceController extends WorkspaceController {
  _FakeWorkspaceController(this._initial);
  final WorkspaceState _initial;

  @override
  Future<WorkspaceState> build() async => _initial;
}
