import 'package:flutter/material.dart';
import 'package:localsend_app/gen/strings.g.dart';

/// A small dialog shown right after a device is added to the favorites.
///
/// The field is prefilled with the device alias, so the fastest path is just
/// pressing the save button (or Enter). Skipping keeps the original device name.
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
      title: Text(t.favoriteDialog.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t.favoriteDialog.description,
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 15),
          TextField(
            controller: _controller,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(hintText: t.favoriteDialog.hint),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: Text(t.favoriteDialog.skip),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(t.favoriteDialog.save),
        ),
      ],
    );
  }
}
