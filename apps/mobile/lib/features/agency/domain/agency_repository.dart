import '../../discovery/domain/creator_discovery_item.dart';
import '../domain/agency_profile.dart';

class AgencyRelationship {
  const AgencyRelationship({
    required this.id,
    required this.organizationId,
    required this.creatorId,
    required this.status,
    this.organizationName,
    this.creatorName,
    this.notes,
  });

  final String id;
  final String organizationId;
  final String creatorId;
  final String status;
  final String? organizationName;
  final String? creatorName;
  final String? notes;
}

abstract interface class AgencyRepository {
  Future<AgencyProfile> getProfile({String? userId});
  Future<AgencyProfile> updateProfile(AgencyProfile profile);
  Future<List<CreatorDiscoveryItem>> getManagedTalent({
    required String organizationId,
  });
  Future<List<AgencyRelationship>> getPendingInvitationsForAgency({
    required String organizationId,
  });
  Future<List<AgencyRelationship>> getPendingInvitationsForCreator({
    required String creatorId,
  });
  Future<void> inviteCreator({
    required String organizationId,
    required String creatorId,
    String? notes,
  });
  Future<void> respondToInvitation({
    required String relationshipId,
    required bool accept,
  });
  Future<void> endRepresentation({required String relationshipId});
}

abstract interface class AgencyDataSource {
  String? get userId;
  Future<AgencyProfile> getProfile({String? userId});
  Future<AgencyProfile> updateProfile(AgencyProfile profile);
  Future<List<CreatorDiscoveryItem>> getManagedTalent({
    required String organizationId,
  });
  Future<List<AgencyRelationship>> getPendingInvitationsForAgency({
    required String organizationId,
  });
  Future<List<AgencyRelationship>> getPendingInvitationsForCreator({
    required String creatorId,
  });
  Future<void> inviteCreator({
    required String organizationId,
    required String creatorId,
    String? notes,
  });
  Future<void> respondToInvitation({
    required String relationshipId,
    required bool accept,
  });
  Future<void> endRepresentation({required String relationshipId});
}
