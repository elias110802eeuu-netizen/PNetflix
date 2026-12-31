import 'package:flutter/material.dart';

import 'pill_tab_row.dart';
import '../../services/theme/app_colors.dart';
import '../../services/app_units.dart';

/// A reusable tabbed "Library" scaffold shared by the Media, Music, and Books
/// hubs so they all present their library content with a consistent design.
///
/// Each hub supplies its own [tabs]; the widget renders a [PillTabRow] +
/// [TabBarView], with no title of its own: the page around it has one, with
/// the way back, and the two were drawn one under the other. The same pill-tag
/// visual language Watch/Anime use for their own type switch, rather than the
/// underline-indicator [TabBar] this used to render.
class LibraryTabs extends StatefulWidget {
  final List<LibraryTab> tabs;
  final int initialIndex;

  const LibraryTabs({
    super.key,
    required this.tabs,
    this.initialIndex = 0,
  });

  @override
  State<LibraryTabs> createState() => _LibraryTabsState();
}

class _LibraryTabsState extends State<LibraryTabs>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late String _activeId;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: widget.tabs.length,
      vsync: this,
      initialIndex: widget.initialIndex,
    );
    _activeId = _idOf(widget.initialIndex);
    // Swiping the TabBarView (not just tapping a pill) must move the pill
    // selection too -- animateTo fires this listener at both ends.
    _tabController.addListener(() {
      if (_tabController.indexIsChanging) return;
      final id = _idOf(_tabController.index);
      if (id != _activeId) setState(() => _activeId = id);
    });
  }

  String _idOf(int index) => index.toString();

  void _selectPill(String id) {
    final index = int.parse(id);
    setState(() => _activeId = id);
    _tabController.animateTo(index);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    return Material(
      color: AppColors.canvas,
      child: Column(
        children: [
          Material(
            color: AppColors.bar,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: context.rem(AppRem.md),
                vertical: context.rem(AppRem.ms),
              ),
              child: PillTabRow(
                tabs: [
                  for (var i = 0; i < widget.tabs.length; i++)
                    SubTab(
                      id: _idOf(i),
                      label: widget.tabs[i].label,
                      icon: widget.tabs[i].icon,
                    ),
                ],
                activeId: _activeId,
                onSelected: _selectPill,
              ),
            ),
          ),
          Expanded(
            // The page around this one already left room for the status bar.
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: TabBarView(
                controller: _tabController,
                children: [
                  for (final tab in widget.tabs) tab.builder(context),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A single tab within a [LibraryTabs].
class LibraryTab {
  final String label;
  final IconData icon;
  final Widget Function(BuildContext) builder;

  const LibraryTab({
    required this.label,
    required this.icon,
    required this.builder,
  });
}

/// A shared empty-state used across library tabs.
class LibraryEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const LibraryEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: context.rem(3), color: AppColors.inkFaint),
          SizedBox(height: context.rem(AppRem.ms)),
          Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: AppType.bodyLg,
              color: AppColors.ink,
            ),
          ),
          SizedBox(height: context.rem(AppRem.snug)),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: context.rem(AppRem.xl)),
            child: Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: AppType.small, color: AppColors.inkSubtle),
            ),
          ),
        ],
      ),
    );
  }
}
