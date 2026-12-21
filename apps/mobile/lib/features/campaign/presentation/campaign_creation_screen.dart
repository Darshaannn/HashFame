import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../core/design_system/components.dart';
import '../../../core/design_system/tokens.dart';
import '../../../core/errors/app_failure.dart';
import '../../workspace/presentation/workspace_controller.dart';
import '../domain/campaign.dart';
import 'campaign_controller.dart';

class CampaignCreationScreen extends ConsumerStatefulWidget {
  const CampaignCreationScreen({super.key, this.draftCampaignId});

  final String? draftCampaignId;

  @override
  ConsumerState<CampaignCreationScreen> createState() =>
      _CampaignCreationScreenState();
}

class _CampaignCreationScreenState
    extends ConsumerState<CampaignCreationScreen> {
  int _currentStage = 0;
  String? _savedCampaignId;
  bool _isSaving = false;
  bool _isSubmitting = false;

  // Stage 1: Campaign Details
  final _titleController = TextEditingController();
  final _objectiveController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _slotsController = TextEditingController(text: '1');
  final _cityController = TextEditingController();
  final _stateController = TextEditingController();
  final _minFollowersController = TextEditingController();

  // Stage 2: Deliverables & Budget
  final List<CampaignDeliverable> _deliverables = [];
  CampaignCompensationType _compensationType = CampaignCompensationType.paid;
  final _budgetMinController = TextEditingController();
  final _budgetMaxController = TextEditingController();
  final _barterDescController = TextEditingController();
  bool _organicReposting = true;
  bool _paidUsage = false;
  bool _whitelisting = false;
  bool _contentApproval = true;
  bool _disclosureRequired = true;
  DateTime? _appDeadline;
  DateTime? _contentDeadline;

  static const _platforms = [
    'Instagram',
    'YouTube',
    'Facebook',
    'LinkedIn',
    'X',
    'Other',
  ];

  static const _formatsByPlatform = <String, List<String>>{
    'Instagram': ['Reels', 'Stories', 'Posts', 'Carousels', 'UGC', 'Custom'],
    'YouTube': ['Shorts', 'Videos', 'Integrations', 'UGC', 'Custom'],
    'Facebook': ['Reels', 'Posts', 'Stories', 'Videos', 'Custom'],
    'LinkedIn': ['Posts', 'Carousels', 'Videos', 'Custom'],
    'X': ['Posts', 'Videos', 'Custom'],
    'Other': ['UGC', 'Videos', 'Posts', 'Custom'],
  };

  @override
  void initState() {
    super.initState();
    _savedCampaignId = widget.draftCampaignId;
    if (_savedCampaignId != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _loadExistingCampaign(),
      );
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _objectiveController.dispose();
    _descriptionController.dispose();
    _slotsController.dispose();
    _cityController.dispose();
    _stateController.dispose();
    _minFollowersController.dispose();
    _budgetMinController.dispose();
    _budgetMaxController.dispose();
    _barterDescController.dispose();
    super.dispose();
  }

  Future<void> _loadExistingCampaign() async {
    try {
      final campaign = await ref
          .read(campaignRepositoryProvider)
          .getCampaign(_savedCampaignId!);
      if (!mounted) return;
      setState(() {
        _titleController.text = campaign.title;
        _objectiveController.text = campaign.objective ?? '';
        _descriptionController.text = campaign.description;
        _slotsController.text = campaign.creatorSlots.toString();
        _cityController.text = campaign.targetCity ?? '';
        _stateController.text = campaign.targetState ?? '';
        _minFollowersController.text = campaign.minFollowers?.toString() ?? '';
        _deliverables
          ..clear()
          ..addAll(campaign.deliverables);
        _compensationType = campaign.compensationType;
        _budgetMinController.text = campaign.budgetMin?.toString() ?? '';
        _budgetMaxController.text = campaign.budgetMax?.toString() ?? '';
        _barterDescController.text = campaign.barterDescription ?? '';
        _organicReposting = campaign.organicRepostingAllowed;
        _paidUsage = campaign.paidUsageAllowed;
        _whitelisting = campaign.whitelistingAllowed;
        _contentApproval = campaign.contentApprovalRequired;
        _disclosureRequired = campaign.disclosureRequired;
        _appDeadline = campaign.applicationDeadline;
        _contentDeadline = campaign.contentDeadline;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(mapFailure(e).message)));
    }
  }

  Future<bool> _persistDraft({bool showSuccess = true}) async {
    if (_isSaving) return false;
    final orgId = ref.read(sharedActiveOrganizationIdProvider);
    if (orgId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Select or create an active workspace first.'),
        ),
      );
      return false;
    }
    final title = _titleController.text.trim();
    final description = _descriptionController.text.trim();
    if (title.isEmpty || description.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Campaign title and description are required.'),
        ),
      );
      return false;
    }

    setState(() => _isSaving = true);
    try {
      final repo = ref.read(campaignRepositoryProvider);
      final slots = int.tryParse(_slotsController.text.trim()) ?? 1;
      final minFollowers = int.tryParse(_minFollowersController.text.trim());
      final budgetMin = double.tryParse(_budgetMinController.text.trim());
      final budgetMax = double.tryParse(_budgetMaxController.text.trim());

      if (_savedCampaignId == null) {
        final created = await repo.createDraft(
          organizationId: orgId,
          title: title,
          description: description,
          objective: _objectiveController.text.trim().isEmpty
              ? null
              : _objectiveController.text.trim(),
          compensationType: _compensationType,
          budgetMin: budgetMin,
          budgetMax: budgetMax,
          barterDescription: _barterDescController.text.trim().isEmpty
              ? null
              : _barterDescController.text.trim(),
          creatorSlots: slots,
          targetCity: _cityController.text.trim().isEmpty
              ? null
              : _cityController.text.trim(),
          targetState: _stateController.text.trim().isEmpty
              ? null
              : _stateController.text.trim(),
          minFollowers: minFollowers,
          applicationDeadline: _appDeadline,
          contentDeadline: _contentDeadline,
          organicRepostingAllowed: _organicReposting,
          paidUsageAllowed: _paidUsage,
          whitelistingAllowed: _whitelisting,
          contentApprovalRequired: _contentApproval,
          disclosureRequired: _disclosureRequired,
          deliverables: List<CampaignDeliverable>.from(_deliverables),
        );
        _savedCampaignId = created.id;
      } else {
        await repo.updateDraft(
          campaignId: _savedCampaignId!,
          title: title,
          description: description,
          objective: _objectiveController.text.trim().isEmpty
              ? null
              : _objectiveController.text.trim(),
          compensationType: _compensationType,
          budgetMin: budgetMin,
          budgetMax: budgetMax,
          barterDescription: _barterDescController.text.trim().isEmpty
              ? null
              : _barterDescController.text.trim(),
          creatorSlots: slots,
          targetCity: _cityController.text.trim().isEmpty
              ? null
              : _cityController.text.trim(),
          targetState: _stateController.text.trim().isEmpty
              ? null
              : _stateController.text.trim(),
          minFollowers: minFollowers,
          applicationDeadline: _appDeadline,
          contentDeadline: _contentDeadline,
          organicRepostingAllowed: _organicReposting,
          paidUsageAllowed: _paidUsage,
          whitelistingAllowed: _whitelisting,
          contentApprovalRequired: _contentApproval,
          disclosureRequired: _disclosureRequired,
          deliverables: List<CampaignDeliverable>.from(_deliverables),
        );
      }

      ref.invalidate(organizationCampaignsProvider(orgId));
      if (mounted && showSuccess) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Campaign draft saved.')));
      }
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(mapFailure(e).message)));
      }
      return false;
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _submitForReview() async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      final saved = await _persistDraft(showSuccess: false);
      if (!saved || _savedCampaignId == null) return;
      await ref
          .read(campaignRepositoryProvider)
          .submitForReview(_savedCampaignId!);
      final orgId = ref.read(sharedActiveOrganizationIdProvider);
      if (orgId != null) {
        ref.invalidate(organizationCampaignsProvider(orgId));
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Campaign submitted for review.')),
        );
        context.pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(mapFailure(e).message)));
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _openDeliverableEditor({int? index}) {
    final existing = index != null ? _deliverables[index] : null;
    var platform = existing?.platform ?? 'Instagram';
    var formats = _formatsByPlatform[platform] ?? const ['Custom'];
    var format = existing != null && formats.contains(existing.format)
        ? existing.format
        : formats.first;
    final qtyController = TextEditingController(
      text: (existing?.quantity ?? 1).toString(),
    );
    final specsController = TextEditingController(
      text: existing?.specifications ?? '',
    );

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: AppSpacing.lg,
            right: AppSpacing.lg,
            top: AppSpacing.lg,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + AppSpacing.lg,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  index == null ? 'Add Deliverable' : 'Edit Deliverable',
                  style: Theme.of(ctx).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: AppSpacing.md),
                DropdownButtonFormField<String>(
                  initialValue: platform,
                  decoration: const InputDecoration(labelText: 'Platform'),
                  items: _platforms
                      .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                      .toList(),
                  onChanged: (val) {
                    if (val == null) return;
                    setModalState(() {
                      platform = val;
                      formats =
                          _formatsByPlatform[platform] ?? const ['Custom'];
                      format = formats.first;
                    });
                  },
                ),
                const SizedBox(height: AppSpacing.md),
                DropdownButtonFormField<String>(
                  initialValue: format,
                  decoration: const InputDecoration(labelText: 'Format'),
                  items: formats
                      .map((f) => DropdownMenuItem(value: f, child: Text(f)))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) setModalState(() => format = val);
                  },
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: qtyController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Quantity'),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: specsController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Specifications / Notes',
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                AppButton(
                  label: index == null ? 'Add Deliverable' : 'Save Deliverable',
                  onPressed: () {
                    final item = CampaignDeliverable(
                      id: existing?.id ?? '',
                      campaignId: _savedCampaignId ?? '',
                      platform: platform,
                      format: format,
                      quantity: int.tryParse(qtyController.text.trim()) ?? 1,
                      specifications: specsController.text.trim().isEmpty
                          ? null
                          : specsController.text.trim(),
                    );
                    setState(() {
                      if (index == null) {
                        _deliverables.add(item);
                      } else {
                        _deliverables[index] = item;
                      }
                    });
                    Navigator.of(ctx).pop();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const stageTitles = [
      'Step 1 of 3: Campaign Details',
      'Step 2 of 3: Deliverables & Budget',
      'Step 3 of 3: Review & Submit',
    ];

    return Scaffold(
      appBar: GGPageAppBar(
        title: 'Create Campaign',
        fallbackPath: '/campaigns',
        actions: [
          TextButton(
            onPressed: _isSaving ? null : () => _persistDraft(),
            child: const Text('Save Draft'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    stageTitles[_currentStage],
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontFamily: AppTypography.khandFont,
                      fontWeight: FontWeight.w700,
                      color: AppColors.burgundy,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  LinearProgressIndicator(
                    value: (_currentStage + 1) / 3,
                    color: AppColors.burgundy,
                    backgroundColor: AppColors.burgundy.withValues(alpha: 0.15),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: switch (_currentStage) {
                  0 => _buildStage1(),
                  1 => _buildStage2(),
                  _ => _buildStage3(),
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                children: [
                  if (_currentStage > 0)
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => setState(() => _currentStage--),
                        child: const Text('Back'),
                      ),
                    ),
                  if (_currentStage > 0) const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: _currentStage < 2
                        ? AppButton(
                            label: 'Continue',
                            onPressed: () => setState(() => _currentStage++),
                          )
                        : AppButton(
                            label: _isSubmitting
                                ? 'Submitting...'
                                : 'Submit for Review',
                            onPressed: _isSubmitting ? null : _submitForReview,
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStage1() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _titleController,
          decoration: const InputDecoration(labelText: 'Campaign Title *'),
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          controller: _objectiveController,
          decoration: const InputDecoration(labelText: 'Campaign Objective'),
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          controller: _descriptionController,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Description *'),
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          controller: _slotsController,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Creator Slots'),
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _cityController,
                decoration: const InputDecoration(labelText: 'Target City'),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: TextField(
                controller: _stateController,
                decoration: const InputDecoration(labelText: 'Target State'),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          controller: _minFollowersController,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Min Followers'),
        ),
      ],
    );
  }

  Widget _buildStage2() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Deliverables (${_deliverables.length})',
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            TextButton.icon(
              onPressed: () => _openDeliverableEditor(),
              icon: const Icon(Icons.add),
              label: const Text('Add Deliverable'),
            ),
          ],
        ),
        for (var i = 0; i < _deliverables.length; i++)
          Card(
            child: ListTile(
              title: Text(
                '${_deliverables[i].quantity}x ${_deliverables[i].platform} ${_deliverables[i].format}',
              ),
              subtitle: _deliverables[i].specifications != null
                  ? Text(_deliverables[i].specifications!)
                  : null,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _openDeliverableEditor(index: i),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => setState(() => _deliverables.removeAt(i)),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        DropdownButtonFormField<CampaignCompensationType>(
          initialValue: _compensationType,
          decoration: const InputDecoration(labelText: 'Compensation Type'),
          items: CampaignCompensationType.values
              .map((t) => DropdownMenuItem(value: t, child: Text(t.name)))
              .toList(),
          onChanged: (val) {
            if (val != null) setState(() => _compensationType = val);
          },
        ),
        const SizedBox(height: AppSpacing.md),
        if (_compensationType != CampaignCompensationType.barter)
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _budgetMinController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Budget Min'),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: TextField(
                  controller: _budgetMaxController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Budget Max'),
                ),
              ),
            ],
          ),
        if (_compensationType != CampaignCompensationType.paid) ...[
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _barterDescController,
            decoration: const InputDecoration(labelText: 'Barter Description'),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        CheckboxListTile(
          value: _organicReposting,
          title: const Text('Organic Reposting Allowed'),
          onChanged: (v) => setState(() => _organicReposting = v ?? true),
        ),
        CheckboxListTile(
          value: _paidUsage,
          title: const Text('Paid Usage Rights'),
          onChanged: (v) => setState(() => _paidUsage = v ?? false),
        ),
        CheckboxListTile(
          value: _whitelisting,
          title: const Text('Whitelisting Allowed'),
          onChanged: (v) => setState(() => _whitelisting = v ?? false),
        ),
      ],
    );
  }

  Widget _buildStage3() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            _titleController.text.trim().isEmpty
                ? 'Untitled Campaign'
                : _titleController.text.trim(),
          ),
          subtitle: Text(_descriptionController.text.trim()),
          trailing: TextButton(
            onPressed: () => setState(() => _currentStage = 0),
            child: const Text('Edit Details'),
          ),
        ),
        const Divider(),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('Deliverables: ${_deliverables.length}'),
          subtitle: Text(
            'Compensation: ${_compensationType.name} • Slots: ${_slotsController.text}',
          ),
          trailing: TextButton(
            onPressed: () => setState(() => _currentStage = 1),
            child: const Text('Edit Deliverables'),
          ),
        ),
      ],
    );
  }
}
