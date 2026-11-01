import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../data/models/track.dart';
import '../translation/document_sheet.dart';

/// 打开台本文档的「查看/翻译」全屏 Sheet。
///
/// 原文通过 `KikoeruApi.fetchText` 拉取（匿名可用）；翻译由
/// [showDocumentTranslationSheet] 分块处理，未配置翻译服务或失败时逐块回退原文。
Future<void> showScriptDocumentSheet(
  BuildContext context, {
  required TrackNode node,
}) {
  final services = context.read<AppServices>();
  final url = node.mediaStreamUrl ?? node.mediaDownloadUrl ?? '';
  return showDocumentTranslationSheet(
    context,
    title: node.title,
    loadText: () => url.isEmpty
        ? Future<String>.error('该文档没有可访问的地址')
        : services.api.fetchText(url),
  );
}
