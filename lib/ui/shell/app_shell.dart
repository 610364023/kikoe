import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/theme/app_theme.dart';
import '../home/home_page.dart';
import '../library/collection_page.dart';
import '../navigation/app_back.dart';
import '../navigation/app_routes.dart';
import '../player/mini_player.dart';
import '../profile/profile_page.dart';

/// 应用主框架：3 个标签页（首页 / 资料库 / 档案）+ 迷你播放器。
///
/// 详情 / 搜索 / 收藏子页等页面都压在**内部 Navigator** 上，因此
/// 底部导航栏与迷你播放器在除播放页外的所有页面中常驻；
/// 播放页由 [AppRoutes.openPlayer] 推到根 Navigator（全屏无导航栏）。
/// 底部导航下方只有 Scaffold 纯色底，不叠加无意义的 BackdropFilter 模糊。
///
/// 返回键层级见 [AppBack]：根 Navigator 覆盖层（播放页 / 全屏图片预览）
/// 先于本页被关闭；本页只负责内部 Navigator 页面、标签切换与退出应用。
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  /// 底部 Tab 索引由 [AppServices] 持有：详情页点击标签等场景可以请求切回首页。
  late final ValueNotifier<int> _index;

  static const List<Widget> _pages = [
    HomePage(),
    CollectionPage(),
    ProfilePage(),
  ];

  @override
  void initState() {
    super.initState();
    _index = context.read<AppServices>().shellTabIndex;
  }

  @override
  void dispose() {
    // _index 由 AppServices 持有并随其生命周期存在，这里不负责释放。
    super.dispose();
  }

  void _popToRoot() {
    final navigator = AppRoutes.shellNavigatorKey.currentState;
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

  /// 处理落在 AppShell 上的系统返回。
  ///
  /// 根 Navigator 上的播放页 / 全屏图片预览 / 根级弹层会先被弹出，因此走到
  /// 这里时只剩内部 Navigator：逐级返回内部页面（含页面自己的 PopScope，
  /// 例如首页全屏搜索预选框）→ 非首页标签切回首页 → 首页再返回退出应用。
  Future<void> _handleBack() async {
    final handled = await AppBack.handleShellBack(_index);
    if (!handled) SystemNavigator.pop();
  }

  Route<dynamic>? _onGenerateRoute(RouteSettings settings) {
    if (settings.name != Navigator.defaultRouteName) return null;
    return PageRouteBuilder<void>(
      pageBuilder: (_, __, ___) => _TabsView(index: _index, pages: _pages),
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final services = context.read<AppServices>();
    // 首页全屏搜索预选框展开时，隐藏底部导航与迷你播放器，让预选框铺满整屏。
    return ValueListenableBuilder<bool>(
      valueListenable: services.homeSearchMode,
      builder: (context, searchMode, _) {
        return PopScope(
          // AppShell 自己永不直接 pop：返回先交给内部 Navigator 与各页面
          // 的 PopScope（见 AppBack），最后才切换标签 / 退出应用。
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            unawaited(_handleBack());
          },
          child: Scaffold(
            body: Column(
              children: [
                Expanded(
                  child: Navigator(
                    key: AppRoutes.shellNavigatorKey,
                    onGenerateRoute: _onGenerateRoute,
                  ),
                ),
                if (!searchMode) const MiniPlayer(),
              ],
            ),
            bottomNavigationBar: searchMode
                ? null
                : DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppSurfaces.glassFallback(scheme),
                      border: Border(
                        top: BorderSide(color: AppSurfaces.glassBorder(scheme)),
                      ),
                    ),
                    child: ValueListenableBuilder<int>(
                      valueListenable: _index,
                      builder: (context, index, _) => NavigationBar(
                        selectedIndex: index,
                        onDestinationSelected: _onDestinationSelected,
                        backgroundColor: Colors.transparent,
                        destinations: const [
                          NavigationDestination(
                            icon: Icon(Icons.home_outlined),
                            selectedIcon: Icon(Icons.home_rounded),
                            label: '首页',
                          ),
                          NavigationDestination(
                            icon: Icon(Icons.video_library_outlined),
                            selectedIcon: Icon(Icons.video_library_rounded),
                            label: '资料库',
                          ),
                          NavigationDestination(
                            icon: Icon(Icons.person_outline_rounded),
                            selectedIcon: Icon(Icons.person_rounded),
                            label: '档案',
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        );
      },
    );
  }
}

/// 标签页容器（内部 Navigator 的根页面），保持各标签页状态。
class _TabsView extends StatelessWidget {
  const _TabsView({required this.index, required this.pages});

  final ValueNotifier<int> index;
  final List<Widget> pages;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: index,
      builder: (context, value, _) =>
          IndexedStack(index: value, children: pages),
    );
  }
}
