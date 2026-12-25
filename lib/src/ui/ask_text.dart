import 'package:material_ui/material_ui.dart';

/// 单行文本输入弹窗；取消返回 null。
Future<String?> askText(
  BuildContext context, {
  required String title,
  required String? Function(String) validate,
  String initial = '',
  String? hint,
  bool capitalize = false,
}) => showDialog<String>(
  context: context,
  builder: (_) => _AskText(title, validate, initial, hint, capitalize),
);

class _AskText extends StatefulWidget {
  const _AskText(
    this.title,
    this.validate,
    this.initial,
    this.hint,
    this.capitalize,
  );

  final String title;
  final String? Function(String) validate;
  final String initial;
  final String? hint;
  final bool capitalize;

  @override
  State<_AskText> createState() => _AskTextState();
}

class _AskTextState extends State<_AskText> {
  late final TextEditingController _text = TextEditingController(
    text: widget.initial,
  );
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _text.text.trim();
    final e = widget.validate(v);
    if (e == null) {
      Navigator.pop(context, v);
    } else {
      setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _text,
      autofocus: true,
      autocorrect: false,
      textCapitalization: widget.capitalize
          ? TextCapitalization.characters
          : TextCapitalization.none,
      decoration: InputDecoration(hintText: widget.hint, errorText: _error),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _submit, child: const Text('确定')),
    ],
  );
}
