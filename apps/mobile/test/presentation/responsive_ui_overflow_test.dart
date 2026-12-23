import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ggs_mobile/app/providers.dart';
import 'package:ggs_mobile/demo/demo_repositories.dart';
import 'package:ggs_mobile/demo/demo_store.dart';
import 'package:ggs_mobile/features/campaign/domain/campaign_application.dart';
import 'package:ggs_mobile/features/campaign/presentation/campaign_applicant_dashboard_screen.dart';
import 'package:ggs_mobile/features/campaign/presentation/campaign_creation_screen.dart';
import 'package:ggs_mobile/features/collaboration/presentation/collaboration_workspace_screen.dart';
import 'package:ggs_mobile/features/contact/presentation/widgets/contact_request_dialog.dart';

void main() {
  for (final width in [320.0, 360.0, 390.0, 412.0]) {
    for (final textScale in [1.0, 1.3]) {
      testWidgets(
        'ContactRequestDialog renders without overflow at width=$width textScale=$textScale',
        (tester) async {
          tester.view.physicalSize = Size(width, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(textScale)),
                  child: child!,
                ),
                home: const Scaffold(
                  body: ContactRequestDialog(
                    isRegistered: true,
                    recipientDisplayName: 'Test Creator',
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Brand Collaboration'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'CampaignApplicantDashboardScreen renders without overflow at width=$width textScale=$textScale',
        (tester) async {
          tester.view.physicalSize = Size(width, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final store = DemoStore.instance;
          final campaignId = store.campaigns.keys.first;
          store.applications['app_long_test'] = CampaignApplication(
            id: 'app_long_test',
            campaignId: campaignId,
            creatorId: 'creator_long_id',
            creatorDisplayName: 'Aarav Sharma Extremely Long Creator Display Name For Overflow Testing',
            pitch: 'Interested in collaborating on this campaign.',
            proposedRate: 25000,
            status: CampaignApplicationStatus.selected,
            createdAt: DateTime(2026, 12, 1),
          );

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                campaignRepositoryProvider.overrideWithValue(
                  DemoCampaignRepository(store),
                ),
                collaborationRepositoryProvider.overrideWithValue(
                  DemoCollaborationRepository(store),
                ),
              ],
              child: MaterialApp(
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(textScale)),
                  child: child!,
                ),
                home: CampaignApplicantDashboardScreen(campaignId: campaignId),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'CollaborationWorkspaceScreen renders without overflow at width=$width textScale=$textScale',
        (tester) async {
          tester.view.physicalSize = Size(width, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final store = DemoStore.instance;
          final collabId = store.collaborations.keys.first;

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                authRepositoryProvider.overrideWithValue(
                  DemoAuthRepository(store),
                ),
                collaborationRepositoryProvider.overrideWithValue(
                  DemoCollaborationRepository(store),
                ),
              ],
              child: MaterialApp(
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(textScale)),
                  child: child!,
                ),
                home: CollaborationWorkspaceScreen(collaborationId: collabId),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'CampaignCreationScreen renders without overflow at width=$width textScale=$textScale',
        (tester) async {
          tester.view.physicalSize = Size(width, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final store = DemoStore.instance;

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                campaignRepositoryProvider.overrideWithValue(
                  DemoCampaignRepository(store),
                ),
              ],
              child: MaterialApp(
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(textScale)),
                  child: child!,
                ),
                home: const CampaignCreationScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
