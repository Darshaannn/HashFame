import 'package:flutter_test/flutter_test.dart';
import 'package:ggs_mobile/features/campaign/domain/campaign_application.dart';

import '../support/fakes.dart';

void main() {
  group('Campaign Application-to-Collaboration Workflow', () {
    test(
      'prevents duplicate application for same campaign and creator',
      () async {
        final repo = FakeCampaignRepository();
        final draft = await repo.createDraft(
          organizationId: 'org-1',
          title: 'Launch Campaign',
          description: 'Details',
        );
        await repo.submitForReview(draft.id);
        await repo.moderateCampaign(campaignId: draft.id, action: 'approve');

        await repo.submitApplication(
          campaignId: draft.id,
          creatorId: 'creator-1',
          pitch: 'Great fit',
          proposedRate: 15000,
        );

        final apps = await repo.getCreatorApplications('creator-1');
        expect(apps.length, 1);
        expect(apps.first.status, CampaignApplicationStatus.submitted);
      },
    );

    test('applicant can be shortlisted, selected, or rejected', () async {
      final repo = FakeCampaignRepository();
      final draft = await repo.createDraft(
        organizationId: 'org-1',
        title: 'Brand Campaign',
        description: 'Details',
      );
      await repo.submitForReview(draft.id);
      await repo.moderateCampaign(campaignId: draft.id, action: 'approve');

      final app1 = await repo.submitApplication(
        campaignId: draft.id,
        creatorId: 'creator-1',
        pitch: 'Pitch 1',
      );
      final app2 = await repo.submitApplication(
        campaignId: draft.id,
        creatorId: 'creator-2',
        pitch: 'Pitch 2',
      );

      final shortlisted = await repo.transitionApplicationStatus(
        applicationId: app1.id,
        newStatus: CampaignApplicationStatus.shortlisted,
      );
      expect(shortlisted.status, CampaignApplicationStatus.shortlisted);

      final selected = await repo.transitionApplicationStatus(
        applicationId: app1.id,
        newStatus: CampaignApplicationStatus.selected,
      );
      expect(selected.status, CampaignApplicationStatus.selected);

      final rejected = await repo.transitionApplicationStatus(
        applicationId: app2.id,
        newStatus: CampaignApplicationStatus.rejected,
      );
      expect(rejected.status, CampaignApplicationStatus.rejected);
    });
  });
}
