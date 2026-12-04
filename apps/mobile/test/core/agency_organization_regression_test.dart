import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ggs_mobile/app/providers.dart';
import 'package:ggs_mobile/features/agency/presentation/agency_talent_screen.dart';
import 'package:ggs_mobile/features/campaign/presentation/campaign_controller.dart';
import 'package:ggs_mobile/features/discovery/domain/creator_discovery_item.dart';

import '../support/fakes.dart';

void main() {
  group('Organization & Agency Roster Regression Tests', () {
    test('FakeCampaignRepository resolves active organization id', () async {
      final repo = FakeCampaignRepository();
      final orgId = await repo.resolveActiveOrganizationId('user-123');
      expect(orgId, 'user-123');
    });

    test('getManagedTalent returns only accepted creators for the target organization', () async {
      final repo = FakeAgencyRepository();
      repo.directory['c-1'] = const CreatorDiscoveryItem(
        creatorId: 'c-1',
        displayName: 'Accepted Creator',
      );
      repo.directory['c-2'] = const CreatorDiscoveryItem(
        creatorId: 'c-2',
        displayName: 'Pending Creator',
      );
      repo.directory['c-3'] = const CreatorDiscoveryItem(
        creatorId: 'c-3',
        displayName: 'Declined Creator',
      );
      repo.directory['c-4'] = const CreatorDiscoveryItem(
        creatorId: 'c-4',
        displayName: 'Other Org Creator',
      );

      await repo.inviteCreator(organizationId: 'org-a', creatorId: 'c-1');
      await repo.respondToInvitation(relationshipId: 'rel-1', accept: true);

      await repo.inviteCreator(organizationId: 'org-a', creatorId: 'c-2');

      await repo.inviteCreator(organizationId: 'org-a', creatorId: 'c-3');
      await repo.respondToInvitation(relationshipId: 'rel-3', accept: false);

      await repo.inviteCreator(organizationId: 'org-b', creatorId: 'c-4');
      await repo.respondToInvitation(relationshipId: 'rel-4', accept: true);

      final orgATalent = await repo.getManagedTalent(organizationId: 'org-a');
      expect(orgATalent.map((c) => c.creatorId), ['c-1']);

      final orgBTalent = await repo.getManagedTalent(organizationId: 'org-b');
      expect(orgBTalent.map((c) => c.creatorId), ['c-4']);

      // Revoking removes creator from roster
      await repo.endRepresentation(relationshipId: 'rel-1');
      final orgAAfterRevoke = await repo.getManagedTalent(
        organizationId: 'org-a',
      );
      expect(orgAAfterRevoke, isEmpty);
    });

    test(
      'inviteCreator prevents duplicate pending or accepted invitations',
      () async {
        final repo = FakeAgencyRepository();
        await repo.inviteCreator(organizationId: 'org-a', creatorId: 'c-1');
        await expectLater(
          repo.inviteCreator(organizationId: 'org-a', creatorId: 'c-1'),
          throwsStateError,
        );
      },
    );

    testWidgets(
      'AgencyTalentScreen shows empty state when agency has no managed talent',
      (tester) async {
        final fakeAgencyRepo = FakeAgencyRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              agencyRepositoryProvider.overrideWithValue(fakeAgencyRepo),
              activeOrganizationIdProvider.overrideWith(
                (ref) async => 'org-123',
              ),
            ],
            child: const MaterialApp(home: AgencyTalentScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('No managed talent'), findsOneWidget);
      },
    );

    test(
      'getManagedTalent surfaces repository errors and recovers on retry',
      () async {
        final fakeAgencyRepo = FakeAgencyRepository();
        fakeAgencyRepo.nextError = Exception('Migration 0023 missing');

        await expectLater(
          fakeAgencyRepo.getManagedTalent(organizationId: 'org-123'),
          throwsException,
        );

        fakeAgencyRepo.nextError = null;
        final result = await fakeAgencyRepo.getManagedTalent(
          organizationId: 'org-123',
        );
        expect(result, isEmpty);
      },
    );
  });
}
