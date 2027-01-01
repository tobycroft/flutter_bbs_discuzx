import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bbs_discuzx/config/theme.dart';
import 'package:bbs_discuzx/core/api_client.dart';
import 'package:bbs_discuzx/data/models.dart';
import 'package:bbs_discuzx/data/repositories.dart';
import 'package:bbs_discuzx/state/search_history.dart';
import 'package:bbs_discuzx/ui/screens/search_screen.dart';

class _SearchRepo extends AppRepository {
  _SearchRepo(this.keywords, this.tokens) : super(ApiClient());

  final List<String> keywords;
  final List<String> tokens;

  @override
  Future<SearchResult> searchAll(
    String keyword, {
    int fid = 0,
    int beforeTid = 0,
    int limit = 20,
    String turnstileToken = '',
  }) async {
    keywords.add(keyword);
    tokens.add(turnstileToken);
    return SearchResult(
      list: [
        ThreadRow.fromJson({'tid': 101, 'title': '搜索结果主题'}),
      ],
    );
  }
}

void main() {
  test('SearchHistoryStore 去重、置顶并保持上限', () async {
    SharedPreferences.setMockInitialValues({
      searchHistoryKey: List.generate(15, (i) => '旧词$i'),
    });
    final store = SearchHistoryStore();
    final after = await store.record('旧词5');
    expect(after.first, '旧词5');
    expect(after.length, maxSearchHistory);
    expect(after.where((e) => e == '旧词5').length, 1);

    final removed = await store.remove('旧词5');
    expect(removed.contains('旧词5'), isFalse);
    expect(await store.clear(), isEmpty);
    expect(await store.load(), isEmpty);
  });

  testWidgets('搜索页不常驻验证，点击搜索时才触发 Turnstile 并携带 token', (tester) async {
    SharedPreferences.setMockInitialValues({
      searchHistoryKey: ['历史关键词'],
    });
    final queried = <String>[];
    final tokens = <String>[];
    final repo = _SearchRepo(queried, tokens);
    var verifyCalls = 0;

    Future<void> pumpSearch() => tester.pumpWidget(
          ProviderScope(
            overrides: [repositoryProvider.overrideWithValue(repo)],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: SearchScreen(
                verifyTurnstile: (_) async {
                  verifyCalls++;
                  return 'mock-token';
                },
              ),
            ),
          ),
        );

    await pumpSearch();
    await tester.pumpAndSettle();

    expect(find.text('搜索历史'), findsOneWidget);
    expect(find.text('历史关键词'), findsOneWidget);
    expect(find.text('搜索主题标题'), findsOneWidget);
    expect(find.text('人机验证'), findsNothing);
    expect(verifyCalls, 0);

    await tester.enterText(find.byType(TextField), '新关键词');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(verifyCalls, 1);
    expect(queried, ['新关键词']);
    expect(tokens, ['mock-token']);
    expect(find.text('搜索结果主题'), findsOneWidget);

    // 已验证 token 在有效期内复用，不必再次弹出验证。
    await tester.enterText(find.byType(TextField), '第二个词');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(verifyCalls, 1);
    expect(queried, ['新关键词', '第二个词']);
    expect(tokens, ['mock-token', 'mock-token']);

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpSearch();
    await tester.pumpAndSettle();
    expect(find.text('新关键词'), findsOneWidget);
    expect(find.text('历史关键词'), findsOneWidget);
  });

  testWidgets('默认路径点击搜索弹出人机验证对话框，取消则不发请求', (tester) async {
    SharedPreferences.setMockInitialValues({searchHistoryKey: []});
    final queried = <String>[];
    final tokens = <String>[];
    final repo = _SearchRepo(queried, tokens);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [repositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const SearchScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('人机验证'), findsNothing);

    await tester.enterText(find.byType(TextField), '未验证词');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(find.text('人机验证'), findsOneWidget);
    expect(queried, isEmpty);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('人机验证'), findsNothing);
    expect(queried, isEmpty);
  });
}
