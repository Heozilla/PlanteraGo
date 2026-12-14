import 'package:material_ui/material_ui.dart';

/// Hides the keyboard when the user taps anywhere that is not a text field or another control.
///
/// Wraps the whole app (MaterialApp.builder), so it also covers dialogs and bottom sheets. Buttons,
/// list items and text fields still win their own taps: this only receives taps nothing else took.
class DismissKeyboard extends StatelessWidget {
  const DismissKeyboard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: child,
    );
  }
}
