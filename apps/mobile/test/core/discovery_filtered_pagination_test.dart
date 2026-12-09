import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ggs_mobile/features/creator/domain/social_account.dart';
import 'package:ggs_mobile/features/discovery/data/discovery_repository_impl.dart';
import 'package:ggs_mobile/features/discovery/domain/creator_discovery_item.dart';
import 'package:ggs_mobile/features/discovery/domain/creator_search_filters.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../support/fakes.dart';

void main() {
  test(
    'filtering applies before pagination when first 20 records do not match',
    () async {
      final repo = FakeDiscoveryRepository(
        creators: [
          for (var i = 1; i <= 20; i++)
            CreatorDiscoveryItem(
              creatorId: 'delhi-$i',
              displayName: 'Delhi Creator $i',
              city: 'Delhi',
            ),
          for (var i = 1; i <= 5; i++)
            CreatorDiscoveryItem(
              creatorId: 'mumbai-$i',
              displayName: 'Mumbai Creator $i',
              city: 'Mumbai',
            ),
        ],
      );

      final page1 = await repo.searchCreators(
        filters: const CreatorSearchFilters(city: 'Mumbai'),
        limit: 20,
        offset: 0,
      );
      expect(page1.items.map((e) => e.creatorId), [
        'mumbai-1',
        'mumbai-2',
        'mumbai-3',
        'mumbai-4',
        'mumbai-5',
      ]);
      expect(page1.hasMore, isFalse);
    },
  );

  test(
    'SupabaseDiscoveryDataSource serializes SocialPlatform enums and numeric filters to RPC',
    () async {
      Map<String, dynamic>? capturedParams;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((request) async {
        final body = await utf8.decoder.bind(request).join();
        if (request.uri.path.endsWith('/rpc/search_unified_creator_ids')) {
          capturedParams = jsonDecode(body) as Map<String, dynamic>;
        }
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write('[]');
        await request.response.close();
      });

      final client = SupabaseClient(
        'http://127.0.0.1:${server.port}',
        'anon-key',
      );
      final dataSource = SupabaseDiscoveryDataSource(client);

      await dataSource.searchCreators(
        filters: const CreatorSearchFilters(
          minFollowers: 10000,
          maxFollowers: 500000,
          minRate: 5000,
          maxRate: 50000,
          platforms: [SocialPlatform.youtube, SocialPlatform.instagram],
        ),
        limit: 20,
        offset: 0,
      );

      expect(capturedParams, isNotNull);
      expect(capturedParams!['p_min_followers'], 10000);
      expect(capturedParams!['p_max_followers'], 500000);
      expect(capturedParams!['p_min_price'], 5000);
      expect(capturedParams!['p_max_price'], 50000);
      expect(capturedParams!['p_platforms'], ['youtube', 'instagram']);
    },
  );

  test(
    'SupabaseDiscoveryDataSource preserves secondary-platform matches returned by RPC',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((request) async {
        final path = request.uri.path;
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json;
        if (path.endsWith('/rpc/search_unified_creator_ids')) {
          request.response.write(
            jsonEncode([
              {'source': 'registered', 'creator_id': 'c-secondary-yt'},
            ]),
          );
        } else if (path.endsWith('/creator_profiles')) {
          request.response.write(
            jsonEncode([
              {
                'user_id': 'c-secondary-yt',
                'professional_name': 'IG Primary YT Secondary',
                'city': 'Mumbai',
                'country': 'IN',
                'availability_status': 'open',
                'is_represented': false,
                'creator_categories': [],
                'creator_languages': [],
                'creator_social_accounts': [
                  {
                    'platform': 'instagram',
                    'user_provided_follower_count': 50000,
                    'is_primary': true,
                  },
                  {
                    'platform': 'youtube',
                    'user_provided_follower_count': 15000,
                    'is_primary': false,
                  },
                ],
                'creator_rate_items': [],
              },
            ]),
          );
        } else if (path.endsWith('/rpc/list_discoverable_creator_profiles')) {
          request.response.write(
            jsonEncode([
              {
                'id': 'c-secondary-yt',
                'display_name': 'IG Primary YT Secondary',
                'avatar_url': null,
              },
            ]),
          );
        } else {
          request.response.write('[]');
        }
        await request.response.close();
      });

      final client = SupabaseClient(
        'http://127.0.0.1:${server.port}',
        'anon-key',
      );
      final dataSource = SupabaseDiscoveryDataSource(client);

      final result = await dataSource.searchCreators(
        filters: const CreatorSearchFilters(
          platforms: [SocialPlatform.youtube],
        ),
        limit: 20,
        offset: 0,
      );

      expect(result.items.map((e) => e.creatorId), ['c-secondary-yt']);
    },
  );

  test('SupabaseDiscoveryDataSource preserves secondary-platform matches returned by RPC', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));

    server.listen((request) async {
      final path = request.uri.path;
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json;
      if (path.endsWith('/rpc/search_unified_creator_ids')) {
        request.response.write(
          jsonEncode([
            {'source': 'registered', 'creator_id': 'c-secondary-yt'},
          ]),
        );
      } else if (path.endsWith('/creator_profiles')) {
        request.response.write(
          jsonEncode([
            {
              'user_id': 'c-secondary-yt',
              'professional_name': 'IG Primary YT Secondary',
              'city': 'Mumbai',
              'country': 'IN',
              'availability_status': 'open',
              'is_represented': false,
              'creator_categories': [],
              'creator_languages': [],
              'creator_social_accounts': [
                {
                  'platform': 'instagram',
                  'user_provided_follower_count': 50000,
                  'is_primary': true,
                },
                {
                  'platform': 'youtube',
                  'user_provided_follower_count': 15000,
                  'is_primary': false,
                },
              ],
              'creator_rate_items': [],
            },
          ]),
        );
      } else if (path.endsWith('/rpc/list_discoverable_creator_profiles')) {
        request.response.write(
          jsonEncode([
            {
              'id': 'c-secondary-yt',
              'display_name': 'IG Primary YT Secondary',
              'avatar_url': null,
            },
          ]),
        );
      } else {
        request.response.write('[]');
      }
      await request.response.close();
    });

    final client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'anon-key',
    );
    final dataSource = SupabaseDiscoveryDataSource(client);

    final result = await dataSource.searchCreators(
      filters: const CreatorSearchFilters(platforms: [SocialPlatform.youtube]),
      limit: 20,
      offset: 0,
    );

    expect(result.items.map((e) => e.creatorId), ['c-secondary-yt']);
  });
}
