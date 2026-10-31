import 'package:flutter/material.dart';

import '../../data/models/collection.dart';
import '../../data/models/work.dart';
import 'cover_thumb.dart';

/// 歌单封面拼贴：空歌单显示占位图标，1 个作品显示单图，多个作品拼贴前 4 张。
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
