import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/state/downloads_state.dart';
import 'package:kikoe/ui/downloads/downloads_page.dart';

import '../helpers/fake_downloads_state.dart';
import '../helpers/settle.dart';
import '../helpers/test_app.dart';
import '../helpers/test_data.dart';

void main() {
  late TestHarness harness;
  late FakeDownloadsState downloads;

  setUp(() async {
    harness = await TestHarness.create(
      downloadsBuilder: (services) => downloads = FakeDownloadsState(services),
    );
  });

  tearDown(() {
    harness.dispose();
  });

  testWidgets('下载页空状态与存储统计', (tester) async {
    await setPhoneSurface(tester);
    downloads.fakeStats = const StorageStats(
      downloadsBytes: 0,
      audioCacheBytes: 0,
      lyricsBytes: 0,
    );
    await tester.pumpWidget(harness.app(const DownloadsPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);

    expect(find.text('下载'), findsWidgets);
    expect(find.text('暂无下载任务'), findsOneWidget);
    // 存储统计条的三项。
    expect(find.text('下载'), findsWidgets);
    expect(find.text('缓存'), findsWidgets);
    expect(find.text('歌词'), findsWidgets);

    await tester.tap(find.text('已完成'));
    await pumpFrames(tester, count: 6);
    expect(find.text('还没有已下载的作品'), findsOneWidget);
  });

  testWidgets('下载页展示进行中任务与已完成作品', (tester) async {
    await setPhoneSurface(tester);
    downloads
      ..fakeTasks = [TestData.downloadTask()]
      ..fakeDownloadedWorks = [TestData.downloadedWork()]
      ..fakeStats = const StorageStats(
        downloadsBytes: 14500000,
        audioCacheBytes: 3200000,
        lyricsBytes: 120000,
      );
    await tester.pumpWidget(harness.app(const DownloadsPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);

    expect(find.text('进行中 (1)'), findsOneWidget);
    expect(find.text('已完成 (1)'), findsOneWidget);
    expect(find.text('Track1 第1轨'), findsOneWidget);
    expect(find.byTooltip('全部暂停'), findsOneWidget);
    // 任务状态与传输速度。
    expect(find.text('下载中'), findsWidgets);
    expect(find.textContaining('KB/s'), findsWidgets);
    // 存储统计显示非零值。
    expect(find.textContaining('MB'), findsWidgets);

    await tester.tap(find.text('已完成 (1)'));
    await pumpFrames(tester, count: 8);
    expect(find.text(TestData.work(2).title), findsWidgets);
    expect(find.text('播放'), findsWidgets);
    expect(find.byTooltip('删除下载'), findsWidgets);
  });

  testWidgets('进行中任务支持暂停 / 取消操作', (tester) async {
    await setPhoneSurface(tester);
    downloads.fakeTasks = [
      TestData.downloadTask(),
    ];
    await tester.pumpWidget(harness.app(const DownloadsPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);

    await tester.tap(find.byTooltip('暂停'));
    await pumpFrames(tester, count: 4);
    await tester.tap(find.byTooltip('取消'));
    await pumpFrames(tester, count: 4);
    // 假实现不改变任务状态，但按钮可用、无异常。
    expect(find.text('Track1 第1轨'), findsOneWidget);
  });
}
