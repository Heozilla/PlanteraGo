import 'package:material_ui/material_ui.dart';

import 'models.dart';

Future<ClockTime?> pickClockTime(BuildContext context, ClockTime initial) async {
  final picked = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: initial.hour, minute: initial.minute),
    initialEntryMode: TimePickerEntryMode.input,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
      child: child!,
    ),
  );
  return picked == null ? null : ClockTime.hm(picked.hour, picked.minute);
}

/// A time shown like a text field; tap to pick, optional clear button.
class ClockTimeField extends StatelessWidget {
  const ClockTimeField({
    super.key,
    required this.label,
    required this.value,
    this.onTap,
    this.onClear,
  });

  final String label;
  final String? value;
  final VoidCallback? onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: InputDecorator(
        isEmpty: value == null,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(Icons.schedule),
          suffixIcon: onClear == null
              ? null
              : IconButton(
                  tooltip: 'Bỏ giờ kết thúc',
                  onPressed: onClear,
                  icon: const Icon(Icons.close),
                ),
          border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
        ),
        child: value == null ? null : Text(value!),
      ),
    );
  }
}
