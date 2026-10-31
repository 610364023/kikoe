import 'package:flutter/material.dart';

import 'app.dart';
import 'app_services.dart';
import 'core/storage/local_store.dart';
import 'services/audio/audio_service_bootstrap.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppPaths.init();
  await AudioServiceBootstrap.init();
  final services = await AppServices.bootstrap();
  runApp(KikoeApp(services: services));
}
