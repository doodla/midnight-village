import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/web/name_page_stub.dart'
    if (dart.library.js_interop) '../../../core/web/name_page_web.dart';
import '../../../design_system/copy/copy.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_notifier.dart';
import '../../../core/requests/player_request.dart';
import 'join_flow.dart';
import 'where_am_i_provider.dart';

/// The web page's own name field, when this open has one (#607).
final namePageProvider = Provider<NamePage?>((ref) => openNamePage());

/// True while the web page's own name field lies over 01. The name typed
/// there joins as if it was typed on 01, once, and the page goes when the
/// answer is drawn (the table, its door, or 01 with the refusal). Outside
/// any widget: 01 may be built again on the way.
class NamePageJoin extends Notifier<bool> {
  var _taken = false;
  var _named = false;

  @override
  bool build() {
    final page = ref.watch(namePageProvider);
    if (page == null) return false;
    // A sign-in the page did not see (made in another tab since): this phone
    // is known, and 01, which would take the name, may never be shown.
    ref.listen(authProvider, (_, auth) {
      if (auth is AuthAuthenticated && !_named) unawaited(_away(page));
    }, fireImmediately: true);
    return true;
  }

  Future<void> _away(NamePage page) async {
    _named = true;
    SchedulerBinding.instance.ensureVisualUpdate();
    await SchedulerBinding.instance.endOfFrame;
    await page.close();
    if (ref.mounted) state = false;
  }

  /// Table [code]'s 01 is under the page. [home]: the player is at it.
  Future<void> under(String code, void Function() home) async {
    final page = ref.read(namePageProvider);
    if (page == null || _taken) return;
    _taken = true;
    var name = await page.name;
    if (_named) return;
    _named = true;
    try {
      ref.read(joinDraftProvider.notifier).keep(JoinDraft(name: name));
      final flow = ref.read(joinFlowProvider.notifier);
      var sat = await flow.join(name, code);
      while (!sat &&
          ref.read(joinFlowProvider).banner == BannerCopy.nameTaken) {
        page.taken();
        name = await page.name;
        ref.read(joinDraftProvider.notifier).keep(JoinDraft(name: name));
        sat = await flow.join(name, code);
      }
      if (sat) {
        home();
      } else if (ref.read(authProvider) is AuthAuthenticated) {
        // Their account was made: 01 comes back once it is known that they
        // sit nowhere.
        await readAnswered(ref, myTableProvider);
      }
    } finally {
      await _away(page);
    }
  }
}

final namePageJoinProvider = NotifierProvider<NamePageJoin, bool>(
  NamePageJoin.new,
);
