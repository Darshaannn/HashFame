import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/design_system/components.dart';
import '../../../core/design_system/tokens.dart';
import '../../../core/errors/app_failure.dart';
import '../../account/domain/account.dart';
import '../../auth/presentation/session_controller.dart';
import '../../workspace/presentation/create_workspace_form.dart';
import '../../workspace/presentation/workspace_controller.dart';
import '../../workspace/presentation/workspace_switcher.dart';
import '../domain/campaign.dart';
import 'campaign_controller.dart';

class BrandCampaignsScreen extends ConsumerWidget {
  const BrandCampaignsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(sessionProvider).snapshot?.account;
    final accountId = account?.id;
    final orgType = account?.primaryRoleLabel == ProfessionalRole.agency
        ? 'agency'
        : 'brand';
    if (accountId == null) {
      return const Scaffold(
        body: Center(child: Text('Account context required')),
      );
    }

    final orgIdAsync = ref.watch(activeOrganizationIdProvider);
    final orgId = orgIdAsync.value;
    if (orgIdAsync.isLoading) {
      return const Scaffold(body: Center(child: AppLoader()));
    }
    if (orgIdAsync.hasError) {
      return Scaffold(
        appBar: const GGPageAppBar(
          title: 'Brand Campaigns',
          fallbackPath: '/home/brand_marketer',
        ),
        body: Center(
          child: AppErrorState(
            message: mapFailure(orgIdAsync.error!).message,
            onRetry: () => ref.invalidate(workspaceControllerProvider),
          ),
        ),
      );
    }
    if (orgId == null) {
      return Scaffold(
        appBar: const GGPageAppBar(
          title: 'Brand Campaigns',
          fallbackPath: '/home/brand_marketer',
        ),
        body: CreateWorkspaceForm(
          organizationType: orgType,
          onCreated: (_) => ref.invalidate(activeOrganizationIdProvider),
        ),
      );
    }

    final campaignsAsync = ref.watch(organizationCampaignsProvider(orgId));

    return Scaffold(
      appBar: GGPageAppBar(
        title: 'Brand Campaigns',
        fallbackPath: '/home/brand_marketer',
        actions: [
          IconButton(
            icon: const Icon(Icons.swap_horiz),
            tooltip: 'Switch Workspace',
            onPressed: () {
              showModalBottomSheet<void>(
                context: context,
                builder: (_) => WorkspaceSwitcherSheet(defaultType: orgType),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: 'New Campaign',
            onPressed: () => context.push('/campaigns/new'),
          ),
        ],
      ),
      body: campaignsAsync.when(
        loading: () => const Center(child: AppLoader()),
        error: (e, _) => Center(
          child: AppErrorState(
            message: mapFailure(e).message,
            onRetry: () => ref.invalidate(organizationCampaignsProvider(orgId)),
          ),
        ),
        data: (campaigns) {
          if (campaigns.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const AppEmptyState(
                      title: 'No Campaigns Yet',
                      message: 'Create your first creator campaign to receive applications.',
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppButton(
                      label: 'New Campaign',
                      onPressed: () => context.push('/campaigns/new'),
                    ),
                  ],
                ),
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: () async =>
                ref.invalidate(organizationCampaignsProvider(accountId)),
            child: ListView.separated(
              padding: const EdgeInsets.all(AppSpacing.md),
              itemCount: campaigns.length,
              separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
              itemBuilder: (context, index) {
                final campaign = campaigns[index];
                final coverUrl = AppImages.getCampaignCover(campaign.title);

                return AppCard(
                  padding: EdgeInsets.zero,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppRadius.card),
                    onTap: () {
                      if (campaign.status == CampaignStatus.draft) {
                        context.push('/campaigns/${campaign.id}/edit');
                      } else {
                        context.push('/campaigns/${campaign.id}/applicants');
                      }
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(AppRadius.card),
                          ),
                          child: Stack(
                            children: [
                              SizedBox(
                                height: 100,
                                width: double.infinity,
                                child: Image.network(
                                  coverUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (context, error, stackTrace) =>
                                      Container(
                                        color: AppColors.black,
                                        child: const Center(
                                          child: Icon(
                                            Icons.campaign,
                                            color: Colors.white,
                                            size: 32,
                                          ),
                                        ),
                                      ),
                                ),
                              ),
                              Positioned(
                                top: 8,
                                right: 8,
                                child: AppBadge(label: campaign.status.label),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                campaign.title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                  color: AppColors.black,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  const Icon(
                                    Icons.group_outlined,
                                    size: 14,
                                    color: AppColors.muted,
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      '${campaign.creatorSlots} Slots • ${campaign.applicantCount} Applicants (${campaign.selectedCount} Selected)',
                                      style: const TextStyle(
                                        color: AppColors.muted,
                                        fontSize: 12,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  const Icon(
                                    Icons.payments_outlined,
                                    size: 14,
                                    color: AppColors.burgundy,
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      'Compensation: ${campaign.compensationType.label}',
                                      style: const TextStyle(
                                        color: AppColors.black,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/campaigns/new'),
        label: const Text('New Campaign'),
        icon: const Icon(Icons.add),
      ),
    );
  }
}
