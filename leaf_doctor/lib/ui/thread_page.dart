import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/history.dart';
import '../core/l10n.dart';
import '../main.dart';
import 'theme.dart';

/// Farmer <-> expert conversation about one case. Every message passes through the server.
class ThreadPage extends StatefulWidget {
  const ThreadPage({super.key, required this.record});
  final Record record;

  @override
  State<ThreadPage> createState() => _ThreadPageState();
}

class _ThreadPageState extends State<ThreadPage> {
  final _text = TextEditingController();
  List<Message> _msgs = [];
  Timer? _poll;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    _poll = Timer.periodic(const Duration(seconds: 20), (_) => _load()); // ponytail: polling, not push
  }

  @override
  void dispose() {
    _poll?.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final s = AppScope.of(context);
    try {
      final m = await s.api.thread(widget.record.id, widget.record.accessKey!);
      if (mounted) setState(() { _msgs = m; _error = null; });
    } catch (e) {
      if (mounted) setState(() => _error = tr('needs_online', s.lang));
    }
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty) return;
    final s = AppScope.of(context);
    setState(() => _sending = true);
    try {
      await s.api.ask(widget.record.id, widget.record.accessKey!, body);
      _text.clear();
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${tr('error', s.lang)}: $e')));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppScope.of(context).lang;
    final waiting = _msgs.isNotEmpty && _msgs.last.sender == 'farmer';
    return Scaffold(
      appBar: AppBar(title: Text(tr('expert_title', l))),
      body: Column(children: [
        if (_error != null)
          MaterialBanner(content: Text(_error!), actions: [TextButton(onPressed: _load, child: Text(tr('retry', l)))]),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(16), children: [
            for (final m in _msgs)
              Align(
                alignment: m.sender == 'farmer' ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  constraints: const BoxConstraints(maxWidth: 300),
                  decoration: BoxDecoration(
                    color: m.sender == 'farmer' ? const Color(0xFFE3F0E8) : Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE4DCC8)),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (m.sender == 'expert')
                      Text(l == 'bn' ? 'বিশেষজ্ঞ' : 'Expert',
                          style: const TextStyle(color: Palette.paddy, fontWeight: FontWeight.w700, fontSize: 14)),
                    Text(m.body),
                  ]),
                ),
              ),
            if (waiting)
              Row(children: [
                const Icon(Icons.schedule, size: 18, color: Palette.soil),
                const SizedBox(width: 6),
                Text(tr('waiting_expert', l), style: const TextStyle(color: Palette.soil)),
              ]),
          ]),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _text,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 1000,
                  decoration: InputDecoration(hintText: tr('expert_hint', l), counterText: '',
                      filled: true, fillColor: Colors.white,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: tr('send', l),
                onPressed: _sending ? null : _send,
                icon: _sending ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.send),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
