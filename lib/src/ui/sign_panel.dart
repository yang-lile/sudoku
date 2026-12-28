import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../data/labels.dart';
import '../data/station.dart';
import '../data/store.dart';
import '../game/game_data.dart';

/// 完成弹窗里的署名区：只有玩家点击后才会上传。
class SignPanel extends StatefulWidget {
  const SignPanel({super.key, required this.store, required this.game});

  final AppStore store;
  final GameData game;

  @override
  State<SignPanel> createState() => _SignPanelState();
}

class _SignPanelState extends State<SignPanel> {
  late final TextEditingController _name = TextEditingController(
    text: widget.store.signature,
  );
  bool _busy = false;
  String? _error;
  String? _done;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    if (name.isEmpty || utf8.encode(name).length > kSignatureBytes) {
      setState(() => _error = name.isEmpty ? '请填写署名' : '最长约 8 个汉字或 24 个字母');
      return;
    }
    final base = Station.parse(widget.store.serverUrl);
    if (base == null) {
      setState(() => _error = '种子站地址不正确，请到设置中修改');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    widget.store.update(() => widget.store.signature = name);
    final station = Station(base);
    try {
      final g = widget.game;
      final r = await station.sign(
        serial: g.serial,
        solution: g.solution,
        name: name,
        seconds: g.elapsed,
        hints: g.hintsUsed > 0,
      );
      if (r.mine) widget.store.markSigned(g.serial, r.sign.name);
      _done = r.mine
          ? '已署名：${r.sign.name}'
          : '${r.sign.name} 已经先解出这道题（${formatTime(r.sign.seconds)}）';
    } on StationException catch (e) {
      _error = e.message;
    } finally {
      station.close();
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_done != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Text(_done!),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextField(
              controller: _name,
              enabled: !_busy,
              decoration: InputDecoration(
                labelText: '署名并公布',
                helperText: '每道题只留第一位解出者',
                helperMaxLines: 2,
                errorText: _error,
                errorMaxLines: 2,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              onSubmitted: (_) => _submit(),
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: FilledButton.tonal(
              onPressed: _busy ? null : _submit,
              child: Text(_busy ? '提交中' : '提交'),
            ),
          ),
        ],
      ),
    );
  }
}
