import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ggs_mobile/core/config/app_config.dart';
import 'package:ggs_mobile/core/design_system/components.dart';
import 'package:ggs_mobile/features/workspace/domain/workspace.dart';
import 'package:ggs_mobile/features/workspace/domain/workspace_repository.dart';
import 'package:ggs_mobile/features/workspace/presentation/workspace_controller.dart';
import 'package:ggs_mobile/app/providers.dart';
import 'package:ggs_mobile/features/campaign/domain/campaign.dart';
import 'package:ggs_mobile/features/campaign/presentation/brand_campaigns_screen.dart';
import 'package:ggs_mobile/features/campaign/presentation/campaign_applicant_dashboard_screen.dart';
import 'package:ggs_mobile/features/campaign/presentation/campaign_creation_screen.dart';
import 'package:ggs_mobile/features/campaign/presentation/campaign_detail_screen.dart';
import 'package:ggs_mobile/features/campaign/presentation/creator_applications_screen.dart';
import 'package:ggs_mobile/features/campaign/presentation/creator_opportunities_screen.dart';

import '../support/fakes.dart';

class _TestWorkspaceRepository implements WorkspaceRepository {
  @override
  Future<List<WorkspaceMembership>> fetchActiveMemberships(
    String accountId,
  ) async {
    return const [
      WorkspaceMembership(
        organizationId: '11111111-1111-4111-8111-111111111111',
        name: 'Test Brand Workspace',
        type: 'brand',
        role: 'owner',
      ),
    ];
  }

  @override
  Future<String> createOrganization({
    required String type,
    required String name,
    String? websiteDomain,
    required String idempotencyKey,
  }) async {
    return '11111111-1111-4111-8111-111111111111';
  }
}

void main() {
  FlutterSecureStorage.setMockInitialValues({});
  late FakeCampaignRepository campaignRepo;
  late FakeReferenceDataRepository refDataRepo;

  setUp(() {
    campaignRepo = FakeCampaignRepository();
    refDataRepo = FakeReferenceDataRepository();
  });

  Widget buildTestWidget(Widget child) {
    final auth = FakeAuth()..id = '11111111-1111-4111-8111-111111111111';
    final accounts = FakeAccounts()..account = sampleAccount();
    return ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        accountRepositoryProvider.overrideWithValue(accounts),
        campaignRepositoryProvider.overrideWithValue(campaignRepo),
        referenceDataRepositoryProvider.overrideWithValue(refDataRepo),
        creatorRepositoryProvider.overrideWithValue(FakeCreatorRepository()),
        brandRepositoryProvider.overrideWithValue(FakeBrandRepository()),
        configProvider.overrideWithValue(
          const AppConfig(
            environment: AppEnvironment.local,
            name: 'Local',
            supabaseUrl: 'https://example.supabase.co',
            publishableKey: 'anon',
            redirectUrl: 'ggs://auth',
            supportUrl: 'https://example.com/support',
          ),
        ),
        workspaceRepositoryProvider.overrideWithValue(
          _TestWorkspaceRepository(),
        ),
        sharedActiveOrganizationIdProvider.overrideWithValue(
          '11111111-1111-4111-8111-111111111111',
        ),
      ],
      child: MaterialApp(home: child),
    );
  }

  group('Campaign Marketplace Widget Tests', () {
    testWidgets(
      'CreatorOpportunitiesScreen displays live campaigns and filter button',
      (tester) async {
        final draft = await campaignRepo.createDraft(
          organizationId: 'org_1',
          title: 'Summer Fashion Lookbook',
          description: 'Create 2 reels showcasing summer collection',
          compensationType: CampaignCompensationType.paid,
          currency: 'INR',
          budgetMin: 12000,
          budgetMax: 18000,
          creatorSlots: 4,
          categoryIds: const ['Fashion & Style'],
          applicationDeadline: DateTime.now().add(const Duration(days: 5)),
        );

        // Moderate to live in fake repo
        await campaignRepo.submitForReview(draft.id);
        await campaignRepo.moderateCampaign(
          campaignId: draft.id,
          action: 'approve',
        );

        await tester.pumpWidget(
          buildTestWidget(const CreatorOpportunitiesScreen()),
        );
        await tester.pumpAndSettle();

        expect(find.text('Discover Work'), findsOneWidget);
        expect(find.text('Summer Fashion Lookbook'), findsOneWidget);
        expect(find.byIcon(Icons.filter_list), findsOneWidget);
      },
    );

    testWidgets(
      'CampaignDetailScreen renders campaign brief, deliverables, usage rights, and apply button',
      (tester) async {
        final campaign = await campaignRepo.createDraft(
          organizationId: 'org_1',
          title: 'Tech Unboxing Campaign',
          objective: 'Promote new flagship smartphone launch',
          description: 'Looking for 3 tech reviewers for comprehensive unboxing & first impressions.',
          compensationType: CampaignCompensationType.paid,
          currency: 'INR',
          budgetMin: 20000,
          budgetMax: 35000,
          creatorSlots: 3,
          categoryIds: const ['Technology & Gadgets'],
          applicationDeadline: DateTime.now().add(const Duration(days: 7)),
          contentDeadline: DateTime.now().add(const Duration(days: 14)),
          deliverables: const [
            CampaignDeliverable(
              id: 'del_1',
              campaignId: 'camp_detail_1',
              deliverableType: CampaignDeliverableType.youtubeVideo,
              platform: 'YouTube',
              quantity: 1,
              description: 'Dedicated 8-10 min review video with buy links in description',
            ),
          ],
          usageRights: const CampaignUsageRights(
            organicRepostingAllowed: true,
            paidUsageRequired: true,
            usageDurationMonths: 6,
            contentApprovalRequired: true,
            disclosureRequired: true,
          ),
        );
        await campaignRepo.submitForReview(campaign.id);
        await campaignRepo.moderateCampaign(
          campaignId: campaign.id,
          action: 'approve',
        );

        await tester.pumpWidget(
          buildTestWidget(CampaignDetailScreen(campaignId: campaign.id)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Tech Unboxing Campaign'), findsAtLeastNWidgets(1));
        expect(find.text('₹20000 - ₹35000'), findsOneWidget);
        expect(find.text('YouTube Dedicated Video (x1)'), findsOneWidget);
        expect(find.text('Paid Ad Usage Required'), findsOneWidget);
        expect(find.text('Apply for Campaign'), findsOneWidget);
      },
    );

    testWidgets(
      'CreatorApplicationsScreen displays submitted application with status tag',
      (tester) async {
        final camp = await campaignRepo.createDraft(
          organizationId: 'org_1',
          title: 'Skincare Routine Video',
          description: 'Skincare review',
        );
        await campaignRepo.submitForReview(camp.id);
        await campaignRepo.moderateCampaign(
          campaignId: camp.id,
          action: 'approve',
        );

        await campaignRepo.submitApplication(
          campaignId: camp.id,
          creatorId: '11111111-1111-4111-8111-111111111111',
          pitch: 'I have tested your brand for 2 years and my audience loves beauty tips!',
          proposedRate: 15000,
        );

        await tester.pumpWidget(
          buildTestWidget(const CreatorApplicationsScreen()),
        );
        await tester.pumpAndSettle();

        expect(find.text('My Applications'), findsOneWidget);
        expect(find.text('Skincare Routine Video'), findsOneWidget);
        expect(find.text('Submitted'), findsOneWidget);
      },
    );

    testWidgets(
      'CampaignCreationScreen renders multi-step creation form with steps and navigation',
      (tester) async {
        await tester.pumpWidget(
          buildTestWidget(const CampaignCreationScreen()),
        );
        await tester.pumpAndSettle();

        expect(find.text('Create Campaign'), findsOneWidget);
        expect(find.text('Step 1 of 3: Campaign Details'), findsOneWidget);
        expect(find.text('Campaign Title *'), findsOneWidget);
        expect(find.text('Save Draft'), findsOneWidget);

        // Navigate through all 3 stages
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(find.text('Step 2 of 3: Deliverables & Budget'), findsOneWidget);

        // Continue without deliverables is blocked on Step 2
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(find.text('Step 2 of 3: Deliverables & Budget'), findsOneWidget);

        // Add a valid deliverable through the UI
        await tester.tap(find.text('Add Deliverable'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Add Deliverable'));
        await tester.pumpAndSettle();
        expect(find.text('Deliverables (1)'), findsOneWidget);

        // Wait for the SnackBar to dismiss so Continue is not obscured
        await tester.pumpAndSettle(const Duration(seconds: 5));
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(find.text('Step 3 of 3: Review & Submit'), findsOneWidget);
        expect(find.text('Submit for Review'), findsOneWidget);

        // Invalid submission without title shows validation error
        await tester.tap(find.text('Submit for Review'));
        await tester.pumpAndSettle();
        expect(
          find.text('Title must be between 3 and 150 characters.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('CampaignCreationScreen adds deliverable and saves draft', (
      tester,
    ) async {
      await tester.pumpWidget(buildTestWidget(const CampaignCreationScreen()));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextField).at(0),
        'Monsoon Launch Campaign',
      );
      await tester.enterText(
        find.byType(TextField).at(2),
        'Create high-energy launch reels for our new collection.',
      );

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add Deliverable'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Add Deliverable'));
      await tester.pumpAndSettle();

      expect(find.text('Deliverables (1)'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Budget Min'),
        '10000',
      );
      await tester.tap(find.text('Save Draft'));
      await tester.pumpAndSettle();
      expect(find.text('Campaign draft saved.'), findsOneWidget);
    });

    testWidgets(
      'CampaignCreationScreen preserves 100 slots, multiple deliverables, custom format on reopen, and submits',
      (tester) async {
        final draft = await campaignRepo.createDraft(
          organizationId: '11111111-1111-4111-8111-111111111111',
          title: 'Reopened Draft',
          description: 'Detailed campaign description for reopening.',
          creatorSlots: 100,
          budgetMin: 15000,
          deliverables: const [
            CampaignDeliverable(
              id: 'd1',
              campaignId: 'c1',
              deliverableType: CampaignDeliverableType.instagramReel,
              platform: 'Instagram',
              quantity: 2,
            ),
            CampaignDeliverable(
              id: 'd2',
              campaignId: 'c1',
              deliverableType: CampaignDeliverableType.other,
              platform: 'LinkedIn',
              quantity: 1,
              description: '[Carousels] B2B launch deck',
            ),
          ],
        );

        await tester.pumpWidget(
          buildTestWidget(CampaignCreationScreen(draftCampaignId: draft.id)),
        );
        await tester.pumpAndSettle();

        expect(find.text('100'), findsOneWidget);

        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(find.text('Deliverables (2)'), findsOneWidget);
        expect(find.textContaining('LinkedIn Carousels'), findsOneWidget);

        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Submit for Review'));
        await tester.pumpAndSettle();

        final updated = await campaignRepo.getCampaign(draft.id);
        expect(updated.status, CampaignStatus.pendingReview);
        expect(updated.creatorSlots, 100);
        expect(updated.deliverables.length, 2);
      },
    );

    testWidgets(
      'CampaignCreationScreen failed save shows error without false success and description edit marks dirty',
      (tester) async {
        await tester.pumpWidget(
          buildTestWidget(const CampaignCreationScreen()),
        );
        await tester.pumpAndSettle();

        // Edit only description
        await tester.enterText(
          find.byType(TextField).at(2),
          'Only description edited here.',
        );
        await tester.pump();
        final guard = tester.widget<GGFormExitGuard>(
          find.byType(GGFormExitGuard),
        );
        expect(guard.hasUnsavedChanges, isTrue);

        // Save without title fails validation without showing success
        await tester.tap(find.text('Save Draft'));
        await tester.pumpAndSettle();
        expect(
          find.text('Campaign title and description are required.'),
          findsOneWidget,
        );
        expect(find.text('Campaign draft saved.'), findsNothing);
      },
    );

    testWidgets('BrandCampaignsScreen renders campaign listings and tabs', (
      tester,
    ) async {
      await campaignRepo.createDraft(
        organizationId: '11111111-1111-4111-8111-111111111111',
        title: 'Brand Showcase Q3',
        description: 'Brand showcase',
      );

      await tester.pumpWidget(buildTestWidget(const BrandCampaignsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Brand Campaigns'), findsOneWidget);
      expect(find.text('Brand Showcase Q3'), findsOneWidget);
      expect(find.text('New Campaign'), findsAtLeastNWidgets(1));
    });

    testWidgets(
      'CampaignApplicantDashboardScreen renders applicant cards and review actions',
      (tester) async {
        final campaign = await campaignRepo.createDraft(
          organizationId: 'org_1',
          title: 'Organic Food Launch',
          description: 'Organic food launch',
          creatorSlots: 2,
        );
        await campaignRepo.submitForReview(campaign.id);
        await campaignRepo.moderateCampaign(
          campaignId: campaign.id,
          action: 'approve',
        );

        await campaignRepo.submitApplication(
          campaignId: campaign.id,
          creatorId: 'creator_99',
          pitch: 'Experienced health foodie influencer.',
          proposedRate: 10000,
        );

        await tester.pumpWidget(
          buildTestWidget(
            CampaignApplicantDashboardScreen(campaignId: campaign.id),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Applicants'), findsAtLeastNWidgets(1));
        expect(find.text('Slots Filled: 0 / 2'), findsOneWidget);
        expect(find.text('Creator creator_99'), findsOneWidget);
        expect(find.text('Shortlist'), findsOneWidget);
        expect(find.text('Select'), findsOneWidget);
      },
    );
  });
}
