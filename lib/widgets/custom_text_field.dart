// Pango addition — Apache-2.0
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

class CustomTextField extends StatefulWidget {
  const CustomTextField({
    super.key,
    this.controller,
    this.focusNode,
    this.hintText,
    this.textAlign,
    this.minLines,
    this.maxLines,
    this.onSubmitted,
    this.keyboardType,
    this.autofillHints,
    this.obscureText = false,
    this.textInputAction,
    this.hasError = false,
    this.autofocus = false,
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? hintText;
  final TextAlign? textAlign;
  final int? minLines;
  final int? maxLines;
  final ValueChanged<String>? onSubmitted;
  final TextInputType? keyboardType;
  final Iterable<String>? autofillHints;
  final bool obscureText;
  final TextInputAction? textInputAction;
  final bool hasError;
  final bool autofocus;

  @override
  State<CustomTextField> createState() => _CustomTextFieldState();
}

class _CustomTextFieldState extends State<CustomTextField> {
  late final TextEditingController _fallbackController;
  late final FocusNode _fallbackFocusNode;

  TextEditingController get _controller =>
      widget.controller ?? _fallbackController;
  FocusNode get _focusNode => widget.focusNode ?? _fallbackFocusNode;

  @override
  void initState() {
    super.initState();
    _fallbackController = TextEditingController();
    _fallbackFocusNode = FocusNode();
  }

  @override
  void dispose() {
    _fallbackController.dispose();
    _fallbackFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ShadInput(
      controller: _controller,
      focusNode: _focusNode,
      autofocus: widget.autofocus,
      textAlign: widget.textAlign ?? TextAlign.start,
      minLines: widget.minLines,
      maxLines: widget.maxLines ?? 1,
      keyboardType: widget.keyboardType,
      autofillHints: widget.autofillHints,
      obscureText: widget.obscureText,
      textInputAction: widget.textInputAction,
      placeholder: widget.hintText != null ? Text(widget.hintText!) : null,
      onSubmitted: widget.onSubmitted,
      decoration: widget.hasError
          ? ShadDecoration(
              border: ShadBorder.all(
                color: ShadTheme.of(context).colorScheme.destructive,
              ),
            )
          : null,
    );
  }
}
