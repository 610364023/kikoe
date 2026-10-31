// 开发辅助脚本：检查真实 tracks fixture 解析出的条目顺序与分组。
// 仅用于 QA 调试，不参与构建。
import 'dart:convert';
import 'dart:io';

import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/data/models/work.dart';

void main() {
  final sep = Platform.pathSeparator;
  final raw = File('docs${sep}probe_tracks.json').readAsStringSync();
  final workRaw = File('docs${sep}probe_work.json').readAsStringSync();
  final work = Work.fromJson(
      jsonDecode(workRaw) as Map<String, dynamic>);
  final nodes = (jsonDecode(raw) as List)
      .map((e) => TrackNode.fromJson(Map<String, dynamic>.from(e as Map)))
      .toList();
  final tracks = TrackTreeParser.parse(work, nodes);
  stdout.writeln('total=${tracks.length}');
  for (var i = 0; i < tracks.length; i++) {
    stdout.writeln(
        '$i\t${tracks[i].groupLabel}\t${tracks[i].rawTitle}\tsub=${tracks[i].subtitle?.title}');
  }
}
