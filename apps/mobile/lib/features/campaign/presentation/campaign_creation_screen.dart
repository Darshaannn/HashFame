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
  bool _hasUnsavedChanges = false;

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
  CampaignUsageRights _usageRights = const CampaignUsageRights();
  DateTime? _appDeadline;
  DateTime? _contentDeadline;

  static const _platforms = [
    'Instagram',
    'YouTube',
    'Facebook',
    'LinkedIn',
    'X (Twitter)',
    'Other',
  ];

  static const _formatsByPlatform = <String, List<String>>{
    'Instagram': ['Reels', 'Stories', 'Posts', 'Carousels', 'UGC', 'Custom'],
    'YouTube': ['Shorts', 'Videos', 'Integrations', 'UGC', 'Custom'],
    'Facebook': ['Reels', 'Posts', 'Stories', 'Videos', 'Custom'],
    'LinkedIn': ['Posts', 'Carousels', 'Videos', 'Custom'],
    'X (Twitter)': ['Posts', 'Videos', 'Custom'],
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

  CampaignDeliverableType _mapToDeliverableType(
    String platform,
    String format,
  ) {
    if (platform == 'Instagram') {
      if (format == 'Reels') return CampaignDeliverableType.instagramReel;
      if (format == 'Stories') return CampaignDeliverableType.instagramStory;
      if (format == 'Posts') return CampaignDeliverableType.instagramPost;
    } else if (platform == 'YouTube') {
      if (format == 'Videos') return CampaignDeliverableType.youtubeVideo;
      if (format == 'Integrations') {
        return CampaignDeliverableType.youtubeIntegration;
      }
      if (format == 'Shorts') return CampaignDeliverableType.youtubeShort;
    }
    if (format == 'UGC') return CampaignDeliverableType.ugcVideo;
    return CampaignDeliverableType.other;
  }

  String _formatFromDeliverable(CampaignDeliverable d) {
    switch (d.deliverableType) {
      case CampaignDeliverableType.instagramReel:
        return 'Reels';
      case CampaignDeliverableType.instagramStory:
        return 'Stories';
      case CampaignDeliverableType.instagramPost:
        return 'Posts';
      case CampaignDeliverableType.youtubeVideo:
        return 'Videos';
      case CampaignDeliverableType.youtubeIntegration:
        return 'Integrations';
      case CampaignDeliverableType.youtubeShort:
        return 'Shorts';
      case CampaignDeliverableType.ugcVideo:
        return 'UGC';
      case CampaignDeliverableType.other:
        final desc = d.description ?? '';
        final match = RegExp(r'^\[([^\]]+)\]').firstMatch(desc);
        return match?.group(1) ?? 'Custom';
    }
  }

  String _specsFromDeliverable(CampaignDeliverable d) {
    final desc = d.description ?? '';
    if (d.deliverableType == CampaignDeliverableType.other) {
      return desc.replaceFirst(RegExp(r'^\[[^\]]+\]\s*'), '');
    }
    return desc;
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
        _usageRights = campaign.usageRights;
        _appDeadline = campaign.applicationDeadline;
        _contentDeadline = campaign.contentDeadline;
        _hasUnsavedChanges = false;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(mapFailure(e).message)));
    }
  }

  void _markDirty() {
    if (!_hasUnsavedChanges) {
      setState(() => _hasUnsavedChanges = true);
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
    final slots = int.tryParse(_slotsController.text.trim());
    if (slots == null || slots < 1 || slots > 1000) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Creator slots must be between 1 and 1000.'),
        ),
      );
      return false;
    }
    final budgetMin = double.tryParse(_budgetMinController.text.trim());
    final budgetMax = double.tryParse(_budgetMaxController.text.trim());
    final barterDesc = _barterDescController.text.trim();
    if (_compensationType == CampaignCompensationType.paid &&
        (budgetMin == null || budgetMin <= 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Paid campaigns require a valid minimum budget.'),
        ),
      );
      return false;
    }
    if (_compensationType != CampaignCompensationType.paid &&
        barterDesc.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Barter campaigns require a barter description.'),
        ),
      );
      return false;
    }

    setState(() => _isSaving = true);
    try {
      final repo = ref.read(campaignRepositoryProvider);
      final minFollowers = int.tryParse(_minFollowersController.text.trim());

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
          barterDescription: barterDesc.isEmpty ? null : barterDesc,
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
          usageRights: _usageRights,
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
          barterDescription: barterDesc.isEmpty ? null : barterDesc,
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
          usageRights: _usageRights,
          deliverables: List<CampaignDeliverable>.from(_deliverables),
        );
      }

      _hasUnsavedChanges = false;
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
    if (_isSubmitting || _isSaving) return;
    final title = _titleController.text.trim();
    final desc = _descriptionController.text.trim();
    final slots = int.tryParse(_slotsController.text.trim());
    final budgetMin = double.tryParse(_budgetMinController.text.trim());
    final budgetMax = double.tryParse(_budgetMaxController.text.trim());
    final barter = _barterDescController.text.trim();

    String? error;
    if (title.length < 3 || title.length > 150) {
      error = 'Title must be between 3 and 150 characters.';
    } else if (desc.length < 10 || desc.length > 5000) {
      error = 'Description must be between 10 and 5000 characters.';
    } else if (slots == null || slots < 1 || slots > 1000) {
      error = 'Creator slots must be between 1 and 1000.';
    } else if (_deliverables.isEmpty) {
      error = 'Add at least one deliverable before submitting.';
    } else if (_deliverables.any((d) => d.quantity < 1 || d.quantity > 50)) {
      error = 'Deliverable quantity must be between 1 and 50.';
    } else if (budgetMin != null &&
        budgetMax != null &&
        budgetMax < budgetMin) {
      error = 'Maximum budget cannot be below minimum budget.';
    } else if (_compensationType == CampaignCompensationType.paidAndBarter &&
        (budgetMin == null || budgetMin <= 0 || barter.isEmpty)) {
      error = 'Paid + Barter requires both minimum budget and barter details.';
    } else if (_appDeadline != null &&
        _contentDeadline != null &&
        !_contentDeadline!.isAfter(_appDeadline!)) {
      error = 'Content deadline must be after application deadline.';
    }

    if (error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
      return;
    }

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

  Future<void> _pickDeadline(bool isApplication) async {
    final now = DateTime.now();
    final initial =
        (isApplication ? _appDeadline : _contentDeadline) ??
        now.add(Duration(days: isApplication ? 7 : 21));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _hasUnsavedChanges = true;
      if (isApplication) {
        _appDeadline = picked;
      } else {
        _contentDeadline = picked;
      }
    });
  }

  void _openDeliverableEditor({int? index}) {
    final existing = index != null ? _deliverables[index] : null;
    var platform = existing != null && _platforms.contains(existing.platform)
        ? existing.platform
        : 'Instagram';
    var formats = _formatsByPlatform[platform] ?? const ['Custom'];
    var format = existing != null
        ? _formatFromDeliverable(existing)
        : formats.first;
    if (!formats.contains(format)) format = formats.first;
    final qtyController = TextEditingController(
      text: (existing?.quantity ?? 1).toString(),
    );
    final specsController = TextEditingController(
      text: existing != null ? _specsFromDeliverable(existing) : '',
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
                  decoration: const InputDecoration(
                    labelText: 'Quantity (1–50)',
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: specsController,
                  maxLines: 2,
                  maxLength: 450,
                  decoration: const InputDecoration(
                    labelText: 'Specifications / Notes',
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                AppButton(
                  label: index == null ? 'Add Deliverable' : 'Save Deliverable',
                  onPressed: () {
                    final qty = int.tryParse(qtyController.text.trim());
                    if (qty == null || qty < 1 || qty > 50) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Deliverable quantity must be between 1 and 50.',
                          ),
                        ),
                      );
                      return;
                    }
                    final specs = specsController.text.trim();
                    final type = _mapToDeliverableType(platform, format);
                    final encodedDesc = type == CampaignDeliverableType.other
                        ? (specs.isEmpty ? '[$format]' : '[$format] $specs')
                        : (specs.isEmpty ? null : specs);
                    if (encodedDesc != null && encodedDesc.length > 500) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Specifications exceed 500 character limit.',
                          ),
                        ),
                      );
                      return;
                    }
                    final item = CampaignDeliverable(
                      id: existing?.id ?? '',
                      campaignId: _savedCampaignId ?? '',
                      deliverableType: type,
                      platform: platform,
                      quantity: qty,
                      description: encodedDesc,
                    );
                    setState(() {
                      if (index == null) {
                        _deliverables.add(item);
                      } else {
                        _deliverables[index] = item;
                      }
                    });
                    _markDirty();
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

    return GGFormExitGuard(
      hasUnsavedChanges: _hasUnsavedChanges,
      child: Scaffold(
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
                      backgroundColor: AppColors.burgundy.withValues(
                        alpha: 0.15,
                      ),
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
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final backButton = OutlinedButton(
                      onPressed: () => setState(() => _currentStage--),
                      child: const Text('Back'),
                    );
                    final primaryButton = _currentStage < 2
                        ? AppButton(
                            label: 'Continue',
                            onPressed: () {
                              if (_currentStage == 1 && _deliverables.isEmpty) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Add at least one deliverable before continuing to review.',
                                    ),
                                  ),
                                );
                                return;
                              }
                              setState(() => _currentStage++);
                            },
                          )
                        : AppButton(
                            label: _isSubmitting
                                ? 'Submitting...'
                                : 'Submit for Review',
                            onPressed: (_isSubmitting || _isSaving)
                                ? null
                                : _submitForReview,
                          );

                    if (_currentStage > 0 && constraints.maxWidth < 360) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          primaryButton,
                          const SizedBox(height: AppSpacing.sm),
                          backButton,
                        ],
                      );
                    }

                    return Row(
                      children: [
                        if (_currentStage > 0) Expanded(child: backButton),
                        if (_currentStage > 0)
                          const SizedBox(width: AppSpacing.md),
                        Expanded(child: primaryButton),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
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
          onChanged: (_) => _markDirty(),
          decoration: const InputDecoration(labelText: 'Campaign Title *'),
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          controller: _objectiveController,
          onChanged: (_) => _markDirty(),
          decoration: const InputDecoration(labelText: 'Campaign Objective'),
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          controller: _descriptionController,
          maxLines: 3,
          onChanged: (_) => _markDirty(),
          decoration: const InputDecoration(labelText: 'Description *'),
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          controller: _slotsController,
          keyboardType: TextInputType.number,
          onChanged: (_) => _markDirty(),
          decoration: const InputDecoration(labelText: 'Creator Slots'),
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _cityController,
                onChanged: (_) => _markDirty(),
                decoration: const InputDecoration(labelText: 'Target City'),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: TextField(
                controller: _stateController,
                onChanged: (_) => _markDirty(),
                decoration: const InputDecoration(labelText: 'Target State'),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          controller: _minFollowersController,
          keyboardType: TextInputType.number,
          onChanged: (_) => _markDirty(),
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
                '${_deliverables[i].quantity}x ${_deliverables[i].platform} ${_formatFromDeliverable(_deliverables[i])}',
              ),
              subtitle: _specsFromDeliverable(_deliverables[i]).isNotEmpty
                  ? Text(_specsFromDeliverable(_deliverables[i]))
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
                    onPressed: () => setState(() {
                      _hasUnsavedChanges = true;
                      _deliverables.removeAt(i);
                    }),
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
              .map((t) => DropdownMenuItem(value: t, child: Text(t.label)))
              .toList(),
          onChanged: (val) {
            if (val != null) {
              setState(() {
                _hasUnsavedChanges = true;
                _compensationType = val;
              });
            }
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
                  onChanged: (_) => _markDirty(),
                  decoration: const InputDecoration(labelText: 'Budget Min'),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: TextField(
                  controller: _budgetMaxController,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => _markDirty(),
                  decoration: const InputDecoration(labelText: 'Budget Max'),
                ),
              ),
            ],
          ),
        if (_compensationType != CampaignCompensationType.paid) ...[
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _barterDescController,
            onChanged: (_) => _markDirty(),
            decoration: const InputDecoration(labelText: 'Barter Description'),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Application Deadline'),
          subtitle: Text(
            _appDeadline != null
                ? _appDeadline!.toIso8601String().split('T').first
                : 'Not set',
          ),
          trailing: TextButton(
            onPressed: () => _pickDeadline(true),
            child: const Text('Select Date'),
          ),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Content Deadline'),
          subtitle: Text(
            _contentDeadline != null
                ? _contentDeadline!.toIso8601String().split('T').first
                : 'Not set',
          ),
          trailing: TextButton(
            onPressed: () => _pickDeadline(false),
            child: const Text('Select Date'),
          ),
        ),
        CheckboxListTile(
          value: _usageRights.organicRepostingAllowed,
          title: const Text('Organic Reposting Allowed'),
          onChanged: (v) => setState(() {
            _hasUnsavedChanges = true;
            _usageRights = _usageRights.copyWith(
              organicRepostingAllowed: v ?? true,
            );
          }),
        ),
        CheckboxListTile(
          value: _usageRights.paidUsageRequired,
          title: const Text('Paid Usage Rights'),
          onChanged: (v) => setState(() {
            _hasUnsavedChanges = true;
            _usageRights = _usageRights.copyWith(paidUsageRequired: v ?? false);
          }),
        ),
        CheckboxListTile(
          value: _usageRights.whitelistingRequired,
          title: const Text('Whitelisting Allowed'),
          onChanged: (v) => setState(() {
            _hasUnsavedChanges = true;
            _usageRights = _usageRights.copyWith(
              whitelistingRequired: v ?? false,
            );
          }),
        ),
        CheckboxListTile(
          value: _usageRights.contentApprovalRequired,
          title: const Text('Content Approval Required'),
          onChanged: (v) => setState(() {
            _hasUnsavedChanges = true;
            _usageRights = _usageRights.copyWith(
              contentApprovalRequired: v ?? true,
            );
          }),
        ),
        CheckboxListTile(
          value: _usageRights.disclosureRequired,
          title: const Text('Disclosure Required'),
          onChanged: (v) => setState(() {
            _hasUnsavedChanges = true;
            _usageRights = _usageRights.copyWith(disclosureRequired: v ?? true);
          }),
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
          subtitle: Text(
            '${_descriptionController.text.trim()}\nSlots: ${_slotsController.text} • City: ${_cityController.text.trim().isEmpty ? 'Any' : _cityController.text.trim()} • Min Followers: ${_minFollowersController.text.trim().isEmpty ? 'Any' : _minFollowersController.text.trim()}',
          ),
          trailing: TextButton(
            onPressed: () => setState(() => _currentStage = 0),
            child: const Text('Edit Details'),
          ),
        ),
        const Divider(),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('Deliverables (${_deliverables.length})'),
          subtitle: Text(
            _deliverables.isEmpty
                ? 'None added'
                : _deliverables
                      .map(
                        (d) =>
                            '${d.quantity}x ${d.platform} ${_formatFromDeliverable(d)}${_specsFromDeliverable(d).isNotEmpty ? ' (${_specsFromDeliverable(d)})' : ''}',
                      )
                      .join('\n'),
          ),
          trailing: TextButton(
            onPressed: () => setState(() => _currentStage = 1),
            child: const Text('Edit Deliverables'),
          ),
        ),
        const Divider(),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('Compensation: ${_compensationType.label}'),
          subtitle: Text(
            'Budget: ${_formatBudgetSummary()}'
            '${_barterDescController.text.trim().isNotEmpty ? ' • Barter: ${_barterDescController.text.trim()}' : ''}\n'
            'Application Deadline: ${_appDeadline?.toIso8601String().split('T').first ?? 'Not set'}\n'
            'Content Deadline: ${_contentDeadline?.toIso8601String().split('T').first ?? 'Not set'}\n'
            'Usage Rights: ${_formatUsageRightsSummary()}',
          ),
        ),
      ],
    );
  }

  String _formatInr(String raw) {
    final cleaned = raw.trim().replaceAll(',', '');
    final value = int.tryParse(cleaned);
    if (value == null) return '₹$raw';
    final s = value.toString();
    if (s.length <= 3) return '₹$s';
    final lastThree = s.substring(s.length - 3);
    final rest = s.substring(0, s.length - 3);
    final buf = StringBuffer();
    for (var i = 0; i < rest.length; i++) {
      if (i > 0 && (rest.length - i) % 2 == 0) buf.write(',');
      buf.write(rest[i]);
    }
    return '₹$buf,$lastThree';
  }

  String _formatBudgetSummary() {
    final min = _budgetMinController.text.trim();
    final max = _budgetMaxController.text.trim();
    if (min.isEmpty && max.isEmpty) return 'Not specified';
    if (min.isNotEmpty && max.isNotEmpty) {
      return '${_formatInr(min)} – ${_formatInr(max)}';
    }
    if (min.isNotEmpty) return '${_formatInr(min)}+';
    return 'Up to ${_formatInr(max)}';
  }

  String _formatUsageRightsSummary() {
    final items = <String>[
      if (_usageRights.organicRepostingAllowed) 'Organic Reposting',
      if (_usageRights.paidUsageRequired) 'Paid Usage Rights',
      if (_usageRights.whitelistingRequired) 'Whitelisting',
      if (_usageRights.contentApprovalRequired) 'Content Approval',
      if (_usageRights.disclosureRequired) 'Disclosure Required',
    ];
    return items.isEmpty ? 'None selected' : items.join(', ');
  }
}
