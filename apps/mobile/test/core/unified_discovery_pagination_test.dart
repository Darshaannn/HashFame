import 'package:flutter_test/flutter_test.dart';
import 'package:ggs_mobile/features/discovery/domain/creator_discovery_item.dart';
import 'package:ggs_mobile/features/discovery/domain/creator_search_filters.dart';

import '../support/fakes.dart';

void main() {
  group('Unified Discovery Pagination & Deduplication', () {
    test('with 20 registered and 20 imported unique creators and page size 20, both pages return all 40 creators exactly once', () async {
      final repo = FakeDiscoveryRepository(
        creators: [
          for (var i = 1; i <= 20; i++)
            CreatorDiscoveryItem(
              creatorId: 'reg-$i',
              displayName: 'Registered Creator $i',
            ),
          for (var i = 1; i <= 20; i++)
            CreatorDiscoveryItem(
              creatorId: 'dir-$i',
              displayName: 'Imported Creator $i',
            ),
        ],
      );

      final page1 = await repo.searchCreators(
        filters: const CreatorSearchFilters(),
        limit: 20,
        offset: 0,
      );
      expect(page1.items.length, 20);
      expect(page1.hasMore, isTrue);
      expect(page1.nextOffset, 20);

      final page2 = await repo.searchCreators(
        filters: const CreatorSearchFilters(),
        limit: 20,
        offset: page1.nextOffset!,
      );
      expect(page2.items.length, 20);
      expect(page2.hasMore, isFalse);

      final allIds = [
        ...page1.items.map((e) => e.creatorId),
        ...page2.items.map((e) => e.creatorId),
      ];
      expect(allIds.length, 40);
      expect(allIds.toSet().length, 40);
    });
  });
}
