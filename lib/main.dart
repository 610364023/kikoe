import 'dart:async';

import 'package:flutter/material.dart';

import 'app.dart';
import 'app_services.dart';
import 'core/db/app_database.dart';
import 'core/storage/local_store.dart';
import 'services/audio/audio_service_bootstrap.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppPaths.init();
  // 数据库先于任何 store 打开：正常情况下失败立即暴露；真机上一次打开失败
  // （例如磁盘满/文件损坏）不应导致无法进入应用，降级为「只读缓存 + 内存态」。
  try {
    await AppDatabase.instance.open();
  } catch (error, stack) {
    debugPrint('[db] 打开失败，进入降级模式: $error');
    debugPrintStack(stackTrace: stack);
  }
  await AudioServiceBootstrap.init();
  final services = await AppServices.bootstrap();
  runApp(KikoeApp(services: services));
  // 会话恢复/校验需要网络，放在首帧之后，避免弱网冷启动白屏。
  unawaited(services.auth.initialize());
}
