import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../skin/art_set.dart';
import '../skin/dress.dart';
import '../skin/ground.dart';
import '../skin/ground_scope.dart';
import '../skin/skin.dart';
import 'board_ground.dart';
import 'board_hour.dart';
import 'board_pictures.dart';
import 'board_places.dart';
import 'board_words.dart';
import 'frame_shown.dart';

/// The one painted board of the whole evening, under everything in [child]:
/// its ground and its pictures stay while the stages on it change.
///
/// It stands once, in the app's home (`HomeGate`) over its change of screens, so
/// none of them builds it again. A screen lies on it as a [BoardStage];
/// while none does, the board is not drawn, and keeps what it has.
class BoardHost extends StatefulWidget {
  const BoardHost({super.key, required this.child});

  final Widget child;

  /// The board as a stage sees it; [context] is built again when any of its
  /// pictures changes. A part that draws one asks for that one ([picture]).
  static BoardView of(BuildContext context) => _scope(context).view;

  /// The picture [art] as it is now, for the part that draws it: [context] is
  /// built again when this one changes, and for no other.
  static ({ui.Image? image, bool lost}) picture(
    BuildContext context,
    ArtImage art,
  ) => _scope(context, art).view._now(art);

  /// [aspect]: the one thing asked for, a picture or [_up]; null: all of it.
  static _BoardScope _scope(BuildContext context, [Object? aspect]) {
    final scope = InheritedModel.inheritFrom<_BoardScope>(
      context,
      aspect: aspect,
    );
    assert(scope != null, 'a BoardStage needs a BoardHost over it');
    return scope!;
  }

  @override
  State<BoardHost> createState() => _BoardHostState();
}

/// What the board has for the stages on it.
class BoardView {
  const BoardView._(this.up, this._held, this._lost);

  /// It is there to be seen: the ground, and the board's own papers.
  final bool up;
  final Map<ArtImage, ui.Image> _held;
  final Set<ArtImage> _lost;

  /// The picture [art], the board's own: nobody else lets it go. Null while it
  /// is not here: the stage draws what it can without, and is built again when
  /// it comes.
  ui.Image? operator [](ArtImage? art) => _held[art];

  ({ui.Image? image, bool lost}) _now(ArtImage art) =>
      (image: _held[art], lost: lost(art));

  /// [art] did not come and is asked for again: its place needs a stand-in.
  bool lost(ArtImage art) => _lost.contains(art);

  /// Nothing of [pictures] is on its way for the first time any more.
  bool has(Iterable<ArtImage> pictures) =>
      pictures.every((art) => _held.containsKey(art) || lost(art));
}

/// One screen's layer on the evening's board ([BoardHost]). It hands over the
/// [hour] and the [pictures] it needs, and lies over the whole board; the
/// ground is never its own.
class BoardStage extends StatefulWidget {
  const BoardStage({
    super.key,
    this.hour,
    this.pictures = const [],
    this.onStill,
    required this.child,
  });

  /// The hour on the board while this stage is on it; null: as it is (dusk on
  /// a board that comes up).
  final BoardHour? hour;

  /// What this stage draws beside [BoardPictures.stock]: read now, and kept for
  /// as long as a stage names it.
  final List<ArtImage> pictures;

  /// Told the hour each time the light has changed and everything on the ground
  /// stands still; and once as this stage comes, if it does already.
  final ValueChanged<BoardHour>? onStill;

  /// The layer, as large as the screen. Not seen before the board is up.
  final Widget child;

  @override
  State<BoardStage> createState() => _BoardStageState();
}

class _BoardStageState extends State<BoardStage> {
  _BoardHostState? _host;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final host = BoardHost._scope(context, _up).host;
    if (host == _host) return;
    _host?._left(this);
    _host = host.._came(this);
  }

  @override
  void didUpdateWidget(BoardStage old) {
    super.didUpdateWidget(old);
    if (old.hour != widget.hour || !listEquals(old.pictures, widget.pictures)) {
      _host?._changed();
    }
  }

  @override
  void dispose() {
    _host?._left(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Offstage(
    offstage: !BoardHost._scope(context, _up).view.up,
    child: GroundScope(
      ground: GroundKind.night,
      child: DressScope(dress: Dress.paper, child: widget.child),
    ),
  );
}

class _BoardHostState extends State<BoardHost> {
  /// The stages on the board, the one that came last at the end: in a change of
  /// screen there are two, and the arriving one says the hour.
  final _stages = <_BoardStageState>[];

  /// The stage told last that the ground stands still.
  _BoardStageState? _told;

  /// The hour asked for last; null: no stage has been here yet.
  BoardHour? _hour;

  /// The hour everything stands still in; null while it changes.
  BoardHour? _still;
  var _grounded = false;
  var _laid = false;

  final _held = <ArtImage, ui.Image>{};

  /// Each read, including its retries, belongs to the stages asking for
  /// that picture. The board itself outlives them all.
  final _reading = <ArtImage, PictureReader>{};
  final _lost = <ArtImage>{};
  var _view = const BoardView._(false, {}, {});

  void _came(_BoardStageState stage) {
    _stages.add(stage);
    _changed();
  }

  void _left(_BoardStageState stage) {
    _stages.remove(stage);
    if (_told == stage) _told = null;
    _changed();
  }

  var _follows = false;

  /// A stage says so while the screen is being built: the board follows once
  /// that frame is drawn.
  void _changed() {
    if (_follows) return;
    _follows = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _follows = false;
      if (mounted) _follow();
    });
  }

  void _follow() {
    final hour = _stages.lastOrNull?.widget.hour ?? _hour ?? BoardHour.dusk;
    final laid = _stages.isNotEmpty;
    if (hour != _hour || laid != _laid) {
      if (hour != _hour) _still = null;
      setState(() {
        _laid = laid;
        if (laid) _hour = hour;
      });
    }
    final wanted = _wanted;
    _sweep(wanted);
    if (!laid) return;
    wanted.forEach(_read);
    _tell();
  }

  void _tell() {
    final stage = _stages.lastOrNull;
    final still = _still;
    if (stage == null || still == null || stage == _told) return;
    _told = stage;
    stage.widget.onStill?.call(still);
  }

  Set<ArtImage> get _wanted => {
    ...BoardPictures.stock(context.skin.art),
    for (final stage in _stages) ...stage.widget.pictures,
  };

  Future<void> _read(ArtImage art) async {
    if (_held.containsKey(art) || _reading.containsKey(art)) return;
    final reader = _reading[art] = PictureReader();
    final (:image, :later) = await reader.read(
      art,
      DefaultAssetBundle.of(context),
    );
    if (_reading[art] != reader) return image?.dispose();
    if (image == null) {
      _lost.add(art);
      _show();
    }
    final ready = image ?? await later;
    if (_reading[art] != reader) return ready?.dispose();
    _reading.remove(art);
    _lost.remove(art);
    if (ready != null) _take(art, ready);
  }

  void _take(ArtImage art, ui.Image image) {
    // The stage that asked for it is gone.
    if (!_wanted.contains(art)) return image.dispose();
    _held[art] = image;
    _show();
  }

  void _show() => setState(() {
    final up =
        _grounded &&
        BoardPictures.stock(
          context.skin.art,
        ).every((art) => _held.containsKey(art) || _lost.contains(art));
    _view = BoardView._(_view.up || up, {..._held}, {..._lost});
  });

  /// Lets go of what no stage names any more.
  void _sweep(Set<ArtImage> wanted) {
    // Keep decoded stock for the next stage, but never keep asking for
    // missing stock when the last stage has gone.
    final lost = _lost.length;
    _reading.removeWhere((art, reader) {
      if (_laid && wanted.contains(art)) return false;
      reader.close();
      _lost.remove(art);
      return true;
    });
    final gone = [
      for (final art in _held.keys)
        if (!wanted.contains(art)) art,
    ].map(_held.remove).nonNulls.toList();
    // The stages have a copy: they hear of a picture no longer lost, too.
    if (gone.isEmpty && _lost.length == lost) return;
    _show();
    _letGo(gone);
  }

  void _letGo(List<ui.Image> gone) => unawaited(
    letGoWhenGone(() {
      for (final image in gone) {
        image.dispose();
      }
    }),
  );

  @override
  void dispose() {
    for (final reader in _reading.values) {
      reader.close();
    }
    _reading.clear();
    _letGo(_held.values.toList());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _BoardScope(
    host: this,
    view: _view,
    child: Stack(
      fit: StackFit.expand,
      children: [
        if (_hour case final hour?)
          Offstage(
            offstage: !_laid,
            child: ColoredBox(
              color: const Color(0xFF14172F),
              child: Offstage(
                offstage: !_view.up,
                child: LayoutBuilder(
                  builder: (context, room) => BoardGround(
                    places: _placed(context, room.biggest),
                    hour: hour,
                    onReady: () {
                      _grounded = true;
                      _show();
                    },
                    onStill: (hour) {
                      _still = hour;
                      _told = null;
                      _tell();
                    },
                  ),
                ),
              ),
            ),
          )
        else
          const SizedBox.shrink(),
        widget.child,
        if (_laid && !_view.up)
          GroundScope(
            ground: GroundKind.night,
            child: const IgnorePointer(child: LampAhead()),
          ),
      ],
    ),
  );

  (Size, double, double)? _placedFor;
  late BoardPlaces _places;

  /// Where the ground stands: the same on a screen of this size, whoever is on
  /// the board.
  BoardPlaces _placed(BuildContext context, Size size) {
    final text = MediaQuery.textScalerOf(context).scale(1);
    final inset = MediaQuery.paddingOf(context).top;
    if (_placedFor != (size, text, inset)) {
      _placedFor = (size, text, inset);
      _places = BoardPlaces(
        size: size,
        friends: 1,
        textScale: text,
        inset: inset,
      );
    }
    return _places;
  }
}

/// Whether the board is there to be seen, as one thing to listen for.
const _up = #up;

class _BoardScope extends InheritedModel<Object> {
  const _BoardScope({
    required this.host,
    required this.view,
    required super.child,
  });

  final _BoardHostState host;
  final BoardView view;

  @override
  bool updateShouldNotify(_BoardScope old) =>
      old.host != host || old.view != view;

  @override
  bool updateShouldNotifyDependent(_BoardScope old, Set<Object> asked) =>
      old.host != host ||
      asked.any(
        (one) => one is ArtImage
            ? old.view._now(one) != view._now(one)
            : old.view.up != view.up,
      );
}
