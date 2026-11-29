import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/shared/coach_marks/coach_mark_button.dart';
import 'package:mobile/shared/coach_marks/coach_mark_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Screen extends StatefulWidget {
  final String id;
  const _Screen(this.id);

  @override
  State<_Screen> createState() => _ScreenState();
}

class _ScreenState extends State<_Screen> {
  final _first = GlobalKey();
  final _missing = GlobalKey(); // không gắn vào widget nào
  final _last = GlobalKey();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(
          children: [
            CoachMarkButton(
              id: widget.id,
              steps: () => [
                CoachStep(target: _first, title: '${widget.id} đầu', description: 'a'),
                CoachStep(target: _missing, title: '${widget.id} ẩn', description: 'b'),
                CoachStep(target: _last, title: '${widget.id} cuối', description: 'c'),
              ],
            ),
            Text('mục đầu', key: _first),
            const SizedBox(height: 2000),
            Text('mục cuối', key: _last),
          ],
        ),
      ),
    );
  }
}

Future<void> _load([Map<String, Object> values = const {}]) async {
  SharedPreferences.setMockInitialValues(values);
  await CoachMarkStore.instance.load();
}

/// Chờ hết độ trễ tự chạy rồi để lớp phủ hiện xong.
Future<void> _waitAutoRun(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('lần đầu tự chạy, bỏ qua mục không hiển thị, xem xong thì không tự chạy lại', (tester) async {
    await _load();
    await tester.pumpWidget(const MaterialApp(home: _Screen('a')));
    await _waitAutoRun(tester);

    expect(find.text('a đầu'), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);
    await _tap(tester, 'Tiếp');
    expect(find.text('a cuối'), findsOneWidget);
    // Mục nằm ngoài màn hình được cuộn vào tầm nhìn.
    expect(tester.getTopLeft(find.text('mục cuối')).dy, lessThan(600));
    await _tap(tester, 'Xong');
    expect(find.text('a cuối'), findsNothing);
    expect(CoachMarkStore.instance.isSeen('a'), isTrue);

    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pumpWidget(const MaterialApp(home: _Screen('a')));
    await _waitAutoRun(tester);
    expect(find.text('a đầu'), findsNothing);
  });

  testWidgets('"Bỏ qua tất cả" tắt tự chạy ở mọi màn, nút ? vẫn xem lại được', (tester) async {
    await _load();
    await tester.pumpWidget(const MaterialApp(home: _Screen('a')));
    await _waitAutoRun(tester);
    await _tap(tester, 'Bỏ qua tất cả');

    // Đọc lại từ bộ nhớ máy như khi mở app lần sau.
    await CoachMarkStore.instance.load();
    await tester.pumpWidget(const MaterialApp(home: _Screen('b')));
    await _waitAutoRun(tester);
    expect(find.text('b đầu'), findsNothing);

    await tester.tap(find.byTooltip('Hướng dẫn'));
    await tester.pumpAndSettle();
    expect(find.text('b đầu'), findsOneWidget);
    expect(find.text('Bỏ qua tất cả'), findsNothing);
    await _tap(tester, 'Đóng');
    expect(find.text('b đầu'), findsNothing);
  });

  testWidgets('nút Back đóng hướng dẫn và giữ nguyên màn hình', (tester) async {
    await _load();
    await tester.pumpWidget(const MaterialApp(home: _Screen('a')));
    await _waitAutoRun(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _waitAutoRun(tester);

    expect(find.text('a đầu'), findsNothing);
    expect(find.text('mục đầu'), findsOneWidget);
  });

  testWidgets('chỉ tab đang hiển thị tự chạy, phần giới thiệu chung chỉ hiện một lần', (tester) async {
    await _load();
    var index = 1;
    late StateSetter setIndex;
    await tester.pumpWidget(MaterialApp(
      home: StatefulBuilder(builder: (context, setState) {
        setIndex = setState;
        return IndexedStack(
          index: index,
          children: [
            for (final (i, id) in const ['a', 'b'].indexed)
              CoachMarkScope(
                active: i == index,
                introId: 'main',
                intro: () => const [CoachStep(title: 'chào mừng', description: 'x')],
                child: _Screen(id),
              ),
          ],
        );
      }),
    ));
    await _waitAutoRun(tester);

    expect(find.text('chào mừng'), findsOneWidget);
    await _tap(tester, 'Tiếp');
    expect(find.text('b đầu'), findsOneWidget);
    await _tap(tester, 'Tiếp');
    await _tap(tester, 'Tiếp');
    expect(find.text('Xem lại hướng dẫn'), findsOneWidget);
    await _tap(tester, 'Xong');

    setIndex(() => index = 0);
    await tester.pump();
    await _waitAutoRun(tester);
    expect(find.text('a đầu'), findsOneWidget);
    expect(find.text('chào mừng'), findsNothing);
    expect(find.text('1/2'), findsOneWidget);
    await _tap(tester, 'Bỏ qua tất cả');
  });
}
