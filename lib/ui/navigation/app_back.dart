import 'package:flutter/material.dart';

import 'app_routes.dart';

/// 返回键（系统返回 / 返回手势 / 页面返回按钮）的统一层级约定与调度。
///
/// 返回键只作用于**当前可见的最上层页面**，从高到低依次为：
///
/// 1. 根 Navigator 上的全屏覆盖路由：播放页（[AppRoutes.openPlayer]）、
///    全屏图片预览、根级弹窗与底部弹层。它们由根 Navigator 直接弹出，
///    不会落到 AppShell 的返回拦截。
/// 2. AppShell 内部 Navigator 上的页面：作品详情、设置、歌单、ASR、
///    字幕管理等。由内部 Navigator 的 [NavigatorState.maybePop] 逐级弹出；
///    页面自己的 [PopScope]（例如首页全屏搜索预选框）优先消费返回，
///    此时不切换标签、也不退出应用。
/// 3. 非首页标签（资料库 / 档案）→ 切回首页。
/// 4. 首页根页面 → 退出应用。
///
/// 规则：
/// - **下层页面不得抢先处理返回**：历史问题里 Android 预测式返回手势按
///   WidgetsBindingObserver 注册顺序派发，压在播放页 / 全屏图片预览下方、
///   位于 AppShell 内部 Navigator 的详情页会抢到手势，表现为「返回先弹
///   播放页下面的页面，最后才关播放页」。预测式返回动画已临时禁用；
///   若重新启用，必须先让手势只作用于根 Navigator 的顶层路由。
/// - **页面自己的返回按钮只关闭该页面**，不通过下方 Navigator 的
///   `maybePop` 间接穿透。
/// - 播放页 / 图片预览这类根级覆盖层关闭后，页面栈回到 AppShell；
///   下一次返回才处理内部 Navigator 与标签。
class AppBack {
  AppBack._();

  /// 处理落在 AppShell 路由上的返回事件。
  ///
  /// 调用时机：根 Navigator 已无覆盖路由（播放页 / 全屏预览 / 根级弹层
  /// 都已被弹出），返回事件由 AppShell 的 [PopScope] 接管。
  ///
  /// 返回 `true` 表示返回事件已被消费（内部页面 / 搜索预选框 / 标签切换）；
  /// 返回 `false` 表示当前已在首页根页面，调用方应退出应用。
  static Future<bool> handleShellBack(ValueNotifier<int> tabIndex) async {
    // 2. AppShell 内部 Navigator：顶层页面及其 PopScope 优先。
    final navigator = AppRoutes.shellNavigatorKey.currentState;
    if (navigator != null && await navigator.maybePop()) return true;

    // 3. 非首页标签：切回首页（保持底部导航可用）。
    if (tabIndex.value != 0) {
      tabIndex.value = 0;
      return true;
    }

    // 4. 首页根页面：交给调用方退出应用。
    return false;
  }
}
