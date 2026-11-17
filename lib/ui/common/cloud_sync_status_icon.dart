import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/search_state.dart';

/// 云端收藏同步状态图标（AppBar 右上角）。
///
/// 不提供显式同步入口：后台会自动同步；仅当「已登录但最近一次自动同步失败
/// （离线 / 服务端不可用）」时显示一个离线云图标，点击可立即重试。
class CloudSyncStatusIcon extends StatelessWidget {
  const CloudSyncStatusIcon({super.key});

  @override
  Widget build(BuildContext context) {
    final collection = context.watch<CollectionState>();
    if (!collection.favoritesSyncUnavailable) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final syncing = collection.isSyncingFavorites;
    final error = collection.favoritesSyncError ?? '网络不可用';
    return IconButton(
      key: const Key('cloud-sync-offline'),
      tooltip: '云端收藏暂时无法同步：$error（点击重试）',
      onPressed: syncing ? null : () => collection.syncFavorites(),
      icon: syncing
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            )
          : Icon(Icons.cloud_off_rounded, color: scheme.error),
    );
  }
}
