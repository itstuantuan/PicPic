import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viitor_cam/features/business_api.dart';
import 'package:viitor_cam/features/notebook.dart';
import 'package:viitor_cam/features/pages.dart';

class _AccountApi implements BusinessApi {
  int requests = 0;
  bool fail = true;
  @override
  Future<void> deleteAccount() async {
    requests++;
    if (fail) throw Exception('unavailable');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Notebook extends Notebook {
  bool cleared = false;
  @override
  Future<NotebookData> build() async =>
      const NotebookData('昵称', {}, [], [], [], []);
  @override
  Future<void> clearAccountData() async {
    cleared = true;
  }
}

void main() {
  testWidgets('注销需确认，平台失败保留会话，成功后清理本机数据并退出', (tester) async {
    final api = _AccountApi();
    final book = _Notebook();
    var logouts = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          businessProvider.overrideWithValue(api),
          logoutProvider.overrideWithValue(() {
            logouts++;
          }),
          notebookProvider.overrideWith(() => book),
        ],
        child: const MaterialApp(home: SettingsPage()),
      ),
    );
    Future<void> choose(String action) async {
      await tester.tap(find.text('注销账号'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
    }

    await choose('取消');
    expect(api.requests, 0);
    await choose('确认注销');
    expect(api.requests, 1);
    expect(logouts, 0);
    expect(book.cleared, false);
    api.fail = false;
    await choose('确认注销');
    expect(logouts, 1);
    expect(book.cleared, true);
  });
}
