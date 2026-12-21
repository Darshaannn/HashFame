import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/design_system/components.dart';
import '../../../core/design_system/tokens.dart';
import '../../../core/errors/app_failure.dart';
import 'workspace_controller.dart';

class CreateWorkspaceForm extends ConsumerStatefulWidget {
  const CreateWorkspaceForm({
    super.key,
    required this.organizationType,
    this.onCreated,
  });

  final String organizationType; // 'brand' | 'agency'
  final ValueChanged<String>? onCreated;

  @override
  ConsumerState<CreateWorkspaceForm> createState() =>
      _CreateWorkspaceFormState();
}

class _CreateWorkspaceFormState extends ConsumerState<CreateWorkspaceForm> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _domainController = TextEditingController();
  late String _idempotencyKey;
  bool _submitting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _idempotencyKey = const Uuid().v4();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _domainController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _submitting) return;
    setState(() {
      _submitting = true;
      _errorMessage = null;
    });
    try {
      final orgId =
          await ref.read(workspaceControllerProvider.notifier).createWorkspace(
                type: widget.organizationType,
                name: _nameController.text,
                websiteDomain: _domainController.text,
                idempotencyKey: _idempotencyKey,
              );
      if (mounted) {
        widget.onCreated?.call(orgId);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = mapFailure(e).message;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.organizationType == 'agency' ? 'Agency' : 'Brand';
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Create $label Workspace',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Set up your $label organization to manage campaigns, shortlists, and collaborations.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                ),
                const SizedBox(height: AppSpacing.lg),
                TextFormField(
                  controller: _nameController,
                  decoration: InputDecoration(
                    labelText: '$label Name',
                    hintText: 'e.g. Acme Studios',
                  ),
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => _idempotencyKey = const Uuid().v4(),
                  validator: (value) {
                    if (value == null || value.trim().length < 2) {
                      return 'Enter a valid organization name (at least 2 characters)';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: _domainController,
                  decoration: const InputDecoration(
                    labelText: 'Website Domain (optional)',
                    hintText: 'e.g. acme.com',
                  ),
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => _idempotencyKey = const Uuid().v4(),
                ),
                if (_errorMessage != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    _errorMessage!,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.error,
                        ),
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),
                AppButton(
                  label: _submitting ? 'Creating...' : 'Create Workspace',
                  onPressed: _submitting ? null : _submit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
