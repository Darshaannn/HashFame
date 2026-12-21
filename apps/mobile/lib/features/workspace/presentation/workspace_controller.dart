import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../app/providers.dart';
import '../../auth/presentation/session_controller.dart';
import '../domain/workspace.dart';

abstract class WorkspaceDataSource {
  Future<List<WorkspaceMembership>> fetchActiveMemberships(String accountId);
  Future<String> createOrganization({
    required String type,
    required String name,
    String? websiteDomain,
    required String idempotencyKey,
  });
}

class SupabaseWorkspaceDataSource implements WorkspaceDataSource {
  const SupabaseWorkspaceDataSource(this.client);
  final SupabaseClient client;

  @override
  Future<List<WorkspaceMembership>> fetchActiveMemberships(
    String accountId,
  ) async {
    final rows = await client
        .from('organization_memberships')
        .select(
          'organization_id, membership_role, organizations(id, name, type, website_domain)',
        )
        .eq('user_id', accountId)
        .eq('membership_status', 'active')
        .order('created_at', ascending: true);
    return (rows as List)
        .cast<Map<String, dynamic>>()
        .map(WorkspaceMembership.fromRow)
        .toList();
  }

  @override
  Future<String> createOrganization({
    required String type,
    required String name,
    String? websiteDomain,
    required String idempotencyKey,
  }) async {
    final result = await client.rpc(
      'create_organization_with_owner',
      params: {
        'p_type': type,
        'p_name': name.trim(),
        'p_website_domain':
            websiteDomain?.trim().isEmpty == true ? null : websiteDomain?.trim(),
        'p_idempotency_key': idempotencyKey,
      },
    );
    return result as String;
  }
}

final workspaceDataSourceProvider = Provider<WorkspaceDataSource>((ref) {
  return SupabaseWorkspaceDataSource(ref.watch(supabaseClientProvider));
});

class WorkspaceController extends AsyncNotifier<WorkspaceState> {
  static String _storageKey(String env, String accountId) =>
      'active_workspace_${env}_$accountId';

  @override
  Future<WorkspaceState> build() async {
    final accountId = ref.watch(sessionProvider).snapshot?.account.id;
    if (accountId == null) {
      return const WorkspaceState();
    }
    final env = ref.watch(appConfigProvider).environment.name;
    final dataSource = ref.watch(workspaceDataSourceProvider);
    final memberships = await dataSource.fetchActiveMemberships(accountId);
    if (memberships.isEmpty) {
      return const WorkspaceState();
    }

    final prefs = await SharedPreferences.getInstance();
    final savedId = prefs.getString(_storageKey(env, accountId));
    final isValidSaved = savedId != null &&
        memberships.any((m) => m.organizationId == savedId);
    final activeId =
        isValidSaved ? savedId : memberships.first.organizationId;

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
      final env = ref.read(appConfigProvider).environment.name;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_storageKey(env, accountId), organizationId);
    }
    state = AsyncData(current.copyWith(activeWorkspaceId: organizationId));
  }

  Future<String> createWorkspace({
    required String type,
    required String name,
    String? websiteDomain,
    required String idempotencyKey,
  }) async {
    final dataSource = ref.read(workspaceDataSourceProvider);
    final orgId = await dataSource.createOrganization(
      type: type,
      name: name,
      websiteDomain: websiteDomain,
      idempotencyKey: idempotencyKey,
    );
    final accountId = ref.read(sessionProvider).snapshot?.account.id;
    if (accountId != null) {
      final env = ref.read(appConfigProvider).environment.name;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_storageKey(env, accountId), orgId);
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
