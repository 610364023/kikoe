import 'package:flutter/material.dart';

import '../../data/models/work.dart';
import '../player/player_page.dart';
import '../settings/server_setup_page.dart';
import '../work/work_detail_page.dart';

/// 页面路由集中管理，避免各模块互相硬编码跳转。
class AppRoutes {
  AppRoutes._();

  static Route<void> workDetail(Work work) => MaterialPageRoute(
        builder: (_) => WorkDetailPage(work: work),
      );

  /// 播放页：自底部上滑进入（退出时页面内可下滑关闭）。
  static Route<void> player() => PageRouteBuilder<void>(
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

  static Route<void> serverSetup({bool firstRun = false}) => MaterialPageRoute(
        builder: (_) => ServerSetupPage(firstRun: firstRun),
      );

  static Future<void> openWork(BuildContext context, Work work) =>
      Navigator.of(context).push(workDetail(work));

  static Future<void> openPlayer(BuildContext context) =>
      Navigator.of(context, rootNavigator: true).push(player());

  static Future<void> openServerSetup(BuildContext context,
          {bool firstRun = false}) =>
      Navigator.of(context).push(serverSetup(firstRun: firstRun));
}
