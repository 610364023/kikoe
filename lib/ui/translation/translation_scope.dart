import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../services/translation/translation_controller.dart';
import '../../services/translation/translation_models.dart';

/// 安全获取 [TranslationController]。
///
/// Provider 尚未接入（`app.dart` 还没加）或页面在独立测试中运行时返回 null，
/// 调用方回退显示原文，避免抛错。
TranslationController? maybeTranslationController(
  BuildContext context, {
  bool listen = true,
}) {
  try {
    return Provider.of<TranslationController>(context, listen: listen);
  } catch (_) {
    return null;
  }
}

/// 当前上下文是否具备某场景的翻译能力（已初始化 + 总开关 + 场景开关 + 已配置 Key）。
bool isTranslationAvailable(
  BuildContext context,
  TranslationScene scene, {
  bool listen = true,
}) {
  final controller = maybeTranslationController(context, listen: listen);
  if (controller == null) return false;
  return controller.ready &&
      controller.enabled &&
      controller.configured &&
      controller.isSceneEnabled(scene);
}
