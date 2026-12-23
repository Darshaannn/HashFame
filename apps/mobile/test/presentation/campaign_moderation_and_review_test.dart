import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ggs_mobile/app/providers.dart';
import 'package:ggs_mobile/features/account/domain/account.dart';
import 'package:ggs_mobile/features/auth/presentation/session_controller.dart';
import 'package:ggs_mobile/features/campaign/domain/campaign.dart';
import 'package:ggs_mobile/features/campaign/presentation/admin_campaign_moderation_screen.dart';

import '../support/fakes.dart';

void main() {
  testWidgets('Non-admin sees Admin access required', (tester) async {
    final fakeRepo = FakeCampaignRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          campaignRepositoryProvider.overrideWithValue(fakeRepo),
          sessionProvider.overrideWith(
            () => _FakeSessionNotifier(ProfessionalRole.brandMarketer),
          ),
        ],
        child: const MaterialApp(home: AdminCampaignModerationScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Admin access required'), findsOneWidget);
  });

  testWidgets('Admin can approve pending campaign', (tester) async {
    final fakeRepo = FakeCampaignRepository();
    final draft = await fakeRepo.createDraft(
      organizationId: 'org-1',
      title: 'Summer Launch',
      description: 'Summer campaign',
    );
    await fakeRepo.submitForReview(draft.id);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          campaignRepositoryProvider.overrideWithValue(fakeRepo),
          sessionProvider.overrideWith(
            () => _FakeSessionNotifier(ProfessionalRole.admin),
          ),
        ],
        child: const MaterialApp(home: AdminCampaignModerationScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Summer Launch'), findsOneWidget);
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();

    expect(fakeRepo.campaigns[draft.id]!.status, CampaignStatus.live);
    expect(find.text('No pending campaigns'), findsOneWidget);
  });
}

class _FakeSessionNotifier extends SessionController {
  _FakeSessionNotifier(this.role);
  final ProfessionalRole role;

  @override
  SessionState build() => SessionState(
    SessionPhase.ready,
    snapshot: AccountSnapshot(
      Account(
        id: 'user-1',
        primaryRoleLabel: role,
        accountState: AccountState.active,
        displayName: 'Test User',
        updatedAt: DateTime(2026),
      ),
      fetchedAt: DateTime(2026),
    ),
  );
}
