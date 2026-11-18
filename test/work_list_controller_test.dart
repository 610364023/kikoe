import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/constants.dart';
import 'package:kikoe/data/api/api_exception.dart';
import 'package:kikoe/data/api/kikoeru_api.dart';
import 'package:kikoe/data/models/work.dart';
import 'package:kikoe/state/work_list_controller.dart';

import 'helpers/fake_api.dart';

Work _work(int id, {bool nsfw = false, bool hasSubtitle = false}) =>
    Work(id: id, title: '作品$id', nsfw: nsfw, hasSubtitle: hasSubtitle);

WorkPage _page(
  List<Work> works, {
  int currentPage = 1,
  int pageSize = 2,
  int totalCount = 4,
}) => WorkPage(
  works: works,
  pagination: Pagination(
    currentPage: currentPage,
    pageSize: pageSize,
    totalCount: totalCount,
  ),
);

/// 可控的列表 API：记录调用参数、可注入错误 / 延迟 / 分页实现。
class _ListApi extends KikoeruApi {
  _ListApi() : super(baseUrl: 'https://fake.test');

  final List<WorkListCall> calls = [];
  WorkPage Function(int page)? handler;
  Object? error;
  Completer<void>? gate;

  Future<WorkPage> _run(
    int page, {
    int pageSize = ApiDefaults.pageSize,
    String? keyword,
    WorkOrder? order,
    SortDirection? sort,
    bool? subtitleOnly,
    int? seed,
  }) async {
    calls.add(
      WorkListCall(
        page: page,
        pageSize: pageSize,
        keyword: keyword,
        order: order,
        sort: sort,
        subtitleOnly: subtitleOnly,
        seed: seed,
      ),
    );
    final pending = gate;
    if (pending != null) await pending.future;
    if (error != null) throw error!;
    return handler?.call(page) ?? WorkPage.empty;
  }

  @override
  Future<WorkPage> fetchWorks({
    int page = 1,
    int pageSize = ApiDefaults.pageSize,
    String? keyword,
    WorkOrder? order,
    SortDirection? sort,
    bool? subtitleOnly,
    int? seed,
    Map<String, dynamic>? extraParams,
  }) => _run(
    page,
    pageSize: pageSize,
    keyword: keyword,
    order: order,
    sort: sort,
    subtitleOnly: subtitleOnly,
    seed: seed,
  );

  @override
  Future<WorkPage> searchWorks({
    required String keyword,
    int page = 1,
    int pageSize = ApiDefaults.pageSize,
    WorkOrder? order,
    SortDirection? sort,
    bool? subtitleOnly,
    int? seed,
  }) => _run(
    page,
    pageSize: pageSize,
    keyword: keyword,
    order: order,
    sort: sort,
    subtitleOnly: subtitleOnly,
    seed: seed,
  );
}

void main() {
  group('WorkQuery', () {
    test('默认值与 copyWith', () {
      const query = WorkQuery();
      expect(query.keyword, isNull);
      expect(query.order, WorkOrder.createDate);
      expect(query.sort, SortDirection.desc);
      expect(query.subtitleOnly, isFalse);
      expect(query.hideNsfw, isFalse);
      expect(query.pageSize, ApiDefaults.pageSize);
      expect(query.hasKeyword, isFalse);
      final withKeyword = query.copyWith(keyword: 'abc');
      expect(withKeyword.keyword, 'abc');
      expect(withKeyword.hasKeyword, isTrue);
      expect(withKeyword.copyWith(clearKeyword: true).keyword, isNull);
      expect(query.copyWith(order: WorkOrder.dlCount).order, WorkOrder.dlCount);
      expect(query.copyWith(subtitleOnly: true).subtitleOnly, isTrue);
    });

    test('相等性参与刷新判断', () {
      expect(const WorkQuery(), const WorkQuery());
      expect(const WorkQuery(keyword: 'a'), const WorkQuery(keyword: 'a'));
      expect(
        const WorkQuery(keyword: 'a') == const WorkQuery(keyword: 'b'),
        isFalse,
      );
      expect(const WorkQuery().hashCode, const WorkQuery().hashCode);
    });
  });

  group('WorkListController 分页', () {
    test('loadInitial 加载第一页并初始化', () async {
      final api = _ListApi()
        ..handler = (page) => page == 1
            ? _page([_work(1), _work(2)])
            : _page([], currentPage: page);
      final controller = WorkListController(
        api: api,
        query: const WorkQuery(pageSize: 2),
      );
      expect(controller.initialized, isFalse);
      expect(controller.works, isEmpty);
      await controller.loadInitial();
      expect(controller.initialized, isTrue);
      expect(controller.isLoading, isFalse);
      expect(controller.works.map((w) => w.id), [1, 2]);
      expect(controller.hasMore, isTrue);
      expect(api.calls.length, 1);
      expect(api.calls.single.page, 1);
      expect(api.calls.single.keyword, isNull);
      controller.dispose();
    });

    test('loadInitial 重复调用不重复请求，force 时重新加载', () async {
      final api = _ListApi()..handler = (page) => _page([_work(1), _work(2)]);
      final controller = WorkListController(
        api: api,
        query: const WorkQuery(pageSize: 2),
      );
      await controller.loadInitial();
      await controller.loadInitial();
      expect(api.calls.length, 1);
      await controller.loadInitial(force: true);
      expect(api.calls.length, 2);
      controller.dispose();
    });

    test('loadMore 追加下一页', () async {
      final api = _ListApi()
        ..handler = (page) => page == 1
            ? _page([_work(1), _work(2)])
            : _page([_work(3), _work(4)], currentPage: 2);
      final controller = WorkListController(
        api: api,
        query: const WorkQuery(pageSize: 2),
      );
      await controller.loadInitial();
      await controller.loadMore();
      expect(controller.works.map((w) => w.id), [1, 2, 3, 4]);
      expect(controller.hasMore, isFalse);
      expect(api.calls.map((c) => c.page), [1, 2]);
      // 没有更多时不再发起请求。
      await controller.loadMore();
      expect(api.calls.length, 2);
      controller.dispose();
    });

    test('跨页去重', () async {
      final api = _ListApi()
        ..handler = (page) => page == 1
            ? _page([_work(1), _work(2)])
            : _page([_work(2), _work(3)], currentPage: 2);
      final controller = WorkListController(
        api: api,
        query: const WorkQuery(pageSize: 2),
      );
      await controller.loadInitial();
      await controller.loadMore();
      expect(controller.works.map((w) => w.id), [1, 2, 3]);
      controller.dispose();
    });

    test('loading / loadingMore 状态在请求期间为 true', () async {
      final gate = Completer<void>();
      final api = _ListApi()..gate = gate;
      final controller = WorkListController(
        api: api,
        query: const WorkQuery(pageSize: 2),
      );
      final future = controller.loadInitial();
      expect(controller.isLoading, isTrue);
      gate.complete();
      await future;
      expect(controller.isLoading, isFalse);
      controller.dispose();
    });

    test('错误态可读且 initialized 为 true', () async {
      final api = _ListApi()
        ..error = ApiException('network down', type: ApiErrorType.network);
      final controller = WorkListController(
        api: api,
        query: const WorkQuery(pageSize: 2),
      );
      await controller.loadInitial();
      expect(controller.error, '网络连接失败，请检查网络或服务器地址');
      expect(controller.initialized, isTrue);
      expect(controller.isEmpty, isTrue);
      expect(controller.works, isEmpty);
      controller.dispose();
    });

    test('非 ApiException 错误给出通用文案', () async {
      final api = _ListApi()..error = StateError('boom');
      final controller = WorkListController(
        api: api,
        query: const WorkQuery(pageSize: 2),
      );
      await controller.loadInitial();
      expect(controller.error, '加载失败，请稍后重试');
      controller.dispose();
    });

    test('refresh 重新加载第一页并清空旧数据', () async {
      var version = 1;
      final api = _ListApi()
        ..handler = (page) => version == 1
            ? _page([_work(1), _work(2)])
            : _page([_work(9), _work(10)]);
      final controller = WorkListController(
        api: api,
        query: const WorkQuery(pageSize: 2),
      );
      await controller.loadInitial();
      version = 2;
      await controller.refresh();
      expect(controller.works.map((w) => w.id), [9, 10]);
      expect(api.calls.map((c) => c.page), [1, 1]);
      controller.dispose();
    });

    test('dispose 后返回的响应被忽略', () async {
      final gate = Completer<void>();
      final api = _ListApi()
        ..gate = gate
        ..handler = (page) => _page([_work(1), _work(2)]);
      final controller = WorkListController(
        api: api,
        query: const WorkQuery(pageSize: 2),
      );
      final future = controller.loadInitial();
      controller.dispose();
      gate.complete();
      await future;
      expect(controller.works, isEmpty);
    });
  });

  group('WorkListController 查询与过滤', () {
    test('updateQuery 重置并重新加载', () async {
      final api = _ListApi()..handler = (page) => _page([_work(1)]);
      final controller = WorkListController(
        api: api,
        query: const WorkQuery(pageSize: 2, order: WorkOrder.release),
      );
      await controller.loadInitial();
      await controller.updateQuery(
        const WorkQuery(pageSize: 2, order: WorkOrder.dlCount),
      );
      expect(controller.query.order, WorkOrder.dlCount);
      expect(api.calls.length, 2);
      // 相同查询不再触发。
      await controller.updateQuery(
        const WorkQuery(pageSize: 2, order: WorkOrder.dlCount),
      );
      expect(api.calls.length, 2);
      controller.dispose();
    });

    test('搜索查询走 searchWorks', () async {
      final api = _ListApi()..handler = (page) => _page([_work(1), _work(2)]);
      final controller = WorkListController(
        api: api,
        query: const WorkQuery(keyword: '  复仇  ', pageSize: 2),
      );
      await controller.loadInitial();
      expect(api.calls.single.keyword, '复仇');
      expect(controller.works.length, 2);
      controller.dispose();
    });

    test('hideNsfw 过滤', () async {
      final api = _ListApi()
        ..handler = (page) =>
            _page([_work(1), _work(2, nsfw: true), _work(3)], totalCount: 3);
      final controller = WorkListController(
        api: api,
        query: const WorkQuery(pageSize: 5, hideNsfw: true),
      );
      await controller.loadInitial();
      expect(controller.works.map((w) => w.id), [1, 3]);
      controller.dispose();
    });

    test('subtitleOnly 过滤并向接口传递 subtitle=1', () async {
      final api = _ListApi()
        ..handler = (page) => _page([
          _work(1, hasSubtitle: true),
          _work(2),
          _work(3, hasSubtitle: true),
        ], totalCount: 3);
      final controller = WorkListController(
        api: api,
        query: const WorkQuery(pageSize: 5, subtitleOnly: true),
      );
      await controller.loadInitial();
      expect(controller.works.map((w) => w.id), [1, 3]);
      expect(api.calls.single.subtitleOnly, isTrue);
      controller.dispose();
    });

    test('响应缺少分页信息时使用查询条件补齐', () async {
      final api = _ListApi()
        ..handler = (page) =>
            WorkPage(works: [_work(1), _work(2)], pagination: Pagination.empty);
      final controller = WorkListController(
        api: api,
        query: const WorkQuery(pageSize: 7),
      );
      await controller.loadInitial();
      expect(controller.pagination.currentPage, 1);
      expect(controller.pagination.pageSize, 7);
      expect(controller.pagination.totalCount, 0);
      expect(controller.hasMore, isFalse, reason: '无分页总数时不再继续加载');
      controller.dispose();
    });
  });

  group('并发与竞态', () {
    test('加载中切换查询不会永久停在 loading', () async {
      final gate = Completer<void>();
      final api = _ListApi()
        ..gate = gate
        ..handler = (page) => _page(
          [_work(page)],
          currentPage: page,
          pageSize: 1,
          totalCount: 10,
        );
      final controller = WorkListController(
        api: api,
        query: const WorkQuery(pageSize: 1),
      );
      final first = controller.loadInitial();
      expect(controller.isLoading, isTrue);

      // 首个请求尚未返回时切换筛选条件。
      final second = controller.updateQuery(
        const WorkQuery(order: WorkOrder.dlCount, pageSize: 1),
      );
      expect(controller.isLoading, isTrue, reason: '新查询应立即进入加载');

      api.gate = null;
      gate.complete();
      await first;
      await second;

      expect(controller.isLoading, isFalse);
      expect(controller.initialized, isTrue);
      expect(controller.works, isNotEmpty);
      controller.dispose();
      api.dispose();
    });
  });
}
