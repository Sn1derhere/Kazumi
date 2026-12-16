import 'package:flutter/material.dart';
import 'package:kazumi/bean/dialog/tv_choice_dialog.dart';
import 'package:kazumi/utils/tv.dart';
import 'package:kazumi/bean/settings/settings_list.dart';
import 'package:kazumi/bean/widget/kazumi_menu.dart';

class SettingsDropdownTile<T> extends StatefulWidget {
  const SettingsDropdownTile({
    super.key,
    required this.title,
    required this.value,
    required this.options,
    required this.onChanged,
    this.leading,
    this.description,
    this.icons = const {},
    this.fallbackLabel = '',
    this.enabled = true,
  });

  final Widget title;
  final IconData? leading;
  final Widget? description;
  final T value;
  final Map<T, String> options;
  final Map<T, IconData> icons;
  final ValueChanged<T> onChanged;
  final String fallbackLabel;
  final bool enabled;

  @override
  State<SettingsDropdownTile<T>> createState() =>
      _SettingsDropdownTileState<T>();
}

class _SettingsDropdownTileState<T> extends State<SettingsDropdownTile<T>> {
  final _controller = MenuController();

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled && widget.options.isNotEmpty;
    if (isTvBuild) {
      return SettingsTile(
        leading: widget.leading,
        title: widget.title,
        description: widget.description,
        enabled: enabled,
        value: Text(widget.options[widget.value] ?? widget.fallbackLabel),
        trailing: const Icon(Icons.arrow_drop_down_rounded),
        onPressed: (context) async {
          final value = await showDialog<T>(
            context: context,
            builder: (_) => TvChoiceDialog<T>(
              title: widget.title,
              selected: widget.value,
              options: widget.options,
            ),
          );
          if (mounted && value != null && value != widget.value) {
            widget.onChanged(value);
          }
        },
      );
    }
    return SettingsTile(
      leading: widget.leading,
      title: widget.title,
      description: widget.description,
      enabled: enabled,
      onPressed: (_) =>
          _controller.isOpen ? _controller.close() : _controller.open(),
      value: KazumiMenuButton(
        controller: _controller,
        enabled: enabled,
        builder: (_, _) =>
            Text(widget.options[widget.value] ?? widget.fallbackLabel),
        menuChildren: [
          for (final entry in widget.options.entries)
            KazumiMenuItem(
              label: entry.value,
              selected: entry.key == widget.value,
              leadingIcon: widget.icons[entry.key] == null
                  ? null
                  : Icon(widget.icons[entry.key]),
              requestFocusOnHover: false,
              onPressed: enabled ? () => widget.onChanged(entry.key) : null,
            ),
        ],
      ),
      trailing: const Icon(Icons.arrow_drop_down_rounded),
    );
  }
}
