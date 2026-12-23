import 'dart:async';

import 'package:ggs_mobile/features/account/domain/account.dart';
import 'package:ggs_mobile/features/account/domain/account_repository.dart';
import 'package:ggs_mobile/features/agency/domain/agency_profile.dart';
import 'package:ggs_mobile/features/agency/domain/agency_repository.dart';
import 'package:ggs_mobile/features/auth/domain/auth_repository.dart';
import 'package:ggs_mobile/features/brand/domain/brand_profile.dart';
import 'package:ggs_mobile/features/brand/domain/brand_repository.dart';
import 'package:ggs_mobile/features/campaign/domain/campaign.dart';
import 'package:ggs_mobile/features/campaign/domain/campaign_application.dart';
import 'package:ggs_mobile/features/campaign/domain/campaign_opportunity_item.dart';
import 'package:ggs_mobile/features/campaign/domain/campaign_repository.dart';
import 'package:ggs_mobile/features/activity/domain/activity_event.dart';
import 'package:ggs_mobile/features/activity/domain/activity_repository.dart';
import 'package:ggs_mobile/features/collaboration/domain/active_collaboration.dart';
import 'package:ggs_mobile/features/collaboration/domain/collaboration_repository.dart';
import 'package:ggs_mobile/features/creator/domain/collaboration.dart';
import 'package:ggs_mobile/features/creator/domain/creator_manager.dart';
import 'package:ggs_mobile/features/creator/domain/creator_profile.dart';
import 'package:ggs_mobile/features/creator/domain/creator_repository.dart';
import 'package:ggs_mobile/features/creator/domain/portfolio.dart';
import 'package:ggs_mobile/features/creator/domain/rate_card.dart';
import 'package:ggs_mobile/features/creator/domain/social_account.dart';
import 'package:ggs_mobile/features/discovery/domain/creator_discovery_item.dart';
import 'package:ggs_mobile/features/discovery/domain/creator_search_filters.dart';
import 'package:ggs_mobile/features/discovery/domain/discovery_repository.dart';
import 'package:ggs_mobile/features/profile_common/domain/reference_data.dart';
import 'package:ggs_mobile/features/profile_common/domain/reference_data_repository.dart';
import 'package:ggs_mobile/features/shortlist/domain/shortlist.dart';
import 'package:ggs_mobile/features/shortlist/domain/shortlist_member.dart';
import 'package:ggs_mobile/features/shortlist/domain/shortlist_repository.dart';
import 'package:ggs_mobile/features/talent_manager/domain/talent_manager_profile.dart';
import 'package:ggs_mobile/features/talent_manager/domain/talent_manager_repository.dart';
import 'package:ggs_mobile/features/contact/domain/contact_models.dart';
import 'package:ggs_mobile/features/contact/domain/contact_outreach_repository.dart';

import 'demo_store.dart';

// ─── Demo Auth Repository ───────────────────────────────────────────────────

class DemoAuthRepository implements AuthRepository {
  DemoAuthRepository(this.store);
  final DemoStore store;
  final _changes = StreamController<SessionEvent>.broadcast();

  @override
  String? get userId {
    return switch (store.currentRole) {
      ProfessionalRole.brandMarketer => store.brandAccount.id,
      ProfessionalRole.creator => store.creatorAccount.id,
      ProfessionalRole.agency => store.agencyAccount.id,
      _ => store.brandAccount.id,
    };
  }

  @override
  Stream<SessionEvent> get events => _changes.stream;

  void notifyRoleChanged() {
    _changes.add(SessionEvent.refreshed);
  }

  @override
  Future<void> restore() async {}

  @override
  Future<void> sendOtp(String email, {bool create = false}) async {}

  @override
  Future<void> verifyOtp(String email, String code) async {
    _changes.add(SessionEvent.signedIn);
  }

  @override
  Future<void> sendPhoneOtp(String phone) async {}

  @override
  Future<void> verifyPhoneOtp(String phone, String code) async {
    _changes.add(SessionEvent.signedIn);
  }

  @override
  Future<void> signInSocial(SocialProvider provider) async {}

  @override
  Future<void> logout() async {
    _changes.add(SessionEvent.signedOut);
  }
}

// ─── Demo Account Repository ────────────────────────────────────────────────

class DemoAccountRepository implements AccountRepository {
  DemoAccountRepository(this.store);
  final DemoStore store;

  @override
  Future<AccountSnapshot> load() async {
    final account = switch (store.currentRole) {
      ProfessionalRole.brandMarketer => store.brandAccount,
      ProfessionalRole.creator => store.creatorAccount,
      ProfessionalRole.agency => store.agencyAccount,
      _ => store.brandAccount,
    };
    return AccountSnapshot(account, fetchedAt: DateTime.now(), offline: false);
  }

  @override
  Future<Account> completeOnboarding(ProfessionalRole role, String name) async {
    store.currentRole = role;
    return switch (role) {
      ProfessionalRole.brandMarketer =>
        store.brandAccount = store.brandAccount.copyWith(displayName: name),
      ProfessionalRole.creator =>
        store.creatorAccount = store.creatorAccount.copyWith(displayName: name),
      ProfessionalRole.agency =>
        store.agencyAccount = store.agencyAccount.copyWith(displayName: name),
      _ => store.brandAccount,
    };
  }

  @override
  Future<Account> updateName(String name) async {
    return store.brandAccount = store.brandAccount.copyWith(displayName: name);
  }

  @override
  Future<AccountSettings> settings() async => const AccountSettings();

  @override
  Future<void> updateSettings(AccountSettings settings) async {}

  @override
  Future<String> requestDeletion() async => 'demo-receipt';

  @override
  Future<void> clearCache() async {}
}

// ─── Demo Reference Data Repository ─────────────────────────────────────────

class DemoReferenceDataRepository implements ReferenceDataRepository {
  DemoReferenceDataRepository(this.store);
  final DemoStore store;

  @override
  Future<List<Category>> getCategories() async => store.categories;

  @override
  Future<List<Language>> getLanguages() async => store.languages;
}

// ─── Demo Creator Repository ────────────────────────────────────────────────

class DemoCreatorRepository implements CreatorRepository {
  DemoCreatorRepository(this.store);
  final DemoStore store;

  @override
  Future<CreatorProfile> getProfile({String? userId}) async {
    final targetId = userId ?? store.creatorAccount.id;
    final profile = store.creatorProfiles[targetId];
    if (profile != null) return profile;
    return CreatorProfile(userId: targetId, displayName: 'Creator Profile');
  }

  @override
  Future<CreatorProfile> updateProfile(CreatorProfile profile) async {
    store.creatorProfiles[profile.userId] = profile;
    return profile;
  }

  @override
  Future<CreatorProfile> updateOnboardingStep(int step, bool completed) async {
    final current = await getProfile();
    final updated = current.copyWith(
      onboardingStep: step,
      onboardingCompleted: completed,
    );
    store.creatorProfiles[updated.userId] = updated;
    return updated;
  }

  @override
  Future<CreatorProfile> updateAvailability(
    CreatorAvailability availability,
  ) async {
    final current = await getProfile();
    final updated = current.copyWith(availability: availability);
    store.creatorProfiles[updated.userId] = updated;
    return updated;
  }

  @override
  Future<void> setCategories({
    required List<String> categoryIds,
    String? primaryCategoryId,
  }) async {
    final current = await getProfile();
    final cats = categoryIds
        .map(
          (cid) => store.categories.firstWhere(
            (c) => c.id == cid,
            orElse: () => Category(id: cid, name: cid, slug: cid),
          ),
        )
        .toList();
    store.creatorProfiles[current.userId] = current.copyWith(
      primaryCategories: cats,
    );
  }

  @override
  Future<void> setLanguages({
    required List<String> languageCodes,
    String? primaryLanguageCode,
  }) async {
    final current = await getProfile();
    final langs = languageCodes
        .map(
          (code) => store.languages.firstWhere(
            (l) => l.code == code,
            orElse: () => Language(code: code, name: code, nativeName: code),
          ),
        )
        .toList();
    store.creatorProfiles[current.userId] = current.copyWith(languages: langs);
  }

  @override
  Future<SocialAccount> addSocialAccount(SocialAccount account) async {
    final current = await getProfile();
    store.creatorProfiles[current.userId] = current.copyWith(
      socialAccounts: [...current.socialAccounts, account],
    );
    return account;
  }

  @override
  Future<void> updateSocialAccount(SocialAccount account) async {
    final current = await getProfile();
    store.creatorProfiles[current.userId] = current.copyWith(
      socialAccounts: current.socialAccounts
          .map((s) => s.id == account.id ? account : s)
          .toList(),
    );
  }

  @override
  Future<void> deleteSocialAccount(String id) async {
    final current = await getProfile();
    store.creatorProfiles[current.userId] = current.copyWith(
      socialAccounts: current.socialAccounts.where((s) => s.id != id).toList(),
    );
  }

  @override
  Future<RateItem> addRateItem(RateItem item) async {
    final current = await getProfile();
    store.creatorProfiles[current.userId] = current.copyWith(
      rateCard: [...current.rateCard, item],
    );
    return item;
  }

  @override
  Future<void> updateRateItem(RateItem item) async {
    final current = await getProfile();
    store.creatorProfiles[current.userId] = current.copyWith(
      rateCard: current.rateCard
          .map((r) => r.id == item.id ? item : r)
          .toList(),
    );
  }

  @override
  Future<void> deleteRateItem(String id) async {
    final current = await getProfile();
    store.creatorProfiles[current.userId] = current.copyWith(
      rateCard: current.rateCard.where((r) => r.id != id).toList(),
    );
  }

  @override
  Future<PortfolioItem> addPortfolioItem(PortfolioItem item) async {
    final current = await getProfile();
    store.creatorProfiles[current.userId] = current.copyWith(
      portfolio: [...current.portfolio, item],
    );
    return item;
  }

  @override
  Future<void> updatePortfolioItem(PortfolioItem item) async {
    final current = await getProfile();
    store.creatorProfiles[current.userId] = current.copyWith(
      portfolio: current.portfolio
          .map((p) => p.id == item.id ? item : p)
          .toList(),
    );
  }

  @override
  Future<void> deletePortfolioItem(String id) async {
    final current = await getProfile();
    store.creatorProfiles[current.userId] = current.copyWith(
      portfolio: current.portfolio.where((p) => p.id != id).toList(),
    );
  }

  @override
  Future<PastCollaboration> addCollaboration(PastCollaboration collab) async {
    final current = await getProfile();
    store.creatorProfiles[current.userId] = current.copyWith(
      pastCollaborations: [...current.pastCollaborations, collab],
    );
    return collab;
  }

  @override
  Future<void> updateCollaboration(PastCollaboration collab) async {
    final current = await getProfile();
    store.creatorProfiles[current.userId] = current.copyWith(
      pastCollaborations: current.pastCollaborations
          .map((c) => c.id == collab.id ? collab : c)
          .toList(),
    );
  }

  @override
  Future<void> deleteCollaboration(String id) async {
    final current = await getProfile();
    store.creatorProfiles[current.userId] = current.copyWith(
      pastCollaborations: current.pastCollaborations
          .where((c) => c.id != id)
          .toList(),
    );
  }

  @override
  Future<List<CreatorManagerRelationship>> getManagerRelationships() async {
    final current = await getProfile();
    return current.managerRelationships;
  }

  @override
  Future<void> respondToManagerRequest(
    String relationshipId,
    ManagerRelationshipStatus status,
  ) async {}
}

// ─── Demo Brand Repository ──────────────────────────────────────────────────

class DemoBrandRepository implements BrandRepository {
  DemoBrandRepository(this.store);
  final DemoStore store;

  @override
  Future<BrandMarketerProfile> getProfile({String? userId}) async =>
      store.brandProfile;

  @override
  Future<BrandMarketerProfile> updateProfile(
    BrandMarketerProfile profile,
  ) async {
    store.brandProfile = profile;
    return profile;
  }

  @override
  Future<CompanyBrand> createBrand(CompanyBrand brand) async {
    store.brandProfile = store.brandProfile.copyWith(
      managedBrands: [...store.brandProfile.managedBrands, brand],
    );
    return brand;
  }

  @override
  Future<void> updateBrand(CompanyBrand brand) async {}

  @override
  Future<List<CompanyBrand>> getBrands({String? organizationId}) async =>
      store.brandProfile.managedBrands;
}

// ─── Demo Agency Repository ─────────────────────────────────────────────────

class DemoAgencyRepository implements AgencyRepository {
  DemoAgencyRepository(this.store);
  final DemoStore store;

  @override
  Future<List<CreatorDiscoveryItem>> getManagedTalent({
    required String organizationId,
  }) async => const [];

  @override
  Future<List<AgencyRelationship>> getPendingInvitationsForAgency({
    required String organizationId,
  }) async => const [];

  @override
  Future<List<AgencyRelationship>> getPendingInvitationsForCreator({
    required String creatorId,
  }) async => const [];

  @override
  Future<void> inviteCreator({
    required String organizationId,
    required String creatorId,
    String? notes,
  }) async {}

  @override
  Future<void> respondToInvitation({
    required String relationshipId,
    required bool accept,
  }) async {}

  @override
  Future<void> endRepresentation({required String relationshipId}) async {}

  @override
  Future<AgencyProfile> getProfile({String? userId}) async =>
      store.agencyProfile;

  @override
  Future<AgencyProfile> updateProfile(AgencyProfile profile) async {
    store.agencyProfile = profile;
    return profile;
  }
}

// ─── Demo Talent Manager Repository ─────────────────────────────────────────

class DemoTalentManagerRepository implements TalentManagerRepository {
  DemoTalentManagerRepository(this.store);
  final DemoStore store;

  @override
  Future<TalentManagerProfile> getProfile({String? userId}) async =>
      const TalentManagerProfile(
        userId: 'demo_talent_manager',
        displayName: 'Vikram Talent Lead',
        companyName: 'Apex Creators India',
      );

  @override
  Future<TalentManagerProfile> updateProfile(
    TalentManagerProfile profile,
  ) async => profile;
}

// ─── Demo Discovery Repository ──────────────────────────────────────────────

class DemoDiscoveryRepository implements DiscoveryRepository {
  DemoDiscoveryRepository(this.store);
  final DemoStore store;

  @override
  Future<DiscoverySearchResult> searchCreators({
    required CreatorSearchFilters filters,
    int limit = 20,
    int offset = 0,
  }) async {
    var filtered = store.discoveryItems.where((c) {
      if (filters.query.isNotEmpty) {
        final q = filters.query.toLowerCase().trim().replaceAll('@', '');
        final matchName =
            c.displayName.toLowerCase().contains(q) ||
            (c.professionalName
                    ?.toLowerCase()
                    .replaceAll('@', '')
                    .contains(q) ??
                false);
        final matchCategory = c.primaryCategoryNames.any(
          (cat) => cat.toLowerCase().contains(q),
        );
        final matchCity = c.city?.toLowerCase().contains(q) ?? false;
        if (!matchName && !matchCategory && !matchCity) return false;
      }

      if (filters.categoryIds.isNotEmpty) {
        final targetCatNames = filters.categoryIds
            .map(
              (cid) => store.categories
                  .firstWhere(
                    (cat) => cat.id == cid,
                    orElse: () => Category(id: cid, name: cid, slug: cid),
                  )
                  .name
                  .toLowerCase(),
            )
            .toList();
        final hasCat = c.primaryCategoryNames.any(
          (cName) => targetCatNames.any(
            (t) =>
                cName.toLowerCase().contains(t) ||
                t.contains(cName.toLowerCase()),
          ),
        );
        if (!hasCat) return false;
      }

      if (filters.city != null && filters.city!.isNotEmpty) {
        if (c.city?.toLowerCase().contains(filters.city!.toLowerCase()) !=
            true) {
          return false;
        }
      }

      if (filters.availability != null &&
          c.availabilityStatus != filters.availability) {
        return false;
      }

      if (filters.minRate != null &&
          (c.startingRate == null || c.startingRate! < filters.minRate!)) {
        return false;
      }
      if (filters.maxRate != null &&
          (c.startingRate == null || c.startingRate! > filters.maxRate!)) {
        return false;
      }

      if (filters.minFollowers != null &&
          (c.totalFollowers == null ||
              c.totalFollowers! < filters.minFollowers!)) {
        return false;
      }
      if (filters.maxFollowers != null &&
          (c.totalFollowers == null ||
              c.totalFollowers! > filters.maxFollowers!)) {
        return false;
      }

      if (filters.platforms.isNotEmpty &&
          (c.primaryPlatform == null ||
              !filters.platforms.contains(c.primaryPlatform))) {
        return false;
      }

      if (filters.isRepresented != null &&
          c.isRepresented != filters.isRepresented) {
        return false;
      }

      return true;
    }).toList();

    final paged = filtered.skip(offset).take(limit).toList();
    final hasMore = filtered.length > offset + limit;

    return DiscoverySearchResult(
      items: paged,
      nextOffset: hasMore ? offset + limit : null,
      hasMore: hasMore,
    );
  }

  @override
  Future<CreatorDiscoveryItem?> getCreatorDiscoveryDetail({
    required String creatorId,
  }) async {
    return store.discoveryItems
        .where((c) => c.creatorId == creatorId)
        .firstOrNull;
  }

  @override
  Future<List<CreatorDiscoveryItem>> getCreatorsForComparison({
    required List<String> creatorIds,
  }) async {
    return store.discoveryItems
        .where((c) => creatorIds.contains(c.creatorId))
        .toList();
  }
}

// ─── Demo Shortlist Repository ──────────────────────────────────────────────

class DemoShortlistRepository implements ShortlistRepository {
  DemoShortlistRepository(this.store);
  final DemoStore store;

  @override
  Future<List<Shortlist>> listShortlists({String? organizationId}) async {
    return store.shortlists.values.map((s) {
      final members = store.shortlistMembers[s.id] ?? [];
      return s.copyWith(memberCount: members.length, members: members);
    }).toList();
  }

  @override
  Future<Shortlist> getShortlist({required String shortlistId}) async {
    final list = store.shortlists[shortlistId];
    if (list == null) throw Exception('Shortlist not found');
    final members = store.shortlistMembers[shortlistId] ?? [];
    return list.copyWith(memberCount: members.length, members: members);
  }

  @override
  Future<Shortlist> createShortlist({
    required String name,
    String? description,
    String? organizationId,
  }) async {
    final id = 'sl_${DateTime.now().millisecondsSinceEpoch}';
    final list = Shortlist(
      id: id,
      organizationId: organizationId ?? store.brandAccount.id,
      createdBy: store.brandAccount.id,
      name: name,
      description: description,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      memberCount: 0,
    );
    store.shortlists[id] = list;
    store.shortlistMembers[id] = [];
    return list;
  }

  @override
  Future<Shortlist> updateShortlist({
    required String shortlistId,
    String? name,
    String? description,
    bool? isArchived,
  }) async {
    final list = store.shortlists[shortlistId];
    if (list == null) throw Exception('Shortlist not found');
    final updated = list.copyWith(
      name: name ?? list.name,
      description: description ?? list.description,
      isArchived: isArchived ?? list.isArchived,
      updatedAt: DateTime.now(),
    );
    store.shortlists[shortlistId] = updated;
    return updated;
  }

  @override
  Future<void> deleteShortlist({required String shortlistId}) async {
    store.shortlists.remove(shortlistId);
    store.shortlistMembers.remove(shortlistId);
  }

  @override
  Future<ShortlistMember> addCreatorToShortlist({
    required String shortlistId,
    required String creatorId,
    ShortlistMemberStatus status = ShortlistMemberStatus.potential,
    String? notes,
  }) async {
    final members = store.shortlistMembers.putIfAbsent(shortlistId, () => []);
    final existingIdx = members.indexWhere((m) => m.creatorId == creatorId);
    if (existingIdx != -1) {
      final updated = members[existingIdx].copyWith(
        status: status,
        notes: notes,
        updatedAt: DateTime.now(),
      );
      members[existingIdx] = updated;
      return updated;
    }

    final creator = store.discoveryItems
        .where((c) => c.creatorId == creatorId)
        .firstOrNull;
    final member = ShortlistMember(
      id: 'sm_${DateTime.now().millisecondsSinceEpoch}',
      shortlistId: shortlistId,
      creatorId: creatorId,
      addedBy: store.brandAccount.id,
      status: status,
      notes: notes,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      creatorDisplayName: creator?.displayName ?? 'Creator $creatorId',
      creatorCity: creator?.city,
      creatorPrimaryCategory: creator?.primaryCategoryNames.firstOrNull,
    );
    members.add(member);

    // Update shortlist member count
    final list = store.shortlists[shortlistId];
    if (list != null) {
      store.shortlists[shortlistId] = list.copyWith(
        memberCount: members.length,
        updatedAt: DateTime.now(),
      );
    }

    return member;
  }

  @override
  Future<void> removeCreatorFromShortlist({
    required String shortlistId,
    required String creatorId,
  }) async {
    final members = store.shortlistMembers[shortlistId];
    if (members != null) {
      members.removeWhere((m) => m.creatorId == creatorId);
      final list = store.shortlists[shortlistId];
      if (list != null) {
        store.shortlists[shortlistId] = list.copyWith(
          memberCount: members.length,
          updatedAt: DateTime.now(),
        );
      }
    }
  }

  @override
  Future<void> updateMemberStatus({
    required String memberId,
    required ShortlistMemberStatus status,
  }) async {
    for (final members in store.shortlistMembers.values) {
      final idx = members.indexWhere((m) => m.id == memberId);
      if (idx != -1) {
        members[idx] = members[idx].copyWith(
          status: status,
          updatedAt: DateTime.now(),
        );
        break;
      }
    }
  }

  @override
  Future<void> updateMemberNotes({
    required String memberId,
    required String notes,
  }) async {
    for (final members in store.shortlistMembers.values) {
      final idx = members.indexWhere((m) => m.id == memberId);
      if (idx != -1) {
        members[idx] = members[idx].copyWith(
          notes: notes,
          updatedAt: DateTime.now(),
        );
        break;
      }
    }
  }

  @override
  Future<Set<String>> getCreatorShortlistMemberships({
    required String creatorId,
    String? organizationId,
  }) async {
    final set = <String>{};
    for (final entry in store.shortlistMembers.entries) {
      if (entry.value.any((m) => m.creatorId == creatorId)) {
        set.add(entry.key);
      }
    }
    return set;
  }

  @override
  Future<Map<String, List<String>>> getSavedCreatorMemberships({
    String? organizationId,
  }) async {
    final map = <String, List<String>>{};
    for (final entry in store.shortlistMembers.entries) {
      for (final m in entry.value) {
        map.putIfAbsent(m.creatorId, () => []).add(entry.key);
      }
    }
    return map;
  }
}

// ─── Demo Campaign Repository ───────────────────────────────────────────────

class DemoCampaignRepository implements CampaignRepository {
  DemoCampaignRepository(this.store);
  final DemoStore store;

  @override
  Future<String?> resolveActiveOrganizationId(String accountId) async =>
      accountId;

  @override
  Future<Campaign> createDraft({
    required String organizationId,
    required String title,
    required String description,
    String? objective,
    CampaignCompensationType compensationType = CampaignCompensationType.paid,
    String currency = 'INR',
    double? budgetMin,
    double? budgetMax,
    double? barterValue,
    String? barterDescription,
    int creatorSlots = 1,
    String? targetCity,
    String? targetState,
    String targetCountry = 'IN',
    int? minFollowers,
    int? maxFollowers,
    List<String> categoryIds = const [],
    List<String> languageCodes = const [],
    List<CampaignDeliverable> deliverables = const [],
    CampaignUsageRights usageRights = const CampaignUsageRights(),
    DateTime? applicationDeadline,
    DateTime? contentDeadline,
    DateTime? campaignStartDate,
    DateTime? campaignEndDate,
    String? additionalRequirements,
  }) async {
    final id = 'camp_${DateTime.now().millisecondsSinceEpoch}';
    final now = DateTime.now();
    final catNames = categoryIds
        .map(
          (cid) => store.categories
              .firstWhere(
                (c) => c.id == cid,
                orElse: () => Category(id: cid, name: cid, slug: cid),
              )
              .name,
        )
        .toList();
    final langNames = languageCodes
        .map(
          (code) => store.languages
              .firstWhere(
                (l) => l.code == code,
                orElse: () =>
                    Language(code: code, name: code, nativeName: code),
              )
              .name,
        )
        .toList();

    final campaign = Campaign(
      id: id,
      organizationId: organizationId,
      createdBy: store.brandAccount.id,
      title: title,
      objective: objective,
      description: description,
      status: CampaignStatus.draft,
      compensationType: compensationType,
      currency: currency,
      budgetMin: budgetMin,
      budgetMax: budgetMax,
      barterValue: barterValue,
      barterDescription: barterDescription,
      creatorSlots: creatorSlots,
      targetCity: targetCity,
      targetState: targetState,
      targetCountry: targetCountry,
      minFollowers: minFollowers,
      maxFollowers: maxFollowers,
      categoryIds: categoryIds,
      categoryNames: catNames,
      languageCodes: languageCodes,
      languageNames: langNames,
      deliverables: deliverables,
      usageRights: usageRights,
      applicationDeadline: applicationDeadline,
      contentDeadline: contentDeadline,
      campaignStartDate: campaignStartDate,
      campaignEndDate: campaignEndDate,
      additionalRequirements: additionalRequirements,
      brandName: store.brandProfile.organizationName ?? 'Nova Beauty India',
      createdAt: now,
      updatedAt: now,
    );

    store.campaigns[id] = campaign;
    return campaign;
  }

  @override
  Future<Campaign> updateDraft({
    required String campaignId,
    String? title,
    String? description,
    String? objective,
    CampaignCompensationType? compensationType,
    String? currency,
    double? budgetMin,
    double? budgetMax,
    double? barterValue,
    String? barterDescription,
    int? creatorSlots,
    String? targetCity,
    String? targetState,
    String? targetCountry,
    int? minFollowers,
    int? maxFollowers,
    List<String>? categoryIds,
    List<String>? languageCodes,
    List<CampaignDeliverable>? deliverables,
    CampaignUsageRights? usageRights,
    DateTime? applicationDeadline,
    DateTime? contentDeadline,
    DateTime? campaignStartDate,
    DateTime? campaignEndDate,
    String? additionalRequirements,
  }) async {
    final existing = store.campaigns[campaignId];
    if (existing == null) throw Exception('Campaign not found');

    final updated = existing.copyWith(
      title: title ?? existing.title,
      description: description ?? existing.description,
      objective: objective ?? existing.objective,
      compensationType: compensationType ?? existing.compensationType,
      currency: currency ?? existing.currency,
      budgetMin: budgetMin ?? existing.budgetMin,
      budgetMax: budgetMax ?? existing.budgetMax,
      barterValue: barterValue ?? existing.barterValue,
      barterDescription: barterDescription ?? existing.barterDescription,
      creatorSlots: creatorSlots ?? existing.creatorSlots,
      targetCity: targetCity ?? existing.targetCity,
      targetState: targetState ?? existing.targetState,
      targetCountry: targetCountry ?? existing.targetCountry,
      minFollowers: minFollowers ?? existing.minFollowers,
      maxFollowers: maxFollowers ?? existing.maxFollowers,
      categoryIds: categoryIds ?? existing.categoryIds,
      languageCodes: languageCodes ?? existing.languageCodes,
      deliverables: deliverables ?? existing.deliverables,
      usageRights: usageRights ?? existing.usageRights,
      applicationDeadline: applicationDeadline ?? existing.applicationDeadline,
      contentDeadline: contentDeadline ?? existing.contentDeadline,
      campaignStartDate: campaignStartDate ?? existing.campaignStartDate,
      campaignEndDate: campaignEndDate ?? existing.campaignEndDate,
      additionalRequirements:
          additionalRequirements ?? existing.additionalRequirements,
      updatedAt: DateTime.now(),
    );

    store.campaigns[campaignId] = updated;
    return updated;
  }

  @override
  Future<Campaign> getCampaign(String campaignId) async {
    final campaign = store.campaigns[campaignId];
    if (campaign == null) throw Exception('Campaign not found');

    // Count applicants
    final apps = store.applications.values
        .where((a) => a.campaignId == campaignId)
        .toList();
    final selectedCount = apps
        .where((a) => a.status == CampaignApplicationStatus.selected)
        .length;

    return campaign.copyWith(
      applicantCount: apps.length,
      selectedCount: selectedCount,
    );
  }

  @override
  Future<List<Campaign>> listOrganizationCampaigns({
    required String organizationId,
    CampaignStatus? status,
  }) async {
    return store.campaigns.values
        .where((c) {
          if (status != null && c.status != status) return false;
          return true;
        })
        .map((c) {
          final apps = store.applications.values
              .where((a) => a.campaignId == c.id)
              .toList();
          final selectedCount = apps
              .where((a) => a.status == CampaignApplicationStatus.selected)
              .length;
          return c.copyWith(
            applicantCount: apps.length,
            selectedCount: selectedCount,
          );
        })
        .toList();
  }

  @override
  Future<Campaign> submitForReview(String campaignId) async {
    final c = store.campaigns[campaignId];
    if (c == null) throw Exception('Campaign not found');
    final updated = c.copyWith(
      status: CampaignStatus.live, // In demo mode, instantly publish to live
      publishedAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    store.campaigns[campaignId] = updated;
    return updated;
  }

  @override
  Future<Campaign> pauseCampaign(String campaignId) async {
    final c = store.campaigns[campaignId];
    if (c == null) throw Exception('Campaign not found');
    final updated = c.copyWith(
      status: CampaignStatus.paused,
      updatedAt: DateTime.now(),
    );
    store.campaigns[campaignId] = updated;
    return updated;
  }

  @override
  Future<Campaign> resumeCampaign(String campaignId) async {
    final c = store.campaigns[campaignId];
    if (c == null) throw Exception('Campaign not found');
    final updated = c.copyWith(
      status: CampaignStatus.live,
      updatedAt: DateTime.now(),
    );
    store.campaigns[campaignId] = updated;
    return updated;
  }

  @override
  Future<Campaign> closeCampaign(String campaignId) async {
    final c = store.campaigns[campaignId];
    if (c == null) throw Exception('Campaign not found');
    final updated = c.copyWith(
      status: CampaignStatus.closed,
      closedAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    store.campaigns[campaignId] = updated;
    return updated;
  }

  @override
  Future<void> deleteDraft(String campaignId) async {
    store.campaigns.remove(campaignId);
  }

  @override
  Future<List<Campaign>> getPendingReviewCampaigns() async => store
      .campaigns
      .values
      .where((c) => c.status == CampaignStatus.pendingReview)
      .toList();

  @override
  Future<Campaign> moderateCampaign({
    required String campaignId,
    required String action,
    String? reason,
  }) async {
    final c = store.campaigns[campaignId];
    if (c == null) throw Exception('Campaign not found');
    final newStatus = action == 'approve'
        ? CampaignStatus.live
        : CampaignStatus.rejected;
    final updated = c.copyWith(
      status: newStatus,
      rejectionReason: reason,
      updatedAt: DateTime.now(),
    );
    store.campaigns[campaignId] = updated;
    return updated;
  }

  @override
  Future<CampaignOpportunitySearchResult> searchLiveCampaigns({
    required CampaignSearchFilters filters,
    int limit = 20,
    int offset = 0,
    String? creatorId,
  }) async {
    final liveCampaigns = store.campaigns.values
        .where((c) => c.status == CampaignStatus.live)
        .toList();

    final filtered = liveCampaigns.where((c) {
      if (filters.query.isNotEmpty) {
        final q = filters.query.toLowerCase();
        final matchTitle = c.title.toLowerCase().contains(q);
        final matchDesc = c.description.toLowerCase().contains(q);
        final matchBrand = c.brandName?.toLowerCase().contains(q) ?? false;
        final matchCity = c.targetCity?.toLowerCase().contains(q) ?? false;
        if (!matchTitle && !matchDesc && !matchBrand && !matchCity) {
          return false;
        }
      }

      if (filters.compensationType != null &&
          c.compensationType != filters.compensationType) {
        return false;
      }

      if (filters.city != null && filters.city!.isNotEmpty) {
        if (c.targetCity?.toLowerCase().contains(filters.city!.toLowerCase()) !=
            true) {
          return false;
        }
      }

      return true;
    }).toList();

    final items = filtered.map((c) {
      final myApp = creatorId != null
          ? store.applications.values
                .where((a) => a.campaignId == c.id && a.creatorId == creatorId)
                .firstOrNull
          : null;

      final platforms = c.deliverables.map((d) => d.platform).toSet().toList();

      return CampaignOpportunityItem(
        campaignId: c.id,
        organizationId: c.organizationId,
        title: c.title,
        brandName: c.brandName ?? 'Brand',
        brandLogoUrl: c.brandLogoUrl,
        compensationType: c.compensationType,
        currency: c.currency,
        budgetMin: c.budgetMin,
        budgetMax: c.budgetMax,
        barterValue: c.barterValue,
        barterDescription: c.barterDescription,
        creatorSlots: c.creatorSlots,
        categoryNames: c.categoryNames,
        languageNames: c.languageNames,
        platforms: platforms.isEmpty ? ['Instagram'] : platforms,
        deliverableCount: c.deliverables.length,
        targetCity: c.targetCity,
        targetState: c.targetState,
        targetCountry: c.targetCountry,
        applicationDeadline: c.applicationDeadline,
        contentDeadline: c.contentDeadline,
        publishedAt: c.publishedAt,
        myApplicationStatus: myApp?.status.wire,
        myApplicationId: myApp?.id,
      );
    }).toList();

    final paged = items.skip(offset).take(limit).toList();
    final hasMore = items.length > offset + limit;

    return CampaignOpportunitySearchResult(
      items: paged,
      totalCount: items.length,
      hasMore: hasMore,
    );
  }

  @override
  Future<CampaignApplication> submitApplication({
    required String campaignId,
    required String creatorId,
    required String pitch,
    double? proposedRate,
    String currency = 'INR',
  }) async {
    final appId = 'app_${DateTime.now().millisecondsSinceEpoch}';
    final campaign = store.campaigns[campaignId];
    final creator =
        store.creatorProfiles[creatorId] ??
        CreatorProfile(userId: creatorId, displayName: 'Aisha Mehta');

    final app = CampaignApplication(
      id: appId,
      campaignId: campaignId,
      creatorId: creatorId,
      status: CampaignApplicationStatus.submitted,
      pitch: pitch,
      proposedRate: proposedRate,
      currency: currency,
      createdAt: DateTime.now(),
      campaignTitle: campaign?.title,
      brandName: campaign?.brandName ?? 'Nova Beauty India',
      creatorDisplayName: creator.displayName,
      creatorCity: creator.location.city,
      creatorPrimaryCategories: creator.primaryCategories
          .map((c) => c.name)
          .toList(),
      statusHistory: [
        CampaignApplicationStatusHistory(
          id: 'hist_${DateTime.now().millisecondsSinceEpoch}',
          applicationId: appId,
          toStatus: CampaignApplicationStatus.submitted,
          createdAt: DateTime.now(),
          reason: 'Application submitted by creator',
        ),
      ],
    );

    store.applications[appId] = app;
    return app;
  }

  @override
  Future<List<CampaignApplication>> getCreatorApplications(
    String creatorId,
  ) async {
    return store.applications.values
        .where((a) => a.creatorId == creatorId)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<CampaignApplication> getApplication(String applicationId) async {
    final app = store.applications[applicationId];
    if (app == null) throw Exception('Application not found');
    return app;
  }

  @override
  Future<List<CampaignApplication>> getCampaignApplicants({
    required String campaignId,
    CampaignApplicationStatus? status,
  }) async {
    var apps = store.applications.values
        .where((a) => a.campaignId == campaignId)
        .toList();
    if (status != null) {
      apps = apps.where((a) => a.status == status).toList();
    }
    apps.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return apps;
  }

  @override
  Future<CampaignApplication> transitionApplicationStatus({
    required String applicationId,
    required CampaignApplicationStatus newStatus,
    String? reason,
  }) async {
    final app = store.applications[applicationId];
    if (app == null) throw Exception('Application not found');

    final historyItem = CampaignApplicationStatusHistory(
      id: 'hist_${DateTime.now().millisecondsSinceEpoch}',
      applicationId: applicationId,
      fromStatus: app.status,
      toStatus: newStatus,
      createdAt: DateTime.now(),
      reason: reason ?? 'Status updated to ${newStatus.label}',
    );

    final updated = app.copyWith(
      status: newStatus,
      reviewedAt: DateTime.now(),
      updatedAt: DateTime.now(),
      statusHistory: [...app.statusHistory, historyItem],
    );

    store.applications[applicationId] = updated;

    // Update campaign selectedCount
    final campaign = store.campaigns[app.campaignId];
    if (campaign != null) {
      final allCampaignApps = store.applications.values
          .where((a) => a.campaignId == campaign.id)
          .toList();
      final selectedCount = allCampaignApps
          .where((a) => a.status == CampaignApplicationStatus.selected)
          .length;
      store.campaigns[campaign.id] = campaign.copyWith(
        selectedCount: selectedCount,
      );
    }

    // When application is selected, create or activate collaboration
    if (newStatus == CampaignApplicationStatus.selected) {
      final collabId = 'collab_${app.id}';
      final existingCollab = store.collaborations[collabId];
      if (existingCollab == null) {
        final newCollab = ActiveCollaboration(
          id: collabId,
          organizationId: store.brandAccount.id,
          campaignId: app.campaignId,
          applicationId: app.id,
          creatorId: app.creatorId,
          status: ActiveCollaborationStatus.active,
          compensationAmount: app.proposedRate ?? campaign?.budgetMin ?? 25000,
          currency: app.currency,
          dueDate:
              campaign?.contentDeadline ??
              DateTime.now().add(const Duration(days: 14)),
          createdAt: DateTime.now(),
          campaignTitle: campaign?.title ?? app.campaignTitle,
          brandName:
              campaign?.brandName ?? app.brandName ?? 'Nova Beauty India',
          creatorDisplayName: app.creatorDisplayName ?? 'Aisha Mehta',
          creatorCity: app.creatorCity,
          deliverableRequirements: [
            '1x Instagram Reel with brand tag and audio integration',
            '3x Instagram Story frames linking to product page',
          ],
          submissions: [],
          messages: [
            CollaborationMessage(
              id: 'msg_${DateTime.now().millisecondsSinceEpoch}',
              collaborationId: collabId,
              senderId: store.brandAccount.id,
              senderName: store.brandProfile.displayName,
              content:
                  'Welcome! Your application for "${campaign?.title ?? "Campaign"}" was selected. Feel free to ask questions here.',
              createdAt: DateTime.now(),
            ),
          ],
        );
        store.collaborations[collabId] = newCollab;
        store.submissions[collabId] = [];
        store.messages[collabId] = List.from(newCollab.messages);

        // Add to creator activity feed
        final creatorActs = store.userActivities.putIfAbsent(
          app.creatorId,
          () => [],
        );
        creatorActs.insert(
          0,
          ActivityEvent(
            id: 'act_${DateTime.now().millisecondsSinceEpoch}',
            userId: app.creatorId,
            collaborationId: collabId,
            title: 'Application Selected 🎉',
            subtitle:
                'You were selected for "${campaign?.title ?? "Campaign"}"! Tap to view collaboration.',
            activityType: 'application_selected',
            route: '/collaborations/$collabId',
            createdAt: DateTime.now(),
          ),
        );
      }
    }

    return updated;
  }

  @override
  Future<CampaignApplication> withdrawApplication(String applicationId) async {
    return transitionApplicationStatus(
      applicationId: applicationId,
      newStatus: CampaignApplicationStatus.withdrawn,
      reason: 'Application withdrawn by creator',
    );
  }
}

// ─── Demo Collaboration Repository ─────────────────────────────────────────

class DemoCollaborationRepository implements CollaborationRepository {
  DemoCollaborationRepository(this.store);
  final DemoStore store;

  @override
  Future<ActiveCollaboration> getCollaboration(String collaborationId) async {
    final collab = store.collaborations[collaborationId];
    if (collab == null) throw Exception('Collaboration not found');
    final subs = store.submissions[collaborationId] ?? [];
    final msgs = store.messages[collaborationId] ?? [];
    return collab.copyWith(submissions: subs, messages: msgs);
  }

  @override
  Future<ActiveCollaboration?> getCollaborationByApplicationId(
    String applicationId,
  ) async {
    final collab = store.collaborations.values
        .where((c) => c.applicationId == applicationId)
        .firstOrNull;
    if (collab == null) return null;
    final subs = store.submissions[collab.id] ?? [];
    final msgs = store.messages[collab.id] ?? [];
    return collab.copyWith(submissions: subs, messages: msgs);
  }

  @override
  Future<List<ActiveCollaboration>> listUserCollaborations({
    required String userId,
    ActiveCollaborationStatus? status,
  }) async {
    return store.collaborations.values
        .where((c) {
          if (c.creatorId != userId) return false;
          if (status != null && c.status != status) return false;
          return true;
        })
        .map((c) {
          final subs = store.submissions[c.id] ?? [];
          final msgs = store.messages[c.id] ?? [];
          return c.copyWith(submissions: subs, messages: msgs);
        })
        .toList();
  }

  @override
  Future<List<ActiveCollaboration>> listOrganizationCollaborations({
    required String organizationId,
    ActiveCollaborationStatus? status,
  }) async {
    return store.collaborations.values
        .where((c) {
          if (status != null && c.status != status) return false;
          return true;
        })
        .map((c) {
          final subs = store.submissions[c.id] ?? [];
          final msgs = store.messages[c.id] ?? [];
          return c.copyWith(submissions: subs, messages: msgs);
        })
        .toList();
  }

  @override
  Future<CollaborationDeliverableSubmission> submitDeliverable({
    required String collaborationId,
    required String deliverableTitle,
    required String contentLink,
    String? creatorNotes,
  }) async {
    final collab = store.collaborations[collaborationId];
    if (collab == null) throw Exception('Collaboration not found');

    final subs = store.submissions.putIfAbsent(collaborationId, () => []);
    final version =
        subs.where((s) => s.deliverableTitle == deliverableTitle).length + 1;

    final sub = CollaborationDeliverableSubmission(
      id: 'sub_${DateTime.now().millisecondsSinceEpoch}',
      collaborationId: collaborationId,
      deliverableTitle: deliverableTitle,
      contentLink: contentLink,
      creatorNotes: creatorNotes,
      status: DeliverableSubmissionStatus.submitted,
      submittedAt: DateTime.now(),
      version: version,
    );

    subs.insert(0, sub);

    // Update collaboration status
    store.collaborations[collaborationId] = collab.copyWith(
      status: ActiveCollaborationStatus.submitted,
      updatedAt: DateTime.now(),
    );

    // Add activity event for brand
    final brandActs = store.userActivities.putIfAbsent(
      collab.organizationId,
      () => [],
    );
    brandActs.insert(
      0,
      ActivityEvent(
        id: 'act_${DateTime.now().millisecondsSinceEpoch}',
        userId: collab.organizationId,
        collaborationId: collaborationId,
        title: 'Deliverable Submitted 🎬',
        subtitle:
            '${collab.creatorDisplayName ?? "Creator"} submitted "$deliverableTitle" for review.',
        activityType: 'deliverable_submitted',
        route: '/collaborations/$collaborationId',
        createdAt: DateTime.now(),
      ),
    );

    return sub;
  }

  @override
  Future<CollaborationDeliverableSubmission> reviewDeliverable({
    required String submissionId,
    required String action,
    String? feedback,
  }) async {
    for (final entry in store.submissions.entries) {
      final idx = entry.value.indexWhere((s) => s.id == submissionId);
      if (idx != -1) {
        final current = entry.value[idx];
        final newStatus = action == 'approve'
            ? DeliverableSubmissionStatus.approved
            : DeliverableSubmissionStatus.revisionRequested;

        final updated = current.copyWith(
          status: newStatus,
          feedback: feedback,
          reviewedAt: DateTime.now(),
        );
        entry.value[idx] = updated;

        final collab = store.collaborations[current.collaborationId];
        if (collab != null) {
          final newCollabStatus = action == 'approve'
              ? ActiveCollaborationStatus.approved
              : ActiveCollaborationStatus.revisionRequested;
          store.collaborations[collab.id] = collab.copyWith(
            status: newCollabStatus,
            updatedAt: DateTime.now(),
          );

          // Add activity event for creator
          final creatorActs = store.userActivities.putIfAbsent(
            collab.creatorId,
            () => [],
          );
          creatorActs.insert(
            0,
            ActivityEvent(
              id: 'act_${DateTime.now().millisecondsSinceEpoch}',
              userId: collab.creatorId,
              collaborationId: collab.id,
              title: action == 'approve'
                  ? 'Deliverable Approved ✨'
                  : 'Revision Requested ✍️',
              subtitle: action == 'approve'
                  ? 'Your deliverable was approved!'
                  : (feedback ??
                        'Brand requested changes on your deliverable.'),
              activityType: action == 'approve'
                  ? 'deliverable_approved'
                  : 'revision_requested',
              route: '/collaborations/${collab.id}',
              createdAt: DateTime.now(),
            ),
          );
        }

        return updated;
      }
    }
    throw Exception('Submission not found');
  }

  @override
  Future<ActiveCollaboration> completeCollaboration({
    required String collaborationId,
    String? notes,
  }) async {
    final collab = store.collaborations[collaborationId];
    if (collab == null) throw Exception('Collaboration not found');
    final subs = store.submissions[collaborationId] ?? [];
    if (!subs.any((s) => s.status == DeliverableSubmissionStatus.approved)) {
      throw Exception(
        'At least one deliverable must be approved before completing.',
      );
    }

    final updated = collab.copyWith(
      status: ActiveCollaborationStatus.completed,
      completedAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    store.collaborations[collaborationId] = updated;

    // Add activity event for creator
    final creatorActs = store.userActivities.putIfAbsent(
      collab.creatorId,
      () => [],
    );
    creatorActs.insert(
      0,
      ActivityEvent(
        id: 'act_${DateTime.now().millisecondsSinceEpoch}',
        userId: collab.creatorId,
        collaborationId: collaborationId,
        title: 'Collaboration Completed 🏆',
        subtitle: 'All deliverables approved and collaboration marked completed. Excellent work!',
        activityType: 'collaboration_completed',
        route: '/collaborations/$collaborationId',
        createdAt: DateTime.now(),
      ),
    );

    return updated;
  }

  @override
  Future<CollaborationMessage> sendMessage({
    required String collaborationId,
    required String senderId,
    required String senderName,
    required String content,
  }) async {
    final msg = CollaborationMessage(
      id: 'msg_${DateTime.now().millisecondsSinceEpoch}',
      collaborationId: collaborationId,
      senderId: senderId,
      senderName: senderName,
      content: content,
      createdAt: DateTime.now(),
    );

    final msgs = store.messages.putIfAbsent(collaborationId, () => []);
    msgs.add(msg);

    // Notify other participant in activity
    final collab = store.collaborations[collaborationId];
    if (collab != null) {
      final recipientId = senderId == collab.creatorId
          ? collab.organizationId
          : collab.creatorId;
      final recipientActs = store.userActivities.putIfAbsent(
        recipientId,
        () => [],
      );
      recipientActs.insert(
        0,
        ActivityEvent(
          id: 'act_${DateTime.now().millisecondsSinceEpoch}',
          userId: recipientId,
          collaborationId: collaborationId,
          title: 'New Message from $senderName',
          subtitle: content,
          activityType: 'new_message',
          route: '/collaborations/$collaborationId',
          createdAt: DateTime.now(),
        ),
      );
    }

    return msg;
  }

  @override
  Future<List<CollaborationMessage>> getMessages(String collaborationId) async {
    return store.messages[collaborationId] ?? [];
  }
}

// ─── Demo Activity Repository ──────────────────────────────────────────────

class DemoActivityRepository implements ActivityRepository {
  DemoActivityRepository(this.store);
  final DemoStore store;

  @override
  Future<List<ActivityEvent>> getUserActivity(String userId) async {
    final acts = store.userActivities[userId] ?? [];
    return List.from(acts)..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<void> markActivityAsRead(String activityId) async {
    for (final acts in store.userActivities.values) {
      final idx = acts.indexWhere((a) => a.id == activityId);
      if (idx != -1) {
        acts[idx] = acts[idx].copyWith(isRead: true);
        break;
      }
    }
  }
}

// ─── Demo Contact & Outreach Repository ───────────────────────────────────

class DemoContactOutreachRepository implements ContactOutreachRepository {
  DemoContactOutreachRepository(this.store);
  final DemoStore store;

  @override
  Future<CreatorContactPreferences> getCreatorContactPreferences(
    String creatorId,
  ) async {
    return store.contactPreferences[creatorId] ??
        CreatorContactPreferences(
          creatorId: creatorId,
          allowCollaborationRequests: true,
          allowBusinessEmail: false,
          allowPhone: false,
          allowWhatsapp: false,
          preferredContactMethod: OutreachContactMethod.inApp,
        );
  }

  @override
  Future<void> updateCreatorContactPreferences(
    CreatorContactPreferences preferences,
  ) async {
    store.contactPreferences[preferences.creatorId] = preferences;
  }

  @override
  Future<CreatorContactRequest> sendContactRequest({
    required String senderUserId,
    String? senderOrganizationId,
    required String senderOrganizationName,
    String? recipientCreatorId,
    String? recipientDirectoryId,
    required String recipientDisplayName,
    String? recipientAvatarPath,
    required bool isRegisteredCreator,
    required ContactRequestType requestType,
    String? campaignName,
    required String collaborationRequirement,
    List<String> deliverables = const [],
    String? expectedTimeline,
    String? personalMessage,
    OutreachContactMethod contactMethod = OutreachContactMethod.inApp,
  }) async {
    final id =
        'req_${DateTime.now().microsecondsSinceEpoch}_${store.contactRequests.length}';
    final request = CreatorContactRequest(
      id: id,
      senderUserId: senderUserId,
      senderOrganizationId: senderOrganizationId,
      senderOrganizationName: senderOrganizationName,
      recipientCreatorId: recipientCreatorId,
      recipientDirectoryId: recipientDirectoryId,
      recipientDisplayName: recipientDisplayName,
      recipientAvatarPath: recipientAvatarPath,
      isRegisteredCreator: isRegisteredCreator,
      requestType: requestType,
      campaignName: campaignName,
      collaborationRequirement: collaborationRequirement,
      deliverables: deliverables,
      expectedTimeline: expectedTimeline,
      personalMessage: personalMessage,
      status: ContactRequestStatus.pending,
      contactMethod: contactMethod,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    store.contactRequests[id] = request;

    if (recipientCreatorId != null) {
      final acts = store.userActivities.putIfAbsent(
        recipientCreatorId,
        () => [],
      );
      acts.insert(
        0,
        ActivityEvent(
          id: 'act_${DateTime.now().millisecondsSinceEpoch}',
          userId: recipientCreatorId,
          title: 'New Collaboration Request',
          subtitle:
              '$senderOrganizationName sent you a proposal for "${campaignName ?? 'Collaboration'}"',
          activityType: 'contact_request_received',
          route: '/creator/contact-requests',
          createdAt: DateTime.now(),
        ),
      );
    }

    return request;
  }

  @override
  Future<CreatorContactRequest> logExternalOutreach({
    required String senderUserId,
    String? senderOrganizationId,
    required String senderOrganizationName,
    String? recipientDirectoryId,
    String? recipientCreatorId,
    required String recipientDisplayName,
    String? recipientAvatarPath,
    required OutreachContactMethod contactMethod,
    ExternalOutreachStage stage = ExternalOutreachStage.channelOpened,
    String? notes,
  }) async {
    final id =
        'req_${DateTime.now().microsecondsSinceEpoch}_${store.contactRequests.length}';
    final req = CreatorContactRequest(
      id: id,
      senderUserId: senderUserId,
      senderOrganizationId: senderOrganizationId,
      senderOrganizationName: senderOrganizationName,
      recipientDirectoryId: recipientDirectoryId,
      recipientCreatorId: recipientCreatorId,
      recipientDisplayName: recipientDisplayName,
      recipientAvatarPath: recipientAvatarPath,
      isRegisteredCreator: recipientCreatorId != null,
      requestType: ContactRequestType.brandCollaboration,
      collaborationRequirement:
          notes ?? 'External outreach initiated via ${contactMethod.name}',
      status: ContactRequestStatus.pending,
      contactMethod: contactMethod,
      externalStage: stage,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    store.contactRequests[id] = req;
    return req;
  }

  @override
  Future<CreatorContactRequest> updateExternalOutreachStage({
    required String requestId,
    required ExternalOutreachStage stage,
  }) async {
    final req = store.contactRequests[requestId];
    if (req == null) throw Exception('Request not found');
    final updated = req.copyWith(
      externalStage: stage,
      updatedAt: DateTime.now(),
    );
    store.contactRequests[requestId] = updated;
    return updated;
  }

  @override
  Future<CreatorContactRequest> acceptContactRequest({
    required String requestId,
    required String creatorUserId,
  }) async {
    final req = store.contactRequests[requestId];
    if (req == null) throw Exception('Request not found');

    var convId = req.conversationId;
    if (convId == null) {
      convId = 'conv_${DateTime.now().millisecondsSinceEpoch}';
      final conv = OutreachConversation(
        id: convId,
        requestId: requestId,
        organizationId: req.senderOrganizationId,
        brandUserId: req.senderUserId,
        creatorUserId: req.recipientCreatorId ?? creatorUserId,
        subject: req.campaignName ?? 'Outreach: ${req.senderOrganizationName}',
        lastMessageAt: DateTime.now(),
        createdAt: DateTime.now(),
      );
      store.outreachConversations[convId] = conv;
      store.outreachMessages[convId] = [
        OutreachMessage(
          id: 'msg_${DateTime.now().millisecondsSinceEpoch}',
          conversationId: convId,
          senderId: creatorUserId,
          senderName: req.recipientDisplayName,
          content: 'Hello! I have accepted your request. Let us discuss the details.',
          createdAt: DateTime.now(),
        ),
      ];
    }

    final updated = req.copyWith(
      status: ContactRequestStatus.accepted,
      conversationId: convId,
      updatedAt: DateTime.now(),
    );
    store.contactRequests[requestId] = updated;

    // Notify sender
    final senderActs = store.userActivities.putIfAbsent(
      req.senderUserId,
      () => [],
    );
    senderActs.insert(
      0,
      ActivityEvent(
        id: 'act_${DateTime.now().millisecondsSinceEpoch}',
        userId: req.senderUserId,
        title: 'Request Accepted! 🎉',
        subtitle: '${req.recipientDisplayName} accepted your contact request.',
        activityType: 'contact_request_accepted',
        route: '/outreach',
        createdAt: DateTime.now(),
      ),
    );

    return updated;
  }

  @override
  Future<CreatorContactRequest> declineContactRequest({
    required String requestId,
    String? reason,
  }) async {
    final req = store.contactRequests[requestId];
    if (req == null) throw Exception('Request not found');

    final updated = req.copyWith(
      status: ContactRequestStatus.declined,
      declineReason: reason,
      updatedAt: DateTime.now(),
    );
    store.contactRequests[requestId] = updated;
    return updated;
  }

  @override
  Future<CreatorContactRequest> cancelContactRequest({
    required String requestId,
    String? reason,
  }) async {
    final req = store.contactRequests[requestId];
    if (req == null) throw Exception('Request not found');

    final updated = req.copyWith(
      status: ContactRequestStatus.cancelled,
      cancellationReason: reason,
      updatedAt: DateTime.now(),
    );
    store.contactRequests[requestId] = updated;
    return updated;
  }

  @override
  Future<List<CreatorContactRequest>> listSentOutreach({
    required String userId,
    String? organizationId,
  }) async {
    return store.contactRequests.values.where((r) {
      if (organizationId != null) {
        return r.senderOrganizationId == organizationId;
      }
      return r.senderUserId == userId;
    }).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<List<CreatorContactRequest>> listCreatorIncomingRequests({
    required String creatorId,
  }) async {
    return store.contactRequests.values
        .where((r) => r.recipientCreatorId == creatorId)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<PrivateQuotation> submitPrivateQuotation({
    required String requestId,
    required String creatorId,
    required double proposedAmount,
    String currency = 'INR',
    required String deliverableDescription,
    String? usageRights,
    String? timeline,
    String? notes,
  }) async {
    final req = store.contactRequests[requestId];
    if (req == null) throw Exception('Request not found');
    final existing = store.privateQuotations.values
        .where((q) => q.requestId == requestId)
        .firstOrNull;
    if (existing != null) {
      throw Exception(
        'A quotation has already been submitted for this request.',
      );
    }

    final quote = PrivateQuotation(
      id: 'quote_${DateTime.now().millisecondsSinceEpoch}',
      requestId: requestId,
      creatorId: creatorId,
      proposedAmount: proposedAmount,
      currency: currency,
      deliverableDescription: deliverableDescription,
      usageRights: usageRights,
      timeline: timeline,
      notes: notes,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    store.privateQuotations[requestId] = quote;

    final senderActs = store.userActivities.putIfAbsent(
      req.senderUserId,
      () => [],
    );
    senderActs.insert(
      0,
      ActivityEvent(
        id: 'act_${DateTime.now().millisecondsSinceEpoch}',
        userId: req.senderUserId,
        title: 'New Quotation Received',
        subtitle:
            '${req.recipientDisplayName} sent a private quotation for ₹${proposedAmount.toStringAsFixed(0)}',
        activityType: 'quotation_received',
        route: '/outreach',
        createdAt: DateTime.now(),
      ),
    );

    return quote;
  }

  @override
  Future<PrivateQuotation?> getPrivateQuotation(String requestId) async {
    return store.privateQuotations[requestId];
  }

  @override
  Future<List<OutreachConversation>> listConversations({
    required String userId,
    String? organizationId,
  }) async {
    return store.outreachConversations.values.where((c) {
      return c.brandUserId == userId || c.creatorUserId == userId;
    }).toList()..sort((a, b) => b.lastMessageAt.compareTo(a.lastMessageAt));
  }

  @override
  Future<OutreachConversation> getConversation(String conversationId) async {
    final conv = store.outreachConversations[conversationId];
    if (conv == null) throw Exception('Conversation not found');
    return conv;
  }

  @override
  Future<List<OutreachMessage>> getMessages(String conversationId) async {
    return store.outreachMessages[conversationId] ?? [];
  }

  @override
  Future<OutreachMessage> sendMessage({
    required String conversationId,
    required String senderId,
    required String senderName,
    required String content,
  }) async {
    final msg = OutreachMessage(
      id: 'out_msg_${DateTime.now().millisecondsSinceEpoch}',
      conversationId: conversationId,
      senderId: senderId,
      senderName: senderName,
      content: content,
      createdAt: DateTime.now(),
    );

    final msgs = store.outreachMessages.putIfAbsent(conversationId, () => []);
    msgs.add(msg);

    final conv = store.outreachConversations[conversationId];
    if (conv != null) {
      store.outreachConversations[conversationId] = conv.copyWith(
        lastMessageAt: DateTime.now(),
      );
    }

    return msg;
  }

  @override
  Future<void> blockUser({
    required String blockerUserId,
    required String blockedUserId,
    String? reason,
  }) async {
    if (!store.blockedUsers.contains(blockedUserId)) {
      store.blockedUsers.add(blockedUserId);
    }
  }

  @override
  Future<void> submitReport({
    required String reporterUserId,
    String? reportedUserId,
    String? reportedDirectoryId,
    String? requestId,
    required String reason,
    String? details,
  }) async {
    // Demo mode: accepted silently
  }
}
