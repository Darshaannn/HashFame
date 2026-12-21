class WorkspaceMembership {
  const WorkspaceMembership({
    required this.organizationId,
    required this.name,
    required this.type,
    required this.role,
    this.websiteDomain,
  });

  final String organizationId;
  final String name;
  final String type; // 'brand' | 'agency'
  final String role;
  final String? websiteDomain;

  factory WorkspaceMembership.fromRow(Map<String, dynamic> row) {
    final org = row['organizations'] as Map<String, dynamic>? ?? const {};
    return WorkspaceMembership(
      organizationId: row['organization_id'] as String,
      name: (org['name'] as String?) ?? 'Workspace',
      type: (org['type'] as String?) ?? 'brand',
      role: (row['membership_role'] as String?) ?? 'member',
      websiteDomain: org['website_domain'] as String?,
    );
  }
}

class WorkspaceState {
  const WorkspaceState({
    this.memberships = const [],
    this.activeWorkspaceId,
  });

  final List<WorkspaceMembership> memberships;
  final String? activeWorkspaceId;

  WorkspaceMembership? get activeWorkspace {
    if (activeWorkspaceId == null) return null;
    for (final m in memberships) {
      if (m.organizationId == activeWorkspaceId) return m;
    }
    return null;
  }

  WorkspaceState copyWith({
    List<WorkspaceMembership>? memberships,
    String? activeWorkspaceId,
    bool clearActive = false,
  }) {
    return WorkspaceState(
      memberships: memberships ?? this.memberships,
      activeWorkspaceId:
          clearActive ? null : (activeWorkspaceId ?? this.activeWorkspaceId),
    );
  }
}
