import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/app_failure.dart';
import '../../creator/domain/creator_profile.dart';
import '../../creator/domain/rate_card.dart';
import '../../creator/domain/social_account.dart';
import '../domain/creator_discovery_item.dart';
import '../domain/creator_search_filters.dart';
import '../domain/discovery_repository.dart';

class SupabaseDiscoveryDataSource {
  SupabaseDiscoveryDataSource(this.client);
  final SupabaseClient client;

  static const _creatorColumns = '''
          user_id,
          professional_name,
          city,
          state,
          country,
          availability_status,
          is_represented,
          creator_categories(category_id, is_primary, categories(name, parent_id)),
          creator_languages(language_code, languages(name)),
          creator_social_accounts(platform, user_provided_follower_count),
          creator_rate_items(deliverable_type, price_amount, is_active)
        ''';

  static String _quoted(String value) {
    final escaped = value.replaceAll('\\', '\\\\').replaceAll('"', '\\"');
    return '"$escaped"';
  }

  Future<DiscoverySearchResult> searchCreators({
    required CreatorSearchFilters filters,
    int limit = 20,
    int offset = 0,
  }) async {
    final term = filters.query.trim();
    var query = client.from('creator_profiles').select(_creatorColumns);

    var skipRegistered = false;
    if (term.isNotEmpty) {
      final matchRows = await client.rpc(
        'search_discoverable_creator_ids',
        params: {'p_query': term},
      ) as List;
      final matchingIds = matchRows
          .map((r) => (r as Map)['id'] as String?)
          .whereType<String>()
          .toList();
      if (matchingIds.isEmpty) {
        skipRegistered = true;
      } else {
        query = query.inFilter('user_id', matchingIds);
      }
    }

    if (filters.city != null && filters.city!.isNotEmpty) {
      query = query.ilike('city', '%${filters.city}%');
    }
    if (filters.state != null && filters.state!.isNotEmpty) {
      query = query.ilike('state', '%${filters.state}%');
    }
    if (filters.availability != null) {
      query = query.eq('availability_status', filters.availability!.wire);
    }
    if (filters.isRepresented != null) {
      query = query.eq('is_represented', filters.isRepresented!);
    }

    final rows = skipRegistered
        ? const <dynamic>[]
        : await query.range(offset, offset + limit) as List;

    final userIds = rows
        .map((r) => (r as Map)['user_id'] as String?)
        .whereType<String>()
        .toSet()
        .toList();
    final profileById = <String, Map<String, dynamic>>{};
    if (userIds.isNotEmpty) {
      final profileRows = await client.rpc(
        'list_discoverable_creator_profiles',
        params: {'p_user_ids': userIds},
      ) as List;
      for (final p in profileRows) {
        final pMap = Map<String, dynamic>.from(p as Map);
        final id = pMap['id'] as String?;
        if (id != null) {
          profileById[id] = pMap;
        }
      }
    }

    final items = <CreatorDiscoveryItem>[];
    for (final row in rows) {
      final rowMap = Map<String, dynamic>.from(row as Map);
      final uid = rowMap['user_id'] as String?;
      if (uid == null || !profileById.containsKey(uid)) {
        continue;
      }
      rowMap['profiles'] = profileById[uid];
      final item = _mapRowToDiscoveryItem(rowMap);
      if (_matchesInMemoryFilters(item, filters)) {
        items.add(item);
      }
    }

    // 2. Query creator directory (Unclaimed & Directory listings)
    try {
      var dirQuery = client.from('creator_directory').select('''
            directory_id,
            display_name,
            instagram_handle,
            instagram_profile_url,
            followers_count,
            categories,
            city,
            image_path,
            cover_image_path,
            verification_status,
            linked_creator_user_id
          ''');

      if (term.isNotEmpty) {
        final q = _quoted('%$term%');
        dirQuery = dirQuery.or(
          'display_name.ilike.$q,instagram_handle.ilike.$q',
        );
      }

      if (filters.city != null && filters.city!.isNotEmpty) {
        dirQuery = dirQuery.ilike('city', '%${filters.city}%');
      }

      final dirResponse = await dirQuery.range(offset, offset + limit);
      final dirRows = dirResponse as List;

      for (final row in dirRows) {
        final dMap = Map<String, dynamic>.from(row as Map);
        // If directory profile is linked to an existing registered creator already in items, skip duplicate
        final linkedId = dMap['linked_creator_user_id'] as String?;
        if (linkedId != null && items.any((i) => i.creatorId == linkedId)) {
          continue;
        }

        final item = _mapDirectoryRowToDiscoveryItem(dMap);
        if (_matchesInMemoryFilters(item, filters)) {
          items.add(item);
        }
      }
    } catch (error) {
      logReadFailure('creator directory', error);
      // Permission errors must always surface; a failed directory read must
      // not look like a successful empty search.
      if (error is PostgrestException && error.code == '42501') rethrow;
      if (items.isEmpty) rethrow;
    }

    final hasMore = items.length > limit;
    final nextOffset = hasMore ? offset + limit : null;

    return DiscoverySearchResult(
      items: items.take(limit).toList(),
      nextOffset: nextOffset,
      hasMore: hasMore,
    );
  }

  CreatorDiscoveryItem _mapDirectoryRowToDiscoveryItem(
    Map<String, dynamic> row,
  ) {
    final catList =
        (row['categories'] as List?)?.map((e) => e.toString()).toList() ?? [];
    final followers = row['followers_count'] is int
        ? row['followers_count'] as int
        : int.tryParse(row['followers_count']?.toString() ?? '');

    return CreatorDiscoveryItem(
      creatorId: row['directory_id'] as String,
      displayName: row['display_name'] as String? ?? '',
      professionalName: row['instagram_handle'] != null
          ? '@${row['instagram_handle']}'
          : null,
      avatarPath: row['image_path'] as String?,
      city: row['city'] as String?,
      country: 'IN',
      primaryCategoryNames: catList,
      subcategoryNames: const [],
      languageNames: const ['English', 'Hindi'],
      primaryPlatform: SocialPlatform.instagram,
      totalFollowers: followers,
      startingRate: null,
      startingRateDeliverable: null,
      availabilityStatus: AvailabilityStatus.open,
      isRepresented: false,
    );
  }

  bool _matchesInMemoryFilters(
    CreatorDiscoveryItem item,
    CreatorSearchFilters filters,
  ) {
    if (filters.minFollowers != null &&
        (item.totalFollowers == null ||
            item.totalFollowers! < filters.minFollowers!)) {
      return false;
    }
    if (filters.maxFollowers != null &&
        (item.totalFollowers == null ||
            item.totalFollowers! > filters.maxFollowers!)) {
      return false;
    }
    if (filters.minRate != null &&
        (item.startingRate == null || item.startingRate! < filters.minRate!)) {
      return false;
    }
    if (filters.maxRate != null &&
        (item.startingRate == null || item.startingRate! > filters.maxRate!)) {
      return false;
    }
    if (filters.platforms.isNotEmpty &&
        (item.primaryPlatform == null ||
            !filters.platforms.contains(item.primaryPlatform))) {
      return false;
    }
    return true;
  }

  CreatorDiscoveryItem _mapRowToDiscoveryItem(Map<String, dynamic> row) {
    final profile = row['profiles'] as Map<String, dynamic>? ?? {};
    final catList = row['creator_categories'] as List? ?? [];
    final langList = row['creator_languages'] as List? ?? [];
    final socials = row['creator_social_accounts'] as List? ?? [];
    final rates = row['creator_rate_items'] as List? ?? [];

    final primaryCats = <String>[];
    final subCats = <String>[];
    for (final c in catList) {
      final cat = c['categories'] as Map<String, dynamic>?;
      if (cat != null && cat['name'] != null) {
        if (cat['parent_id'] == null) {
          primaryCats.add(cat['name'] as String);
        } else {
          subCats.add(cat['name'] as String);
        }
      }
    }

    final langs = <String>[];
    for (final l in langList) {
      final lang = l['languages'] as Map<String, dynamic>?;
      if (lang != null && lang['name'] != null) {
        langs.add(lang['name'] as String);
      }
    }

    SocialPlatform? primaryPlatform;
    int totalFollowers = 0;
    for (final s in socials) {
      final pStr = s['platform'] as String?;
      final p = SocialPlatform.values.where((v) => v.name == pStr).firstOrNull;
      if (p != null && primaryPlatform == null) {
        primaryPlatform = p;
      }
      final count = s['user_provided_follower_count'] as int?;
      if (count != null) totalFollowers += count;
    }

    double? startRate;
    DeliverableType? rateDeliverable;
    for (final r in rates) {
      if (r['is_active'] == true) {
        final amount = double.tryParse(r['price_amount'].toString());
        if (amount != null && (startRate == null || amount < startRate)) {
          startRate = amount;
          final dStr = r['deliverable_type'] as String?;
          rateDeliverable = DeliverableType.values
              .where((v) => v.name == dStr)
              .firstOrNull;
        }
      }
    }

    final availStr = row['availability_status'] as String? ?? 'open';
    final avail =
        AvailabilityStatus.values
            .where((v) => v.name == availStr)
            .firstOrNull ??
        AvailabilityStatus.open;

    return CreatorDiscoveryItem(
      creatorId: row['user_id'] as String,
      displayName: profile['display_name'] as String? ?? '',
      professionalName: row['professional_name'] as String?,
      avatarPath: profile['avatar_path'] as String?,
      city: row['city'] as String?,
      state: row['state'] as String?,
      country: row['country'] as String? ?? 'IN',
      primaryCategoryNames: primaryCats,
      subcategoryNames: subCats,
      languageNames: langs,
      primaryPlatform: primaryPlatform,
      totalFollowers: totalFollowers > 0 ? totalFollowers : null,
      startingRate: startRate,
      startingRateDeliverable: rateDeliverable,
      availabilityStatus: avail,
      isRepresented: row['is_represented'] as bool? ?? false,
    );
  }
}

class DiscoveryRepositoryImpl implements DiscoveryRepository {
  DiscoveryRepositoryImpl(this.dataSource);
  final SupabaseDiscoveryDataSource dataSource;

  @override
  Future<DiscoverySearchResult> searchCreators({
    required CreatorSearchFilters filters,
    int limit = 20,
    int offset = 0,
  }) {
    return dataSource.searchCreators(
      filters: filters,
      limit: limit,
      offset: offset,
    );
  }

  @override
  Future<CreatorDiscoveryItem?> getCreatorDiscoveryDetail({
    required String creatorId,
  }) async {
    // If it's a directory ID (starts with dir_), query creator_directory directly
    if (creatorId.startsWith('dir_')) {
      final row = await dataSource.client
          .from('creator_directory')
          .select()
          .eq('directory_id', creatorId)
          .maybeSingle();
      return row == null
          ? null
          : dataSource._mapDirectoryRowToDiscoveryItem(row);
    }

    final row = await dataSource.client
        .from('creator_profiles')
        .select(SupabaseDiscoveryDataSource._creatorColumns)
        .eq('user_id', creatorId)
        .maybeSingle();
    if (row == null) return null;

    final profileRows = await dataSource.client.rpc(
      'list_discoverable_creator_profiles',
      params: {
        'p_user_ids': [creatorId],
      },
    ) as List;
    if (profileRows.isEmpty) return null;

    final rowMap = Map<String, dynamic>.from(row);
    rowMap['profiles'] = Map<String, dynamic>.from(profileRows.first as Map);
    return dataSource._mapRowToDiscoveryItem(rowMap);
  }

  @override
  Future<List<CreatorDiscoveryItem>> getCreatorsForComparison({
    required List<String> creatorIds,
  }) async {
    if (creatorIds.isEmpty) return const [];

    final dirIds = creatorIds.where((id) => id.startsWith('dir_')).toList();
    final regIds = creatorIds.where((id) => !id.startsWith('dir_')).toList();
    final byId = <String, CreatorDiscoveryItem>{};

    if (dirIds.isNotEmpty) {
      final dirRows =
          await dataSource.client
                  .from('creator_directory')
                  .select()
                  .inFilter('directory_id', dirIds)
              as List;
      for (final row in dirRows) {
        final item = dataSource._mapDirectoryRowToDiscoveryItem(
          Map<String, dynamic>.from(row as Map),
        );
        byId[item.creatorId] = item;
      }
    }

    if (regIds.isNotEmpty) {
      final regRows =
          await dataSource.client
                  .from('creator_profiles')
                  .select(SupabaseDiscoveryDataSource._creatorColumns)
                  .inFilter('user_id', regIds)
              as List;
      final profileRows = await dataSource.client.rpc(
        'list_discoverable_creator_profiles',
        params: {'p_user_ids': regIds},
      ) as List;
      final profileById = <String, Map<String, dynamic>>{};
      for (final p in profileRows) {
        final pMap = Map<String, dynamic>.from(p as Map);
        final id = pMap['id'] as String?;
        if (id != null) profileById[id] = pMap;
      }
      for (final row in regRows) {
        final rowMap = Map<String, dynamic>.from(row as Map);
        final uid = rowMap['user_id'] as String?;
        if (uid == null || !profileById.containsKey(uid)) continue;
        rowMap['profiles'] = profileById[uid];
        final item = dataSource._mapRowToDiscoveryItem(rowMap);
        byId[item.creatorId] = item;
      }
    }

    return creatorIds
        .map((id) => byId[id])
        .whereType<CreatorDiscoveryItem>()
        .toList();
  }
}
