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
  });
}
