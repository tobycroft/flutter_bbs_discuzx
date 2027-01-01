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
import 'package:bbs_discuzx/ui/widgets/turnstile_widget.dart';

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

  testWidgets('搜索页显示历史记录，底部搜索框可发起搜索并写入历史', (tester) async {
    SharedPreferences.setMockInitialValues({
      searchHistoryKey: ['历史关键词'],
    });
    final queried = <String>[];
    final tokens = <String>[];
    final repo = _SearchRepo(queried, tokens);
    final turnstile = TurnstileController()..token.value = 'mock-token';
    addTearDown(turnstile.dispose);

    Future<void> pumpSearch() => tester.pumpWidget(
          ProviderScope(
            overrides: [repositoryProvider.overrideWithValue(repo)],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: SearchScreen(turnstileController: turnstile),
            ),
          ),
        );

    await pumpSearch();
    await tester.pumpAndSettle();

    expect(find.text('搜索历史'), findsOneWidget);
    expect(find.text('历史关键词'), findsOneWidget);
    expect(find.text('搜索主题标题'), findsOneWidget);
    expect(
      tester.getCenter(find.text('搜索历史')).dy,
      lessThan(tester.getCenter(find.text('搜索主题标题')).dy),
    );

    await tester.enterText(find.byType(TextField), '新关键词');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(queried, ['新关键词']);
    expect(tokens, ['mock-token']);
    expect(find.text('搜索结果主题'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpSearch();
    await tester.pumpAndSettle();
    expect(find.text('新关键词'), findsOneWidget);
    expect(find.text('历史关键词'), findsOneWidget);
  });

  testWidgets('未完成人机验证时拦截搜索，拿到 token 后自动搜索', (tester) async {
    SharedPreferences.setMockInitialValues({searchHistoryKey: []});
    final queried = <String>[];
    final tokens = <String>[];
    final repo = _SearchRepo(queried, tokens);
    final turnstile = TurnstileController();
    addTearDown(turnstile.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [repositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: SearchScreen(
            initialKeyword: '待验证词',
            turnstileController: turnstile,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('请完成人机验证后搜索'), findsOneWidget);
    expect(queried, isEmpty);

    turnstile.token.value = 'fresh-token';
    await tester.pumpAndSettle();

    expect(queried, ['待验证词']);
    expect(tokens, ['fresh-token']);
    expect(find.text('搜索结果主题'), findsOneWidget);
  });
}
