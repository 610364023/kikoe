import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../data/models/collection.dart';
import '../../data/models/dedicated_playlist.dart';
import '../../data/models/work.dart';
import 'cover_thumb.dart';

/// 收藏夹封面拼贴：空收藏夹显示占位图标，1 个作品显示单图，多个作品拼贴前 4 张。
class PlaylistCover extends StatelessWidget {
  const PlaylistCover({
    super.key,
    required this.playlist,
    this.size = 56,
    this.borderRadius = 12,
  });

  final LocalPlaylist playlist;
  final double size;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final works = playlist.works;
    Widget child;
    if (works.isEmpty) {
      child = ColoredBox(
        color: theme.colorScheme.surfaceContainerHighest,
        child: Icon(
          Icons.queue_music_rounded,
          size: size * 0.45,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    } else if (works.length == 1) {
      child = WorkCoverThumb(work: works.first, width: size, height: size);
    } else if (works.length == 2) {
      child = _twoRows(context, [works[0], works[1]]);
    } else {
      child = _fourCells(context, works.take(4).toList(growable: false));
    }
    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: child,
      ),
    );
  }

  Widget _twoRows(BuildContext context, List<Work> works) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: _cell(context, works[0])),
        Expanded(child: _cell(context, works[1])),
      ],
    );
  }

  Widget _fourCells(BuildContext context, List<Work> works) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _cell(context, works.isNotEmpty ? works[0] : null),
              ),
              Expanded(
                child: _cell(context, works.length > 1 ? works[1] : null),
              ),
            ],
          ),
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _cell(context, works.length > 2 ? works[2] : null),
              ),
              Expanded(
                child: _cell(context, works.length > 3 ? works[3] : null),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _cell(BuildContext context, Work? work) {
    if (work == null) {
      return ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
      );
    }
    return WorkCoverThumb(work: work);
  }
}

/// 专门播放列表封面缩略图：取首条目的 `coverUrl`，没有则显示占位图标。
///
/// 与 [PlaylistCover]（收藏夹作品拼贴）区分：专门播放列表的条目是单个文件，
/// 首条目的封面即代表整个列表。
class DedicatedPlaylistCover extends StatelessWidget {
  const DedicatedPlaylistCover({
    super.key,
    required this.playlist,
    this.size = 56,
    this.borderRadius = 12,
  });

  final DedicatedPlaylist playlist;
  final double size;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final services = context.read<AppServices>();
    final raw = playlist.entries.isEmpty
        ? null
        : playlist.entries.first.coverUrl;
    final resolved = (raw == null || raw.trim().isEmpty)
        ? ''
        : services.api.resolveMediaUrl(raw.trim());

    Widget child;
    if (resolved.isEmpty) {
      child = _placeholder(context);
    } else {
      child = CachedNetworkImage(
        imageUrl: resolved,
        httpHeaders: services.api.authHeadersFor(resolved),
        fit: BoxFit.cover,
        width: size,
        height: size,
        fadeInDuration: const Duration(milliseconds: 150),
        placeholder: (_, __) => _placeholder(context),
        errorWidget: (_, __, ___) => _placeholder(context),
      );
    }

    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: child,
      ),
    );
  }

  Widget _placeholder(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Icon(
        Icons.playlist_play_rounded,
        size: size * 0.45,
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}
