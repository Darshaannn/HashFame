import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ggs_mobile/app/providers.dart';
import 'package:ggs_mobile/demo/demo_repositories.dart';
import 'package:ggs_mobile/demo/demo_store.dart';
import 'package:ggs_mobile/features/account/domain/account.dart';
import 'package:ggs_mobile/features/contact/domain/contact_models.dart';
import 'package:ggs_mobile/features/contact/domain/contact_outreach_repository.dart';
import 'package:ggs_mobile/features/contact/presentation/creator_contact_requests_screen.dart';

class _ConfigurableContactRepo extends DemoContactOutreachRepository {
  _ConfigurableContactRepo(super.store, {this.failFirstQuotationFetch = false});

  bool failFirstQuotationFetch;
  int fetchAttempts = 0;

  @override
  Future<PrivateQuotation?> getPrivateQuotation(String requestId) async {
    fetchAttempts++;
    if (failFirstQuotationFetch && fetchAttempts == 1) {
      throw Exception('Network error fetching quotation');
    }
    return super.getPrivateQuotation(requestId);
  }
}

void main() {
  setUp(() {
    DemoStore.instance.reset();
    DemoStore.instance.currentRole = ProfessionalRole.creator;
    DemoStore.instance.contactRequests.clear();
    DemoStore.instance.privateQuotations.clear();
  });

  Widget buildTestApp(ContactOutreachRepository repo) {
    return ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(
          DemoAuthRepository(DemoStore.instance),
        ),
        accountRepositoryProvider.overrideWithValue(
          DemoAccountRepository(DemoStore.instance),
        ),
        contactOutreachRepositoryProvider.overrideWithValue(repo),
      ],
      child: const MaterialApp(home: CreatorContactRequestsScreen()),
    );
  }

  testWidgets(
    '1-4 & 7: Pending/Accepted quotation states and non-quotation request',
    (tester) async {
      final store = DemoStore.instance;
      store.contactRequests['req_pending_no_quote'] = CreatorContactRequest(
        id: 'req_pending_no_quote',
        senderUserId: 'brand_1',
        senderOrganizationName: 'Brand Pending NoQuote',
        recipientCreatorId: 'demo_creator_user_id',
        recipientDisplayName: 'Creator',
        isRegisteredCreator: true,
        requestType: ContactRequestType.requestQuotation,
        collaborationRequirement: 'Need 1 Reel',
        status: ContactRequestStatus.pending,
        createdAt: DateTime(2026, 12, 1),
      );
      store.contactRequests['req_pending_with_quote'] = CreatorContactRequest(
        id: 'req_pending_with_quote',
        senderUserId: 'brand_2',
        senderOrganizationName: 'Brand Pending WithQuote',
        recipientCreatorId: 'demo_creator_user_id',
        recipientDisplayName: 'Creator',
        isRegisteredCreator: true,
        requestType: ContactRequestType.requestQuotation,
        collaborationRequirement: 'Need 2 Stories',
        status: ContactRequestStatus.pending,
        createdAt: DateTime(2026, 12, 5),
      );
      store.privateQuotations['req_pending_with_quote'] = PrivateQuotation(
        id: 'q_1',
        requestId: 'req_pending_with_quote',
        creatorId: 'demo_creator_user_id',
        proposedAmount: 18500,
        currency: 'INR',
        deliverableDescription: '2 Stories with link',
        usageRights: '30 days organic',
        timeline: '4 days',
        notes: 'Includes 1 revision',
        createdAt: DateTime(2026, 12, 2),
      );
      store.contactRequests['req_non_quote'] = CreatorContactRequest(
        id: 'req_non_quote',
        senderUserId: 'brand_3',
        senderOrganizationName: 'Brand Collab',
        recipientCreatorId: 'demo_creator_user_id',
        recipientDisplayName: 'Creator',
        isRegisteredCreator: true,
        requestType: ContactRequestType.brandCollaboration,
        collaborationRequirement: 'General collab',
        status: ContactRequestStatus.pending,
        createdAt: DateTime(2026, 12, 3),
      );

      final repo = DemoContactOutreachRepository(store);
      await tester.pumpWidget(buildTestApp(repo));
      await tester.pumpAndSettle();

      // Pending tab: View Quotation, Accept & Chat, Decline
      expect(find.text('Accept & Chat'), findsAtLeastNWidgets(1));
      expect(find.text('Decline'), findsAtLeastNWidgets(1));
      expect(find.text('View Quotation'), findsAtLeastNWidgets(1));

      // Open read-only quotation dialog
      await tester.tap(find.text('View Quotation').first);
      await tester.pumpAndSettle();
      expect(find.text('Submitted Quotation'), findsOneWidget);
      expect(find.text('Amount: INR 18500.00'), findsOneWidget);
      expect(find.text('Usage Rights: 30 days organic'), findsOneWidget);
      expect(find.text('Timeline: 4 days'), findsOneWidget);
      expect(find.text('Notes: Includes 1 revision'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    '5: Quotation retrieval failure shows Retry Quotation and recovers',
    (tester) async {
      final store = DemoStore.instance;
      store.contactRequests['req_retry'] = CreatorContactRequest(
        id: 'req_retry',
        senderUserId: 'brand_1',
        senderOrganizationName: 'Brand Retry',
        recipientCreatorId: 'demo_creator_user_id',
        recipientDisplayName: 'Creator',
        isRegisteredCreator: true,
        requestType: ContactRequestType.requestQuotation,
        collaborationRequirement: 'Need 1 Reel',
        status: ContactRequestStatus.accepted,
        conversationId: 'conv_1',
        createdAt: DateTime(2026, 12, 1),
      );

      final repo = _ConfigurableContactRepo(
        store,
        failFirstQuotationFetch: true,
      );
      await tester.pumpWidget(buildTestApp(repo));
      await tester.pumpAndSettle();

      // Switch to Accepted tab
      await tester.tap(find.text('Accepted'));
      await tester.pumpAndSettle();

      expect(find.text('Retry Quotation'), findsOneWidget);
      expect(find.text('Submit Quotation'), findsNothing);
      expect(find.text('Open Chat'), findsOneWidget);

      repo.failFirstQuotationFetch = false;
      await tester.tap(find.text('Retry Quotation'));
      await tester.pumpAndSettle();

      expect(find.text('Retry Quotation'), findsNothing);
      expect(find.text('Submit Quotation'), findsAtLeastNWidgets(1));
      expect(find.text('Open Chat'), findsAtLeastNWidgets(1));
    },
  );

  test(
    '6: Demo repository preserves existing quotation on duplicate submit',
    () async {
      final store = DemoStore.instance;
      store.contactRequests['req_dup'] = CreatorContactRequest(
        id: 'req_dup',
        senderUserId: 'brand_1',
        senderOrganizationName: 'Brand Dup',
        recipientCreatorId: 'demo_creator_user_id',
        recipientDisplayName: 'Creator',
        isRegisteredCreator: true,
        requestType: ContactRequestType.requestQuotation,
        collaborationRequirement: 'Need 1 Reel',
        status: ContactRequestStatus.pending,
        createdAt: DateTime(2026, 12, 1),
      );
      final repo = DemoContactOutreachRepository(store);
      await repo.submitPrivateQuotation(
        requestId: 'req_dup',
        creatorId: 'demo_creator_user_id',
        proposedAmount: 12000,
        deliverableDescription: '1 Reel',
      );

      await expectLater(
        repo.submitPrivateQuotation(
          requestId: 'req_dup',
          creatorId: 'demo_creator_user_id',
          proposedAmount: 99999,
          deliverableDescription: 'Overwrite',
        ),
        throwsException,
      );

      final saved = await repo.getPrivateQuotation('req_dup');
      expect(saved?.proposedAmount, 12000);
    },
  );

  testWidgets('8: Small-screen layout (320px width) renders without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = DemoStore.instance;
    store.contactRequests['req_small'] = CreatorContactRequest(
      id: 'req_small',
      senderUserId: 'brand_1',
      senderOrganizationName: 'Brand Small',
      recipientCreatorId: 'demo_creator_user_id',
      recipientDisplayName: 'Creator',
      isRegisteredCreator: true,
      requestType: ContactRequestType.requestQuotation,
      collaborationRequirement: 'Need 1 Reel',
      status: ContactRequestStatus.pending,
      createdAt: DateTime(2026, 12, 1),
    );

    await tester.pumpWidget(buildTestApp(DemoContactOutreachRepository(store)));
    await tester.pumpAndSettle();

    expect(find.text('Submit Quotation'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    '9: Accepted quotation request with existing quotation shows View Quotation and Open Chat',
    (tester) async {
      final store = DemoStore.instance;
      store.contactRequests['req_acc_quote'] = CreatorContactRequest(
        id: 'req_acc_quote',
        senderUserId: 'brand_1',
        senderOrganizationName: 'Brand Accepted Quote',
        recipientCreatorId: 'demo_creator_user_id',
        recipientDisplayName: 'Creator',
        isRegisteredCreator: true,
        requestType: ContactRequestType.requestQuotation,
        collaborationRequirement: 'Need 1 Reel',
        status: ContactRequestStatus.accepted,
        conversationId: 'conv_acc_1',
        createdAt: DateTime(2026, 12, 5),
      );
      store.privateQuotations['req_acc_quote'] = PrivateQuotation(
        id: 'q_acc_1',
        requestId: 'req_acc_quote',
        creatorId: 'demo_creator_user_id',
        proposedAmount: 32000,
        currency: 'INR',
        deliverableDescription: '1 Reel + 3 Stories',
        usageRights: '60 days paid',
        timeline: '6 days',
        notes: 'Includes raw footage',
        createdAt: DateTime(2026, 12, 5),
      );

      await tester.pumpWidget(
        buildTestApp(DemoContactOutreachRepository(store)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Accepted'));
      await tester.pumpAndSettle();

      expect(find.text('View Quotation'), findsAtLeastNWidgets(1));
      expect(find.text('Open Chat'), findsAtLeastNWidgets(1));
      expect(find.text('Submit Quotation'), findsNothing);

      await tester.tap(find.text('View Quotation').first);
      await tester.pumpAndSettle();
      expect(find.text('Amount: INR 32000.00'), findsOneWidget);
      expect(find.text('Deliverables: 1 Reel + 3 Stories'), findsOneWidget);
      expect(find.text('Usage Rights: 60 days paid'), findsOneWidget);
      expect(find.text('Timeline: 6 days'), findsOneWidget);
      expect(find.text('Notes: Includes raw footage'), findsOneWidget);
    },
  );

  testWidgets(
    '10: Ordinary non-quotation request does not display quotation actions',
    (tester) async {
      final store = DemoStore.instance;
      store.contactRequests['req_plain_collab'] = CreatorContactRequest(
        id: 'req_plain_collab',
        senderUserId: 'brand_1',
        senderOrganizationName: 'Brand Plain',
        recipientCreatorId: 'demo_creator_user_id',
        recipientDisplayName: 'Creator',
        isRegisteredCreator: true,
        requestType: ContactRequestType.brandCollaboration,
        collaborationRequirement: 'Plain collaboration',
        status: ContactRequestStatus.pending,
        createdAt: DateTime(2026, 12, 5),
      );

      await tester.pumpWidget(
        buildTestApp(DemoContactOutreachRepository(store)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Accept & Chat'), findsAtLeastNWidgets(1));
      expect(find.text('Decline'), findsAtLeastNWidgets(1));
      expect(find.text('Submit Quotation'), findsNothing);
      expect(find.text('View Quotation'), findsNothing);
      expect(find.text('Retry Quotation'), findsNothing);
    },
  );
}
