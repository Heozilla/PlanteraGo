import 'package:material_ui/material_ui.dart';

import '../../core/text.dart';
import '../provinces/provinces.dart';

/// Bottom sheet listing the 34 provinces with an accent-insensitive search.
/// Returns the chosen code, or null.
Future<String?> showProvincePicker(BuildContext context, {String? selected}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _ProvincePicker(selected: selected),
  );
}

class _ProvincePicker extends StatefulWidget {
  const _ProvincePicker({this.selected});

  final String? selected;

  @override
  State<_ProvincePicker> createState() => _ProvincePickerState();
}

class _ProvincePickerState extends State<_ProvincePicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final query = foldVietnamese(_query.trim());
    final matches = kProvinces
        .where((p) => query.isEmpty || foldVietnamese(p.name).contains(query))
        .toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              key: const Key('province.search'),
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Tìm tỉnh/thành',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
          ),
          Expanded(
            child: matches.isEmpty
                ? const Center(child: Text('Không tìm thấy tỉnh/thành'))
                : ListView.builder(
                    itemCount: matches.length,
                    itemBuilder: (context, i) {
                      final p = matches[i];
                      return ListTile(
                        title: Text(p.shortName),
                        subtitle: Text(p.name),
                        trailing: p.code == widget.selected ? const Icon(Icons.check) : null,
                        onTap: () => Navigator.pop(context, p.code),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
