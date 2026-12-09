import 'package:flutter_test/flutter_test.dart';
import 'package:ggs_mobile/features/discovery/domain/creator_discovery_item.dart';
import 'package:ggs_mobile/features/discovery/domain/creator_search_filters.dart';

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
}
