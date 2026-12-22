import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../app/providers.dart';
import '../../auth/presentation/session_controller.dart';
import '../domain/workspace.dart';
import '../domain/workspace_repository.dart';

final workspaceRepositoryProvider = Provider<WorkspaceRepository>(
  (ref) => throw StateError('Bootstrap must supply workspace repository'),
);

final workspaceStorageProvider = Provider<FlutterSecureStorage>(
  (ref) => const FlutterSecureStorage(),
);

class WorkspaceController extends AsyncNotifier<WorkspaceState> {
  static String _storageKey(String env, String accountId) =>
      'active_workspace_${env}_$accountId';

  static Future<void> forgetSelection(Ref ref, String accountId) async {
    final env = ref.read(configProvider).environment.name;
    final key = _storageKey(env, accountId);
    await ref.read(workspaceStorageProvider).delete(key: key);
  }

  @override
  Future<WorkspaceState> build() async {
    final accountId = ref.watch(sessionProvider).snapshot?.account.id;
    if (accountId == null) {
      return const WorkspaceState();
    }
    final env = ref.watch(configProvider).environment.name;
    final repo = ref.watch(workspaceRepositoryProvider);
    final memberships = await repo.fetchActiveMemberships(accountId);
    if (memberships.isEmpty) {
      return const WorkspaceState();
    }

    final storage = ref.read(workspaceStorageProvider);
    final savedId = await storage.read(key: _storageKey(env, accountId));
    final isValidSaved =
        savedId != null && memberships.any((m) => m.organizationId == savedId);
    final activeId = isValidSaved ? savedId : memberships.first.organizationId;

    return WorkspaceState(
      memberships: memberships,
      activeWorkspaceId: activeId,
    );
  }

  Future<void> selectWorkspace(String organizationId) async {
    final current = state.value ?? const WorkspaceState();
    if (!current.memberships.any((m) => m.organizationId == organizationId)) {
      return;
    }
    final accountId = ref.read(sessionProvider).snapshot?.account.id;
    if (accountId != null) {
      final env = ref.read(configProvider).environment.name;
      final storage = ref.read(workspaceStorageProvider);
      await storage.write(
        key: _storageKey(env, accountId),
        value: organizationId,
      );
    }
    state = AsyncData(current.copyWith(activeWorkspaceId: organizationId));
  }

  Future<String> createWorkspace({
    required String type,
    required String name,
    String? websiteDomain,
    required String idempotencyKey,
  }) async {
    final repo = ref.read(workspaceRepositoryProvider);
    final orgId = await repo.createOrganization(
      type: type,
      name: name,
      websiteDomain: websiteDomain,
      idempotencyKey: idempotencyKey,
    );
    final accountId = ref.read(sessionProvider).snapshot?.account.id;
    if (accountId != null) {
      final env = ref.read(configProvider).environment.name;
      final storage = ref.read(workspaceStorageProvider);
      await storage.write(key: _storageKey(env, accountId), value: orgId);
    }
    ref.invalidateSelf();
    await future;
    return orgId;
  }
}

final workspaceControllerProvider =
    AsyncNotifierProvider<WorkspaceController, WorkspaceState>(
      WorkspaceController.new,
    );

final sharedActiveOrganizationIdProvider = Provider<String?>((ref) {
  return ref.watch(workspaceControllerProvider).value?.activeWorkspaceId;
});
