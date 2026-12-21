import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/workspace.dart';
import '../domain/workspace_repository.dart';

class SupabaseWorkspaceRepository implements WorkspaceRepository {
  const SupabaseWorkspaceRepository(this.client);
  final SupabaseClient client;

  @override
  Future<List<WorkspaceMembership>> fetchActiveMemberships(
    String accountId,
  ) async {
    final rows = await client
        .from('organization_memberships')
        .select(
          'organization_id, membership_role, organizations!inner(id, name, type, website_domain)',
        )
        .eq('user_id', accountId)
        .eq('membership_status', 'active')
        .eq('organizations.status', 'active')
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
        'p_website_domain': websiteDomain?.trim().isEmpty == true
            ? null
            : websiteDomain?.trim(),
        'p_idempotency_key': idempotencyKey,
      },
    );
    return result as String;
  }
}
