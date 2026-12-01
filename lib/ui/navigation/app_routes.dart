import 'package:flutter/material.dart';

import '../../data/models/work.dart';
import '../player/player_page.dart';
import '../settings/server_setup_page.dart';
import '../shell/app_shell.dart';
import '../welcome/welcome_page.dart';
import '../work/work_detail_page.dart';

/// 页面路由集中管理，避免各模块互相硬编码跳转。
class AppRoutes {
  AppRoutes._();

  /// AppShell 内部 Navigator 的全局 key。
  ///
  /// 播放页等压在全屏根 Navigator 上的页面需要打开详情页时，不能直接用
  /// 自己的 context（会压到根 Navigator 上、脱离 AppShell，导致底栏与迷你
  /// 播放器消失）；先关闭自身，再通过本 key 把页面压回内部 Navigator。
  static final GlobalKey<NavigatorState> shellNavigatorKey =
      GlobalKey<NavigatorState>();

  static Route<void> workDetail(Work work) =>
      MaterialPageRoute(builder: (_) => WorkDetailPage(work: work));

  /// 播放页：自底部上滑进入（退出时页面内可下滑关闭）。
  ///
  /// `opaque: false` 必须保持：播放页在页内跟手下滑时尚未触发路由反向动画，
  /// 若路由为不透明，Overlay 会把下层 AppShell 移出舞台，滑动过程中只能看到
  /// 黑色背景；保持非不透明才能透出原界面。下层交互由路由自带的
  /// [ModalBarrier] 拦截（本路由 `barrierColor` 为 null，不额外压暗）。
  static Route<void> player() => PageRouteBuilder<void>(
    opaque: false,
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (_, __, ___) => const PlayerPage(),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 1),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      );
    },
  );

  static Route<void> serverSetup({bool firstRun = false}) =>
      MaterialPageRoute(builder: (_) => ServerSetupPage(firstRun: firstRun));

  static Route<void> shell() =>
      MaterialPageRoute(builder: (_) => const AppShell());

  static Route<bool> welcome({bool firstRun = false}) =>
      MaterialPageRoute<bool>(builder: (_) => WelcomePage(firstRun: firstRun));

  static Future<void> openWork(BuildContext context, Work work) =>
      Navigator.of(context).push(workDetail(work));

  /// 在 AppShell 的内部 Navigator 上打开作品详情页。
  ///
  /// 调用前应先关闭当前全屏页面（如播放页），否则详情页会被它盖住。
  static Future<void> openWorkOnShell(Work work) async {
    final navigator = shellNavigatorKey.currentState;
    if (navigator == null) return;
    await navigator.push(workDetail(work));
  }

  static Future<void> openPlayer(BuildContext context) =>
      Navigator.of(context, rootNavigator: true).push(player());

  static Future<void> openServerSetup(
    BuildContext context, {
    bool firstRun = false,
  }) => Navigator.of(context).push(serverSetup(firstRun: firstRun));

  /// 在根 Navigator 上打开全屏欢迎引导页。
  static Future<bool?> openWelcome(
    BuildContext context, {
    bool firstRun = false,
  }) => Navigator.of(
    context,
    rootNavigator: true,
  ).push(welcome(firstRun: firstRun));
}
