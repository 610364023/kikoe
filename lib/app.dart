import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'app_services.dart';
import 'core/constants.dart';
import 'core/theme/app_theme.dart';
import 'data/models/collection.dart';
import 'services/media/media_resolver.dart';
import 'state/app_settings.dart';
import 'state/asr_state.dart';
import 'services/tags/tag_catalog.dart';
import 'state/auth_state.dart';
import 'state/downloads_state.dart';
import 'state/playback/playback_controller.dart';
import 'state/playback/player_controller.dart';
import 'state/search_state.dart';
import 'ui/shell/app_shell.dart';

/// 应用根组件：负责构建全部长期存活的依赖并注入 Provider。
class KikoeApp extends StatefulWidget {
  const KikoeApp({super.key, required this.services});

  final AppServices services;

  @override
  State<KikoeApp> createState() => _KikoeAppState();
}

class _KikoeAppState extends State<KikoeApp> {
  late final AppServices _services;
  late final MediaResolver _mediaResolver;
  late final CollectionState _collection;
  late final SearchState _search;
  late final DownloadsState _downloads;
  late final AsrState _asr;
  late final PlaybackController _playback;

  @override
  void initState() {
    super.initState();
    _services = widget.services;
    _mediaResolver = MediaResolver(_services);
    _collection = CollectionState();
    _search = SearchState(
      api: _services.api,
      historyLimit: _services.settings.searchHistoryLimit,
    );
    _downloads = DownloadsState(_services);
    _downloads.initialize();
    _asr = AsrState(_services);
    _asr.initialize();
    _playback = createPlaybackController(
      _services,
      mediaResolver: _mediaResolver,
      onHistory: (HistoryEntry entry) => _collection.recordHistory(entry),
    );
  }

  @override
  void dispose() {
    _playback.dispose();
    _downloads.dispose();
    _asr.dispose();
    _search.dispose();
    _collection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<AppServices>.value(value: _services),
        Provider<MediaResolver>.value(value: _mediaResolver),
        ChangeNotifierProvider<AppSettings>.value(value: _services.settings),
        ChangeNotifierProvider<AuthState>.value(value: _services.auth),
        ChangeNotifierProvider<PlaybackController>.value(value: _playback),
        ChangeNotifierProvider<DownloadsState>.value(value: _downloads),
        ChangeNotifierProvider<AsrState>.value(value: _asr),
        ChangeNotifierProvider<SearchState>.value(value: _search),
        ChangeNotifierProvider<CollectionState>.value(value: _collection),
        ChangeNotifierProvider<TagCatalog>.value(
          value: _services.tagCatalog,
        ),
      ],
      child: const _MaterialAppRoot(),
    );
  }
}

class _MaterialAppRoot extends StatelessWidget {
  const _MaterialAppRoot();

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettings>();
    final seed = settings.seedColor;
    final themeMode = settings.themeMode;

    final lightScheme = AppTheme.light(primary: seed).colorScheme;
    final darkScheme = AppTheme.dark(primary: seed).colorScheme;
    return MaterialApp(
      title: AppInfo.appName,
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: AppTheme.fromScheme(lightScheme).copyWith(
        extensions: [AppColors.fromScheme(lightScheme)],
      ),
      darkTheme: AppTheme.fromScheme(darkScheme).copyWith(
        extensions: [AppColors.fromScheme(darkScheme)],
      ),
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [
        Locale('zh', 'CN'),
        Locale('zh', 'TW'),
        Locale('en', 'US'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const AppShell(),
    );
  }
}

