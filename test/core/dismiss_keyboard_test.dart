import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planterago/core/widgets/dismiss_keyboard.dart';

void main() {
  Widget app() => MaterialApp(
    builder: (context, child) => DismissKeyboard(child: child!),
    home: Scaffold(
      body: Column(
        children: [
          const TextField(key: Key('field')),
          ElevatedButton(key: const Key('button'), onPressed: () {}, child: const Text('OK')),
          const Expanded(child: SizedBox.expand(key: Key('empty'))),
        ],
      ),
    ),
  );

  FocusNode? focused() => FocusManager.instance.primaryFocus;
  bool fieldFocused(WidgetTester tester) =>
      focused()?.context?.findAncestorWidgetOfExactType<TextField>() != null;

  testWidgets('tap_on_empty_space_hides_keyboard', (tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.byKey(const Key('field')));
    await tester.pump();
    expect(fieldFocused(tester), isTrue);

    // The empty spacer provides coordinates. Its ancestor handles the gesture.
    await tester.tapAt(tester.getCenter(find.byKey(const Key('empty'))));
    await tester.pump();
    expect(fieldFocused(tester), isFalse);
  });

  testWidgets('tap_on_the_field_keeps_keyboard', (tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.byKey(const Key('field')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('field')));
    await tester.pump();
    expect(fieldFocused(tester), isTrue);
  });
}
