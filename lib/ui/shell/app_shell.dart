import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../downloads/downloads_page.dart';
import '../home/home_page.dart';
import '../library/collection_page.dart';
import '../player/mini_player.dart';
import '../search/search_page.dart';
import '../settings/settings_page.dart';

/// 应用主框架：5 个标签页 + 全局迷你播放器。
///
/// 详情 / 搜索 / 收藏子页等页面都压在**内部 Navigator** 上，因此
/// 底部导航栏与迷你播放器在除播放页外的所有页面中常驻；
/// 播放页由 [AppRoutes.openPlayer] 推到根 Navigator（全屏无导航栏）。
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final ValueNotifier<int> _index = ValueNotifier<int>(0);

  static const List<Widget> _pages = [
    HomePage(),
    SearchPage(),
    CollectionPage(),
    DownloadsPage(),
    SettingsPage(),
  ];

  @override
  void dispose() {
    _index.dispose();
    super.dispose();
  }

  void _popToRoot() {
    final navigator = _navigatorKey.currentState;
    if (navigator == null) return;
    if (navigator.canPop()) {
      navigator.popUntil((route) => route.isFirst);
    }
  }

  void _onDestinationSelected(int value) {
    final sameTab = value == _index.value;
    if (sameTab) {
      _popToRoot();
      return;
    }
    _popToRoot();
    _index.value = value;
  }

  Route<dynamic>? _onGenerateRoute(RouteSettings settings) {
    if (settings.name != Navigator.defaultRouteName) return null;
    return PageRouteBuilder<void>(
      pageBuilder: (_, __, ___) => _TabsView(
        index: _index,
        pages: _pages,
      ),
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        final navigator = _navigatorKey.currentState;
        if (navigator != null && navigator.canPop()) {
          navigator.maybePop();
          return;
        }
        if (_index.value != 0) {
          _index.value = 0;
          return;
        }
        SystemNavigator.pop();
      },
      child: Scaffold(
        body: Column(
          children: [
            Expanded(
              child: Navigator(
                key: _navigatorKey,
                onGenerateRoute: _onGenerateRoute,
              ),
            ),
            const MiniPlayer(),
          ],
        ),
        bottomNavigationBar: ValueListenableBuilder<int>(
          valueListenable: _index,
          builder: (context, index, _) => NavigationBar(
            selectedIndex: index,
            onDestinationSelected: _onDestinationSelected,
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded),
                label: '首页',
              ),
              NavigationDestination(
                icon: Icon(Icons.search_outlined),
                selectedIcon: Icon(Icons.search_rounded),
                label: '搜索',
              ),
              NavigationDestination(
                icon: Icon(Icons.favorite_outline_rounded),
                selectedIcon: Icon(Icons.favorite_rounded),
                label: '收藏',
              ),
              NavigationDestination(
                icon: Icon(Icons.download_outlined),
                selectedIcon: Icon(Icons.download_rounded),
                label: '下载',
              ),
              NavigationDestination(
                icon: Icon(Icons.settings_outlined),
                selectedIcon: Icon(Icons.settings_rounded),
                label: '设置',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 标签页容器（内部 Navigator 的根页面），保持各标签页状态。
class _TabsView extends StatelessWidget {
  const _TabsView({required this.index, required this.pages});

  final ValueListenable<int> index;
  final List<Widget> pages;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: index,
      builder: (context, value, _) => IndexedStack(
        index: value,
        children: pages,
      ),
    );
  }
}

