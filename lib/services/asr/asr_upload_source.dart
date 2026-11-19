import 'package:flutter/foundation.dart';

import '../../core/utils/lyric_key.dart';
import '../../data/models/track.dart';
import '../work/work_track_cache.dart';

/// 一次 ASR 上传使用的音频来源。
///
/// - [track]：本地下载/压缩/上传时实际使用的曲目。优先同主文件名 MP3
///   （避免下载/压缩整段 WAV），没有时退回用户点选的原始曲目；
/// - [directUrl]：服务端提供的公开直链（百炼可直接抓取）时非空。存在直链时
///   完全跳过下载、WAV 压缩与 OSS 上传；
/// - [siblingMp3]：命中的同主文件名 MP3 节点（未命中为 null），用于日志/测试。
class AsrUploadSource {
  const AsrUploadSource({
    required this.track,
    this.directUrl = '',
    this.siblingMp3,
  });

  final PlayableTrack track;
  final String directUrl;
  final TrackNode? siblingMp3;

  bool get hasDirectUrl => directUrl.trim().isNotEmpty;

  bool get usedSiblingMp3 => siblingMp3 != null;
}

/// 服务端媒体直链可用性规则（纯函数，便于单测）。
///
/// 百炼文件转写会由阿里云服务端主动拉取 `file_urls`，不带我们自己的
/// `Authorization` 头。因此只有满足以下条件的地址才能直接交给百炼：
///
/// 1. 绝对 `http(s)://` 地址（相对路径/`oss://` 等不行）；
/// 2. host 不是 localhost / 私有 IP（阿里云服务端访问不到手机所在内网）；
/// 3. host 与当前服务器 [origin] 不同：同源媒体通常需要登录 Bearer 头，
///    百炼拉取会 401/403；第三方 CDN（如 ASMR One 的
///    `raw.kiko-play-niptan.one`）才可能是公开直链。
///
/// 不做 HEAD 探测：每次生成都发请求成本高，且 CDN 对客户端与阿里云的
/// 可达性可能不同。规则命中后直链仍可能被 CDN 拒绝（见 README/任务说明）。
class AsrDirectUrlRules {
  AsrDirectUrlRules._();

  /// 从曲目节点挑选一条可交给百炼抓取的公开直链；没有返回空字符串。
  ///
  /// 优先 `mediaDownloadUrl`（ASMR One 为第三方公开 CDN 直链），其次
  /// `mediaStreamUrl`（同源流通常需要鉴权，只有跨域公开时才会采用），
  /// 最后低码率流地址。
  static String resolveFor(TrackNode node, {required String apiOrigin}) {
    final candidates = <String?>[
      node.mediaDownloadUrl,
      node.mediaStreamUrl,
      node.streamLowQualityUrl,
    ];
    final seen = <String>{};
    for (final candidate in candidates) {
      final url = candidate?.trim() ?? '';
      if (url.isEmpty || !seen.add(url)) continue;
      if (isPublicDirect(url, apiOrigin: apiOrigin)) return url;
    }
    return '';
  }

  /// [rawUrl] 是否是可被第三方（百炼服务端）无鉴权拉取的公开直链。
  static bool isPublicDirect(String rawUrl, {required String apiOrigin}) {
    final url = rawUrl.trim();
    if (url.isEmpty) return false;
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    if (uri.scheme != 'http' && uri.scheme != 'https') return false;
    final host = uri.host.trim().toLowerCase();
    if (host.isEmpty) return false;
    if (_isLocalOrPrivateHost(host)) return false;
    final originHost = _hostOf(apiOrigin);
    // 服务器 origin 无法解析时保守拒绝：无法确认是否同源需要鉴权。
    if (originHost.isEmpty) return false;
    // 同源媒体（如 `https://api.asmr.one/api/media/stream/...`）通常需要
    // Bearer 鉴权，交给百炼只会得到 401；绝不使用。
    if (host == originHost) return false;
    return true;
  }

  static String _hostOf(String origin) {
    final trimmed = origin.trim();
    if (trimmed.isEmpty) return '';
    final uri = Uri.tryParse(trimmed);
    return uri?.host.trim().toLowerCase() ?? '';
  }

  static bool _isLocalOrPrivateHost(String host) {
    if (host == 'localhost' || host.endsWith('.localhost')) return true;
    if (host == '0.0.0.0') return true;
    final ipv6 = host.replaceAll('[', '').replaceAll(']', '');
    if (ipv6 == '::1' || ipv6 == '::') return true;
    if (ipv6.startsWith('fe80:') ||
        ipv6.startsWith('fc') ||
        ipv6.startsWith('fd') ||
        ipv6.startsWith('ff')) {
      return true;
    }
    return _isPrivateIpv4(host);
  }

  static bool _isPrivateIpv4(String host) {
    final parts = host.split('.');
    if (parts.length != 4) return false;
    final octets = <int>[];
    for (final part in parts) {
      if (part.isEmpty || part.length > 3) return false;
      final value = int.tryParse(part);
      if (value == null || value < 0 || value > 255) return false;
      octets.add(value);
    }
    final a = octets[0];
    final b = octets[1];
    if (a == 0 || a == 10 || a == 127) return true;
    if (a == 169 && b == 254) return true; // link-local
    if (a == 172 && b >= 16 && b <= 31) return true;
    if (a == 192 && b == 168) return true;
    if (a == 100 && b >= 64 && b <= 127) return true; // CGNAT
    return false;
  }
}

/// 同主文件名 MP3 匹配结果。
class AsrSiblingAudioMatch {
  const AsrSiblingAudioMatch({required this.node, required this.groupPath});

  final TrackNode node;
  final List<String> groupPath;
}

/// 在同一作品文件树中查找「同主文件名 MP3」（例如 `01.wav` → `01.mp3`）。
///
/// 同一作品的音轨经常同时提供 WAV / MP3 / FLAC 多个版本。生成歌词时优先
/// 复用已有 MP3：体积远小于 WAV，可省掉「下载整个 WAV + 本地压缩」的耗时。
class AsrSiblingMp3 {
  AsrSiblingMp3._();

  /// [nodes] 为 `/tracks` 接口返回的根节点列表。
  ///
  /// - 只接受 `audio` 节点、扩展名 `mp3`（大小写不敏感）；
  /// - 主文件名归一化后必须与 [normalizedTitle] 完全一致；
  /// - 排除当前节点（[excludeKey]）；
  /// - 优先同目录（[preferGroupPath]）的候选，避免不同文件夹同名音频误选；
  /// - 候选节点至少有一个可用音频地址/hash，否则选了也下载不了。
  static AsrSiblingAudioMatch? find(
    List<TrackNode> nodes, {
    required String normalizedTitle,
    required String excludeKey,
    List<String> preferGroupPath = const <String>[],
  }) {
    if (nodes.isEmpty || normalizedTitle.isEmpty) return null;
    AsrSiblingAudioMatch? samePath;
    AsrSiblingAudioMatch? otherPath;

    void visit(List<TrackNode> siblings, List<String> path) {
      for (final node in siblings) {
        if (node.isFolder) {
          visit(node.children, <String>[...path, node.title]);
          continue;
        }
        if (!node.isAudio) continue;
        if (node.extension != 'mp3') continue;
        if (node.key == excludeKey) continue;
        if (LyricKey.normalize(node.displayTitle) != normalizedTitle) continue;
        if (!_hasAudioSource(node)) continue;
        final match = AsrSiblingAudioMatch(node: node, groupPath: path);
        if (_samePath(path, preferGroupPath)) {
          samePath ??= match;
        } else {
          otherPath ??= match;
        }
      }
    }

    visit(nodes, const <String>[]);
    return samePath ?? otherPath;
  }

  static bool _hasAudioSource(TrackNode node) {
    if ((node.mediaStreamUrl ?? '').trim().isNotEmpty) return true;
    if ((node.mediaDownloadUrl ?? '').trim().isNotEmpty) return true;
    if ((node.streamLowQualityUrl ?? '').trim().isNotEmpty) return true;
    final hash = node.hash;
    return hash != null && hash.contains('/');
  }

  static bool _samePath(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// ASR 上传来源解析器：同主文件名 MP3 优先 + 服务端公开直链判断。
///
/// 文件树读取顺序：本地 [WorkTrackCache] 缓存 → [fetchTracks] 网络请求。
/// 任何一步失败都退回当前曲目，保证不会因为「找 MP3 / 找直链」让 ASR 失败。
class AsrUploadSourceResolver {
  AsrUploadSourceResolver({
    required this.apiOrigin,
    required this.fetchTracks,
    this.trackCache,
  });

  /// 当前服务器 origin（同源媒体需要鉴权，不能作为直链）。
  final String Function() apiOrigin;

  /// 拉取作品文件树（缓存未命中时使用）。
  final Future<List<TrackNode>> Function(int workId) fetchTracks;

  /// 作品文件树缓存（可为 null，跳过缓存）。
  final WorkTrackCache? trackCache;

  /// 解析一次上传使用的音频来源。
  Future<AsrUploadSource> resolve(PlayableTrack track) async {
    final original = track.audio;
    final normalizedTitle = LyricKey.normalize(track.title);

    final nodes = await _loadTrackTree(track.work.id);
    final sibling = normalizedTitle.isEmpty
        ? null
        : AsrSiblingMp3.find(
            nodes,
            normalizedTitle: normalizedTitle,
            excludeKey: original.key,
            preferGroupPath: track.groupPath,
          );

    final uploadTrack = sibling == null
        ? track
        : PlayableTrack(
            work: track.work,
            audio: sibling.node,
            subtitle: null,
            groupPath: sibling.groupPath,
            index: track.index,
          );

    final origin = apiOrigin();
    // 直链只取「最终选中的上传音频」：若命中同主文件名 MP3，即使原 WAV
    // 有公开直链，也优先上传体积更小的 MP3（避免百炼抓取整段 WAV），
    // 因此不再回退到原曲目的直链。
    final directUrl = AsrDirectUrlRules.resolveFor(
      uploadTrack.audio,
      apiOrigin: origin,
    );

    if (sibling != null) {
      debugPrint(
        '[asr] 使用同主文件名 MP3 作为上传来源: ${sibling.node.title}'
        '${directUrl.isEmpty ? '' : '（公开直链）'}',
      );
    } else if (directUrl.isNotEmpty) {
      debugPrint('[asr] 使用服务端公开直链: $directUrl');
    }

    return AsrUploadSource(
      track: uploadTrack,
      directUrl: directUrl,
      siblingMp3: sibling?.node,
    );
  }

  Future<List<TrackNode>> _loadTrackTree(int workId) async {
    if (workId <= 0) return const <TrackNode>[];
    final cache = trackCache;
    if (cache != null) {
      try {
        final cached = await cache.read(workId);
        if (cached != null && cached.nodes.isNotEmpty) return cached.nodes;
      } catch (_) {
        // 缓存读取失败：继续走网络。
      }
    }
    try {
      final nodes = await fetchTracks(workId);
      if (nodes.isNotEmpty && cache != null) {
        try {
          await cache.write(workId, nodes);
        } catch (_) {}
      }
      return nodes;
    } catch (error) {
      debugPrint('[asr] 读取作品文件树失败，跳过同主文件名 MP3 查找: $error');
      return const <TrackNode>[];
    }
  }
}
