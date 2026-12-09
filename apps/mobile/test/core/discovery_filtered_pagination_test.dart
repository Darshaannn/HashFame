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

  test('SupabaseDiscoveryDataSource serializes SocialPlatform enums and numeric filters to RPC', () async {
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
  });
}
