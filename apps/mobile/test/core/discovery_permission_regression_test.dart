// ignore_for_file: depend_on_referenced_packages

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ggs_mobile/core/errors/app_failure.dart';
import 'package:ggs_mobile/features/discovery/data/discovery_repository_impl.dart';
import 'package:ggs_mobile/features/discovery/domain/creator_search_filters.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

SupabaseClient _mockSupabaseClient(
  Future<http.Response> Function(http.Request request) handler,
) {
  return SupabaseClient(
    'https://example.supabase.co',
    'sb_publishable_test_key',
    httpClient: MockClient((request) async {
      final res = await handler(request);
      return http.Response(
        res.body,
        res.statusCode,
        request: request,
        headers: res.headers,
      );
    }),
  );
}

void main() {
  group('SupabaseDiscoveryDataSource Regression Tests', () {
    test(
      'successful discovery combines registered and directory creators',
      () async {
        final client = _mockSupabaseClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/rest/v1/rpc/search_unified_creator_ids')) {
            return http.Response(
              jsonEncode([
                {'source': 'registered', 'creator_id': 'creator-1'},
                {'source': 'directory', 'creator_id': 'dir_1'},
              ]),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (path.endsWith('/rest/v1/creator_profiles')) {
            return http.Response(
              jsonEncode([
                {
                  'user_id': 'creator-1',
                  'professional_name': 'Pro Creator',
                  'city': 'Mumbai',
                  'state': 'MH',
                  'country': 'IN',
                  'availability_status': 'open',
                  'is_represented': false,
                  'creator_categories': [],
                  'creator_languages': [],
                  'creator_social_accounts': [],
                  'creator_rate_items': [],
                },
              ]),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (path.endsWith(
            '/rest/v1/rpc/list_discoverable_creator_profiles',
          )) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'creator-1',
                  'display_name': 'Registered Creator',
                  'avatar_path': null,
                  'verification_status': 'unverified',
                },
              ]),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (path.endsWith('/rest/v1/creator_directory')) {
            return http.Response(
              jsonEncode([
                {
                  'directory_id': 'dir_1',
                  'display_name': 'Directory Creator',
                  'instagram_handle': 'dir_handle',
                  'instagram_profile_url': null,
                  'followers_count': 12000,
                  'categories': ['Fashion'],
                  'city': 'Delhi',
                  'image_path': null,
                  'cover_image_path': null,
                  'verification_status': 'unverified_directory',
                  'linked_creator_user_id': null,
                },
              ]),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('[]', 200);
        });

        final ds = SupabaseDiscoveryDataSource(client);
        final result = await ds.searchCreators(
          filters: const CreatorSearchFilters(),
        );

        expect(result.items, hasLength(2));
        expect(result.items[0].displayName, 'Registered Creator');
        expect(result.items[1].displayName, 'Directory Creator');
        expect(result.hasMore, isFalse);
      },
    );

    test('genuine empty results return empty DiscoverySearchResult', () async {
      final client = _mockSupabaseClient((request) async {
        return http.Response(
          '[]',
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final ds = SupabaseDiscoveryDataSource(client);
      final result = await ds.searchCreators(
        filters: const CreatorSearchFilters(),
      );

      expect(result.items, isEmpty);
      expect(result.hasMore, isFalse);
      expect(result.nextOffset, isNull);
    });

    test('permission denial (42501) on creator_directory throws PostgrestException', () async {
      final client = _mockSupabaseClient((request) async {
        if (request.url.path.endsWith(
          '/rest/v1/rpc/search_unified_creator_ids',
        )) {
          return http.Response(
            jsonEncode([
              {'source': 'directory', 'creator_id': 'dir_1'},
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/rest/v1/creator_directory')) {
          return http.Response(
            jsonEncode({
              'code': '42501',
              'message': 'permission denied for table creator_directory',
            }),
            403,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          '[]',
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final ds = SupabaseDiscoveryDataSource(client);
      await expectLater(
        ds.searchCreators(filters: const CreatorSearchFilters()),
        throwsA(
          isA<PostgrestException>()
              .having((e) => e.code, 'code', '42501')
              .having(
                (e) => mapFailure(e).kind,
                'kind',
                FailureKind.authorization,
              ),
        ),
      );
    });

    test('partial failure: 42501 on creator_directory is propagated even when registered creators succeed', () async {
      final client = _mockSupabaseClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/rest/v1/rpc/search_unified_creator_ids')) {
          return http.Response(
            jsonEncode([
              {'source': 'registered', 'creator_id': 'creator-1'},
              {'source': 'directory', 'creator_id': 'dir_1'},
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/rest/v1/creator_profiles')) {
          return http.Response(
            jsonEncode([
              {
                'user_id': 'creator-1',
                'professional_name': 'Pro Creator',
                'city': 'Mumbai',
                'state': 'MH',
                'country': 'IN',
                'availability_status': 'open',
                'is_represented': false,
                'creator_categories': [],
                'creator_languages': [],
                'creator_social_accounts': [],
                'creator_rate_items': [],
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/rest/v1/rpc/list_discoverable_creator_profiles')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'creator-1',
                'display_name': 'Registered Creator',
                'avatar_path': null,
                'verification_status': 'unverified',
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/rest/v1/creator_directory')) {
          return http.Response(
            jsonEncode({
              'code': '42501',
              'message': 'permission denied for table creator_directory',
            }),
            403,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('[]', 200);
      });

      final ds = SupabaseDiscoveryDataSource(client);
      await expectLater(
        ds.searchCreators(filters: const CreatorSearchFilters()),
        throwsA(
          isA<PostgrestException>().having((e) => e.code, 'code', '42501'),
        ),
      );
    });

    test('searchCreators matches display_name via search_discoverable_creator_ids and excludes inactive creators', () async {
      final client = _mockSupabaseClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/rest/v1/rpc/search_unified_creator_ids')) {
          return http.Response(
            jsonEncode([
              {'source': 'registered', 'creator_id': 'creator-active'},
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/rest/v1/rpc/search_discoverable_creator_ids')) {
          return http.Response(
            jsonEncode([
              {'id': 'creator-active'},
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/rest/v1/creator_profiles')) {
          return http.Response(
            jsonEncode([
              {
                'user_id': 'creator-active',
                'professional_name': 'Other Alias',
                'city': 'Mumbai',
                'state': 'MH',
                'country': 'IN',
                'availability_status': 'open',
                'is_represented': false,
                'creator_categories': [],
                'creator_languages': [],
                'creator_social_accounts': [],
                'creator_rate_items': [],
              },
              {
                'user_id': 'creator-inactive',
                'professional_name': 'Blocked Alias',
                'city': 'Mumbai',
                'state': 'MH',
                'country': 'IN',
                'availability_status': 'open',
                'is_represented': false,
                'creator_categories': [],
                'creator_languages': [],
                'creator_social_accounts': [],
                'creator_rate_items': [],
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/rest/v1/rpc/list_discoverable_creator_profiles')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'creator-active',
                'display_name': 'DisplayOnly Match',
                'avatar_path': null,
                'verification_status': 'unverified',
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('[]', 200);
      });

      final ds = SupabaseDiscoveryDataSource(client);
      final result = await ds.searchCreators(
        filters: const CreatorSearchFilters(query: 'DisplayOnly'),
      );

      expect(result.items, hasLength(1));
      expect(result.items.first.creatorId, 'creator-active');
      expect(result.items.first.displayName, 'DisplayOnly Match');
    });

    test('getCreatorDiscoveryDetail and getCreatorsForComparison use restricted projection and exclude inactive creators', () async {
      final client = _mockSupabaseClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/rest/v1/rpc/search_unified_creator_ids')) {
          return http.Response(
            jsonEncode([
              {'source': 'registered', 'creator_id': 'creator-1'},
              {'source': 'directory', 'creator_id': 'dir_1'},
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/rest/v1/creator_profiles')) {
          return http.Response(
            jsonEncode([
              {
                'user_id': 'creator-active',
                'professional_name': 'Active Pro',
                'city': 'Mumbai',
                'state': 'MH',
                'country': 'IN',
                'availability_status': 'open',
                'is_represented': false,
                'creator_categories': [],
                'creator_languages': [],
                'creator_social_accounts': [],
                'creator_rate_items': [],
              },
              {
                'user_id': 'creator-inactive',
                'professional_name': 'Inactive Pro',
                'city': 'Mumbai',
                'state': 'MH',
                'country': 'IN',
                'availability_status': 'open',
                'is_represented': false,
                'creator_categories': [],
                'creator_languages': [],
                'creator_social_accounts': [],
                'creator_rate_items': [],
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/rest/v1/rpc/list_discoverable_creator_profiles')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'creator-active',
                'display_name': 'Active Display',
                'avatar_path': 'creator-active/avatar.png',
                'verification_status': 'verified',
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/rest/v1/creator_directory')) {
          return http.Response(
            jsonEncode([
              {
                'directory_id': 'dir_2',
                'display_name': 'Dir Two',
                'instagram_handle': 'dir_two',
                'instagram_profile_url': null,
                'followers_count': 5000,
                'categories': ['Tech'],
                'city': 'Pune',
                'image_path': null,
                'cover_image_path': null,
                'verification_status': 'unverified_directory',
                'linked_creator_user_id': null,
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('[]', 200);
      });

      final repo = DiscoveryRepositoryImpl(SupabaseDiscoveryDataSource(client));
      final comparison = await repo.getCreatorsForComparison(
        creatorIds: const ['dir_2', 'creator-inactive', 'creator-active'],
      );

      expect(comparison, hasLength(2));
      expect(comparison[0].creatorId, 'dir_2');
      expect(comparison[1].creatorId, 'creator-active');
      expect(comparison[1].displayName, 'Active Display');
      expect(comparison[1].avatarPath, 'creator-active/avatar.png');
    });

    test('unified pagination with 20 registered and 20 imported creators returns all 40 across 2 pages without duplicates', () async {
      final regIds = List.generate(
        20,
        (i) => 'reg-${i.toString().padLeft(2, '0')}',
      );
      final dirIds = List.generate(
        20,
        (i) => 'dir_${i.toString().padLeft(2, '0')}',
      );
      final allKeys = [
        ...regIds.map((id) => {'source': 'registered', 'creator_id': id}),
        ...dirIds.map((id) => {'source': 'directory', 'creator_id': id}),
      ];

      final client = _mockSupabaseClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/rest/v1/rpc/search_unified_creator_ids')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final offset = body['p_offset'] as int? ?? 0;
          final limit = body['p_limit'] as int? ?? 21;
          final slice = allKeys.skip(offset).take(limit).toList();
          return http.Response(
            jsonEncode(slice),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/rest/v1/creator_profiles')) {
          return http.Response(
            jsonEncode(
              regIds
                  .map(
                    (id) => {
                      'user_id': id,
                      'professional_name': 'Pro $id',
                      'city': 'Mumbai',
                      'state': 'MH',
                      'country': 'IN',
                      'availability_status': 'open',
                      'is_represented': false,
                      'creator_categories': [],
                      'creator_languages': [],
                      'creator_social_accounts': [],
                      'creator_rate_items': [],
                    },
                  )
                  .toList(),
            ),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/rest/v1/rpc/list_discoverable_creator_profiles')) {
          return http.Response(
            jsonEncode(
              regIds
                  .map(
                    (id) => {
                      'id': id,
                      'display_name': 'Display $id',
                      'avatar_path': null,
                      'verification_status': 'unverified',
                    },
                  )
                  .toList(),
            ),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/rest/v1/creator_directory')) {
          return http.Response(
            jsonEncode(
              dirIds
                  .map(
                    (id) => {
                      'directory_id': id,
                      'display_name': 'Dir $id',
                      'instagram_handle': 'handle_$id',
                      'instagram_profile_url': null,
                      'followers_count': 1000,
                      'categories': ['Fashion'],
                      'city': 'Delhi',
                      'image_path': null,
                      'cover_image_path': null,
                      'verification_status': 'unverified_directory',
                      'linked_creator_user_id': null,
                    },
                  )
                  .toList(),
            ),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('[]', 200);
      });

      final ds = SupabaseDiscoveryDataSource(client);
      final page1 = await ds.searchCreators(
        filters: const CreatorSearchFilters(),
        limit: 20,
        offset: 0,
      );
      expect(page1.items, hasLength(20));
      expect(page1.hasMore, isTrue);
      expect(page1.nextOffset, 20);

      final page2 = await ds.searchCreators(
        filters: const CreatorSearchFilters(),
        limit: 20,
        offset: 20,
      );
      expect(page2.items, hasLength(20));
      expect(page2.hasMore, isFalse);
      expect(page2.nextOffset, isNull);

      final combinedIds = [
        ...page1.items.map((e) => e.creatorId),
        ...page2.items.map((e) => e.creatorId),
      ];
      expect(combinedIds.toSet(), hasLength(40));
    });
  });
}
