import 'package:flutter/material.dart';

import '../../widgets/common/sectioned_hub_scaffold.dart';
import '../../utils/hub_controller.dart';
import '../../utils/search_scope.dart';
import '../anime/anime_page.dart';
import '../collection/collection_page.dart';
import '../catalog/type_catalog_page.dart';
import '../iptv/live_tv_page.dart';
import '../streaming/streaming_page.dart';

/// Media hub: everything together, Movies, Series, Streaming, and from the
/// menu Anime, Live TV and the user's Profile.
///
/// Sections are switched via [SectionTabs] and the menu beside it. The active section is driven by the shared
/// [HubController] so navigation stays in sync.
class MediaHub extends StatelessWidget {
  const MediaHub({super.key});

  /// The content of a section, without any bar around it.
  static Widget buildSection(String activeSection) {
    switch (activeSection) {
      case 'home':
        SearchScope.set(null);
        return const TypeCatalogPage(key: ValueKey('home'));
      case 'movies':
        SearchScope.set('movie');
        return const TypeCatalogPage(key: ValueKey('movie'), type: 'movie');
      case 'series':
        SearchScope.set('series');
        return const TypeCatalogPage(key: ValueKey('series'), type: 'series');
      case 'streaming':
        SearchScope.set(null);
        return const StreamingPage();
      case 'anime':
        SearchScope.set('anime');
        return const AnimePage();
      case 'iptv':
        SearchScope.set('iptv');
        return const LiveTvPage();
      case 'collection':
        SearchScope.set(null);
        return const CollectionPage();
      default:
        SearchScope.set(null);
        return const TypeCatalogPage(key: ValueKey('home'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SectionedHubScaffold(
      activeSectionOf: () => HubController.instance.mediaSection,
      buildSection: buildSection,
    );
  }
}
