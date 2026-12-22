import 'workspace.dart';

abstract class WorkspaceRepository {
  Future<List<WorkspaceMembership>> fetchActiveMemberships(String accountId);
  Future<String> createOrganization({
    required String type,
    required String name,
    String? websiteDomain,
    required String idempotencyKey,
  });
}
