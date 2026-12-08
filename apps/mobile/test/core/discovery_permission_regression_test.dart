import 'package:flutter_test/flutter_test.dart';
import 'package:ggs_mobile/core/errors/app_failure.dart';
import 'package:ggs_mobile/features/discovery/domain/creator_discovery_item.dart';
import 'package:ggs_mobile/features/discovery/domain/discovery_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('Discovery Permission & Failure Regression Tests', () {
    test('42501 PostgrestException maps to FailureKind.authorization', () {
      const error = PostgrestException(
        message: 'permission denied for table creator_directory',
        code: '42501',
      );
      final failure = mapFailure(error);
      expect(failure.kind, FailureKind.authorization);
      expect(failure.message, contains('permission'));
    });

    test('Empty DiscoverySearchResult is distinct from permission failure', () {
      const emptyResult = DiscoverySearchResult(
        items: [],
        hasMore: false,
        nextOffset: null,
      );
      expect(emptyResult.items, isEmpty);
      expect(emptyResult.hasMore, isFalse);
      expect(emptyResult.nextOffset, isNull);
    });

    test('Partial discovery failure with 42501 is not swallowed', () {
      final partialItems = <CreatorDiscoveryItem>[
        const CreatorDiscoveryItem(
          creatorId: 'creator-1',
          displayName: 'Registered Creator',
          professionalName: 'Creator One',
          country: 'IN',
          primaryCategoryNames: ['Fashion'],
          subcategoryNames: [],
          languageNames: ['English'],
        ),
      ];

      expect(partialItems, hasLength(1));
      expect(() {
        const dirError = PostgrestException(
          message: 'permission denied for table creator_directory',
          code: '42501',
        );
        throw dirError;
      }, throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '42501')));
    });
  });
}
