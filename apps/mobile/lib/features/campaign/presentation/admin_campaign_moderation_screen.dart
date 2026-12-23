import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/design_system/components.dart';
import '../../../core/design_system/tokens.dart';
import '../../account/domain/account.dart';
import '../../auth/presentation/session_controller.dart';
import '../domain/campaign.dart';

final pendingReviewCampaignsProvider =
    FutureProvider.autoDispose<List<Campaign>>((ref) {
      return ref.watch(campaignRepositoryProvider).getPendingReviewCampaigns();
    });

class AdminCampaignModerationScreen extends ConsumerStatefulWidget {
  const AdminCampaignModerationScreen({super.key});

  @override
  ConsumerState<AdminCampaignModerationScreen> createState() =>
      _AdminCampaignModerationScreenState();
}

class _AdminCampaignModerationScreenState
    extends ConsumerState<AdminCampaignModerationScreen> {
  String? _busyCampaignId;

  Future<void> _moderate(
    Campaign campaign, {
    required String action,
    String? reason,
  }) async {
    setState(() => _busyCampaignId = campaign.id);
    try {
      await ref
          .read(campaignRepositoryProvider)
          .moderateCampaign(
            campaignId: campaign.id,
            action: action,
            reason: reason,
          );
      ref.invalidate(pendingReviewCampaignsProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              action == 'approve'
                  ? 'Campaign approved and published.'
                  : 'Campaign rejected.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Moderation failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _busyCampaignId = null);
    }
  }

  Future<void> _promptReject(Campaign campaign) async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reject Campaign'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Rejection reason',
            border: OutlineInputBorder(),
          ),
          maxLines: 3,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Reject'),
          ),
        ],
      ),
    );
    if (reason != null && reason.isNotEmpty) {
      await _moderate(campaign, action: 'reject', reason: reason);
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(sessionProvider).snapshot?.account.primaryRoleLabel;
    if (role != ProfessionalRole.admin) {
      return const AppScaffold(
        title: 'Campaign Moderation',
        children: [
          AppEmptyState(
            title: 'Admin access required',
            message: 'Only authorized administrators can moderate campaigns.',
          ),
        ],
      );
    }

    final pendingAsync = ref.watch(pendingReviewCampaignsProvider);

    return AppScaffold(
      title: 'Campaign Moderation',
      children: [
        if (pendingAsync.isLoading)
          const AppSkeleton()
        else if (pendingAsync.hasError)
          AppEmptyState(
            title: 'Unable to load pending campaigns',
            message: 'Please check your connection and try again.',
            actionLabel: 'Retry',
            onAction: () => ref.invalidate(pendingReviewCampaignsProvider),
          )
        else if ((pendingAsync.value ?? const <Campaign>[]).isEmpty)
          const AppEmptyState(
            title: 'No pending campaigns',
            message: 'All submitted campaigns have been reviewed.',
          )
        else
          for (final campaign in pendingAsync.value!)
            Card(
              margin: const EdgeInsets.only(bottom: AppSpacing.md),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      campaign.title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      '${campaign.brandName ?? campaign.organizationId} • ${campaign.compensationType.label}',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(campaign.description),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'Deliverables: ${campaign.deliverables.length} • Slots: ${campaign.creatorSlots}',
                      style: const TextStyle(fontSize: 13),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        OutlinedButton(
                          onPressed: _busyCampaignId == campaign.id
                              ? null
                              : () => _promptReject(campaign),
                          child: const Text('Reject'),
                        ),
                        ElevatedButton(
                          onPressed: _busyCampaignId == campaign.id
                              ? null
                              : () => _moderate(campaign, action: 'approve'),
                          child: const Text('Approve'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}
