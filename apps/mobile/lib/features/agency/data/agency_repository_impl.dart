import 'package:supabase_flutter/supabase_flutter.dart';

import '../../discovery/domain/creator_discovery_item.dart';
import '../domain/agency_profile.dart';
import '../domain/agency_repository.dart';

class SupabaseAgencyDataSource implements AgencyDataSource {
  SupabaseAgencyDataSource(this.client);
  final SupabaseClient client;

  @override
  String? get userId => client.auth.currentUser?.id;
  String get _actor => userId ?? (throw const AuthException('Session missing'));

  @override
  Future<AgencyProfile> getProfile({String? userId}) async {
    final targetId = userId ?? _actor;

    final agencyRow = await client
        .from('agency_profiles')
        .select()
        .eq('user_id', targetId)
        .maybeSingle();

    if (agencyRow == null) {
      return AgencyProfile(userId: targetId, agencyName: '');
    }

    final servicesList =
        (agencyRow['services'] as List?)?.map((e) => e.toString()).toList() ??
        [];

    return AgencyProfile(
      userId: targetId,
      agencyName: agencyRow['agency_name'] as String? ?? '',
      website: agencyRow['website'] as String?,
      description: agencyRow['description'] as String?,
      location: agencyRow['location'] as String?,
      services: servicesList,
      organizationId: agencyRow['organization_id'] as String?,
      createdAt: agencyRow['created_at'] != null
          ? DateTime.tryParse(agencyRow['created_at'] as String)
          : null,
      updatedAt: agencyRow['updated_at'] != null
          ? DateTime.tryParse(agencyRow['updated_at'] as String)
          : null,
    );
  }

  @override
  Future<AgencyProfile> updateProfile(AgencyProfile profile) async {
    await client.from('agency_profiles').upsert({
      'user_id': _actor,
      'agency_name': profile.agencyName,
      'website': profile.website,
      'description': profile.description,
      'location': profile.location,
      'services': profile.services,
      'organization_id': profile.organizationId,
    });
    return getProfile();
  }

  @override
  Future<List<CreatorDiscoveryItem>> getManagedTalent({
    required String organizationId,
  }) async {
    final rows = await client
        .from('agency_creator_relationships')
        .select(
          'creator_id, creator_profiles(user_id, display_name, professional_name, bio, city, state, country, avatar_url, is_verified, is_represented)',
        )
        .eq('organization_id', organizationId)
        .eq('status', 'accepted');

    return (rows as List).map((row) {
      final profile =
          (row['creator_profiles'] as Map<String, dynamic>?) ??
          const <String, dynamic>{};
      final creatorId =
          (profile['user_id'] ?? row['creator_id'] ?? '') as String;
      return CreatorDiscoveryItem(
        creatorId: creatorId,
        displayName: (profile['display_name'] as String?) ?? 'Creator',
        professionalName: profile['professional_name'] as String?,
        city: profile['city'] as String?,
        state: profile['state'] as String?,
        country: (profile['country'] as String?) ?? 'IN',
        isRepresented: true,
      );
    }).toList();
  }

  @override
  Future<List<AgencyRelationship>> getPendingInvitationsForAgency({
    required String organizationId,
  }) async {
    final rows = await client
        .from('agency_creator_relationships')
        .select(
          'id, organization_id, creator_id, status, notes, creator_profiles(display_name)',
        )
        .eq('organization_id', organizationId)
        .eq('status', 'pending');
    return (rows as List).map((row) {
      final profile = row['creator_profiles'] as Map<String, dynamic>?;
      return AgencyRelationship(
        id: row['id'] as String,
        organizationId: row['organization_id'] as String,
        creatorId: row['creator_id'] as String,
        status: row['status'] as String,
        creatorName: profile?['display_name'] as String?,
        notes: row['notes'] as String?,
      );
    }).toList();
  }

  @override
  Future<List<AgencyRelationship>> getPendingInvitationsForCreator({
    required String creatorId,
  }) async {
    final rows = await client
        .from('agency_creator_relationships')
        .select(
          'id, organization_id, creator_id, status, notes, organizations(name)',
        )
        .eq('creator_id', creatorId)
        .eq('status', 'pending');
    return (rows as List).map((row) {
      final org = row['organizations'] as Map<String, dynamic>?;
      return AgencyRelationship(
        id: row['id'] as String,
        organizationId: row['organization_id'] as String,
        creatorId: row['creator_id'] as String,
        status: row['status'] as String,
        organizationName: org?['name'] as String?,
        notes: row['notes'] as String?,
      );
    }).toList();
  }

  @override
  Future<void> inviteCreator({
    required String organizationId,
    required String creatorId,
    String? notes,
  }) async {
    final uid = userId;
    if (uid == null) throw StateError('Authentication required');
    await client.from('agency_creator_relationships').insert({
      'organization_id': organizationId,
      'creator_id': creatorId,
      'invited_by': uid,
      'status': 'pending',
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
    });
  }

  @override
  Future<void> respondToInvitation({
    required String relationshipId,
    required bool accept,
  }) async {
    await client
        .from('agency_creator_relationships')
        .update({'status': accept ? 'accepted' : 'declined'})
        .eq('id', relationshipId);
  }

  @override
  Future<void> endRepresentation({required String relationshipId}) async {
    await client
        .from('agency_creator_relationships')
        .update({'status': 'revoked'})
        .eq('id', relationshipId);
  }
}

class AgencyRepositoryImpl implements AgencyRepository {
  AgencyRepositoryImpl(this.dataSource);
  final AgencyDataSource dataSource;

  @override
  Future<AgencyProfile> getProfile({String? userId}) =>
      dataSource.getProfile(userId: userId);

  @override
  Future<AgencyProfile> updateProfile(AgencyProfile profile) =>
      dataSource.updateProfile(profile);

  @override
  Future<List<CreatorDiscoveryItem>> getManagedTalent({
    required String organizationId,
  }) => dataSource.getManagedTalent(organizationId: organizationId);

  @override
  Future<List<AgencyRelationship>> getPendingInvitationsForAgency({
    required String organizationId,
  }) =>
      dataSource.getPendingInvitationsForAgency(organizationId: organizationId);

  @override
  Future<List<AgencyRelationship>> getPendingInvitationsForCreator({
    required String creatorId,
  }) => dataSource.getPendingInvitationsForCreator(creatorId: creatorId);

  @override
  Future<void> inviteCreator({
    required String organizationId,
    required String creatorId,
    String? notes,
  }) => dataSource.inviteCreator(
    organizationId: organizationId,
    creatorId: creatorId,
    notes: notes,
  );

  @override
  Future<void> respondToInvitation({
    required String relationshipId,
    required bool accept,
  }) => dataSource.respondToInvitation(
    relationshipId: relationshipId,
    accept: accept,
  );

  @override
  Future<void> endRepresentation({required String relationshipId}) =>
      dataSource.endRepresentation(relationshipId: relationshipId);
}
