import 'package:flutter/material.dart';

/// One focus stop per row. Move without saving, confirm with OK, cancel with Back.
class TvChoiceDialog<T> extends StatelessWidget {
  const TvChoiceDialog({
    super.key,
    required this.title,
    required this.selected,
    required this.options,
    this.descriptions = const {},
  });

  final Widget title;
  final T selected;
  final Map<T, String> options;
  final Map<T, String> descriptions;

  @override
  Widget build(BuildContext context) {
    final current = options.containsKey(selected)
        ? selected
        : options.keys.first;
    return AlertDialog(
      title: title,
      constraints: const BoxConstraints(minWidth: 300, maxWidth: 460),
      insetPadding: const EdgeInsets.symmetric(vertical: 16, horizontal: 24),
      contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in options.entries)
              ListTile(
                autofocus: current == entry.key,
                selected: selected == entry.key,
                title: Text(entry.value),
                subtitle: descriptions[entry.key] == null
                    ? null
                    : Text(descriptions[entry.key]!),
                trailing: selected == entry.key
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () => Navigator.of(context).pop(entry.key),
              ),
          ],
        ),
      ),
    );
  }
}
