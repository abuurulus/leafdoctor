import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';

import '../core/app_state.dart';
import '../core/history.dart';
import '../core/l10n.dart';
import '../main.dart';
import 'home_page.dart';
import 'theme.dart';

class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final l = s.lang;
    final items = [...s.history.items]; // a copy: a deleted row leaves History before its slide-out ends
    return Scaffold(
      appBar: AppBar(title: Text(tr('history', l))),
      body: items.isEmpty
          ? Center(child: Text(tr('no_history', l)))
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: items.length + 1,
              // a row keeps its own state when a row above it leaves first: matched by position instead, a swipe
              // still waiting for the server would be thrown away and its row stay listed after its delete
              findChildIndexCallback: (k) {
                final i = items.indexWhere((r) => ValueKey(r.id) == k);
                return i < 0 ? null : i + 1;
              },
              itemBuilder: (_, i) {
                if (i == 0) {
                  return Padding(padding: const EdgeInsets.only(bottom: 8),
                      child: Text(tr('swipe_to_delete', l), style: const TextStyle(fontSize: 14, color: Palette.soil)));
                }
                final r = items[i - 1];
                return Dismissible(
                  key: ValueKey(r.id),
                  direction: DismissDirection.endToStart,
                  background: Container(alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 20),
                      child: const Icon(Icons.delete_outline, color: Colors.red)),
                  confirmDismiss: (_) => _delete(context, s, r),
                  onDismissed: (_) => s.redraw(),
                  // a swipe is not possible with TalkBack: the same delete as a screen-reader action
                  child: Semantics(
                    customSemanticsActions: {
                      CustomSemanticsAction(label: tr('delete', l)): () async {
                        if (await _delete(context, s, r)) s.redraw();
                      },
                    },
                    child: HistoryTile(record: r),
                  ),
                );
              },
            ),
    );
  }

  /// The farmer's photo leaves the server too, not just the phone. A check whose server copy cannot be deleted
  /// stays, with the reason: its key is the only way to try again.
  static Future<bool> _delete(BuildContext context, AppState s, Record r) async {
    final l = s.lang;
    if (s.history.byId(r.id) == null) return false; // row out of date (a sync just sent it): the redraw shows it
    final m = ScaffoldMessenger.of(context);
    // a sleeping server takes up to the 25 s timeout; hidden when this delete is done, unless another replaced it
    final busy = r.accessKey == null ? null : _say(m, tr('deleting', l), const Duration(minutes: 1));
    final why = await s.deleteServerCopy(r);
    if (busy != null && identical(_bar, busy)) m.hideCurrentSnackBar();
    if (why != null) {
      _say(m, tr(why, l));
      s.refreshConnection();
      return false;
    }
    await s.history.remove(r.id); // now, not after the slide-out: a sync that sends this check meanwhile finds it gone
    return true;
  }

  /// The message this page showed last.
  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _bar;

  /// Shown at once: queued behind another bar, "Deleting…" would still show after its delete was done.
  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason> _say(ScaffoldMessengerState m, String text,
      [Duration d = const Duration(seconds: 4)]) {
    m..clearSnackBars()..removeCurrentSnackBar();
    return _bar = m.showSnackBar(SnackBar(content: Text(text), duration: d));
  }
}
