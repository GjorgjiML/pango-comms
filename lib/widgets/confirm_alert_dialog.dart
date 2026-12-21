// Pango addition — Apache-2.0
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

class ConfirmAlertDialog extends StatelessWidget {
  const ConfirmAlertDialog({
    super.key,
    required this.title,
    required this.content,
    this.confirmText,
    this.cancelText,
    this.isDestructive = false,
    this.body,
  });

  final String title;
  final String content;
  final Widget? body;
  final String? confirmText;
  final String? cancelText;
  final bool isDestructive;

  @override
  Widget build(BuildContext context) {
    final confirmText = this.confirmText ?? 'Confirm';
    final cancelText = this.cancelText ?? 'Cancel';
    void cancel() => Navigator.of(context).pop(false);
    void confirm() => Navigator.of(context).pop(true);

    return ShadDialog.alert(
      title: Text(title),
      description: Padding(
        padding: const EdgeInsets.all(8.0),
        child: body ?? Text(content),
      ),
      actions: [
        ShadButton.secondary(
          key: const ValueKey('confirm-alert-cancel'),
          onPressed: cancel,
          child: Text(cancelText),
        ),
        if (isDestructive)
          ShadButton.destructive(
            key: const ValueKey('confirm-alert-confirm'),
            onPressed: confirm,
            child: Text(confirmText),
          )
        else
          ShadButton(
            key: const ValueKey('confirm-alert-confirm'),
            onPressed: confirm,
            child: Text(confirmText),
          ),
      ],
    );
  }

  static Future<bool> show({
    required BuildContext context,
    required String title,
    required String content,
    String? confirmText,
    String? cancelText,
    bool isDestructive = false,
    Widget? body,
  }) async {
    final result = await showShadDialog<bool>(
      context: context,
      builder: (context) => ConfirmAlertDialog(
        title: title,
        content: content,
        confirmText: confirmText,
        cancelText: cancelText,
        isDestructive: isDestructive,
        body: body,
      ),
    );
    return result ?? false;
  }
}
