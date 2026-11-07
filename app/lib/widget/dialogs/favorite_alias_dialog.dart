import 'package:flutter/material.dart';

/// A small dialog shown right after a device is added to the favorites.
///
/// The field is prefilled with the device alias, so the fastest path is just
/// pressing "保存" (or Enter). "跳过" keeps the original device name.
class FavoriteAliasDialog extends StatefulWidget {
  final String prefilledAlias;

  const FavoriteAliasDialog({required this.prefilledAlias});

  /// Returns the chosen alias, or null when the user skipped / cancelled.
  static Future<String?> open(BuildContext context, String prefilledAlias) {
    return showDialog<String>(
      context: context,
      builder: (_) => FavoriteAliasDialog(prefilledAlias: prefilledAlias),
    );
  }

  @override
  State<FavoriteAliasDialog> createState() => _FavoriteAliasDialogState();
}

class _FavoriteAliasDialogState extends State<FavoriteAliasDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.prefilledAlias);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    Navigator.of(context).pop(value.isEmpty ? null : value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('给这台设备起个名字'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '以后在列表里就用这个名字显示。留空或跳过则沿用对方原来的设备名。',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 15),
          TextField(
            controller: _controller,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(hintText: '设备名称'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('跳过'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('保存'),
        ),
      ],
    );
  }
}
