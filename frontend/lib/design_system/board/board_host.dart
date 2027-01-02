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

  /// The picture [art], the board's own: nobody else lets it go. Null while it
  /// is not here: [context] draws what it can without, and is built again when
  /// this one comes, and for no other.
  static ui.Image? picture(BuildContext context, ArtImage art) =>
      _scope(context, art).view._held[art];

  /// Whether [art] is no longer on its way for the first time: it is here, or
  /// lost and asked for again. [context] is built again when that changes.
  static bool tried(BuildContext context, ArtImage art) =>
      _scope(context, _Tried(art)).view._tried(art);

  /// [aspect]: the one thing asked for, a picture or whether it was [_Tried].
  static _BoardScope _scope(BuildContext context, Object aspect) {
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
class _BoardView {
  const _BoardView(this._held, this._lost);

  final Map<ArtImage, ui.Image> _held;
  final Set<ArtImage> _lost;

  bool _tried(ArtImage art) => _held.containsKey(art) || _lost.contains(art);
}

/// Asks not for the picture but whether its first try is over.
@immutable
class _Tried {
  const _Tried(this.art);

  final ArtImage art;

  @override
  bool operator ==(Object other) => other is _Tried && other.art == art;

  @override
  int get hashCode => Object.hash(_Tried, art);
}

/// One screen's layer on the evening's board ([BoardHost]). It hands over the
/// [hour] and the [pictures] it needs, and lies over the whole board; the
/// ground is never its own.
class BoardStage extends StatefulWidget {
  const BoardStage({
    super.key,
    this.game,
    this.hour,
    this.pictures = const [],
    this.onReady,
    this.onStill,
    required this.child,
  });

  /// The game this is a screen of; null: of none.
  final Object? game;

  /// The hour on the board while this stage is on it; null: as it is, and dusk
  /// where a [game] begins that the board has not had yet.
  final BoardHour? hour;

  /// What this stage draws beside [BoardPictures.stock]: read now, and kept for
  /// as long as a stage names it.
  final List<ArtImage> pictures;

  /// Told once the ground is there to be seen and nothing of [pictures] is on
  /// its way for the first time; and again for other [pictures]. One that hangs
  /// keeps it from being told: no stage may wait for this alone.
  final VoidCallback? onReady;

  /// Told the hour each time the light has changed and everything on the ground
  /// stands still; and once as this stage comes, if it does already.
  final ValueChanged<BoardHour>? onStill;

  /// The layer, as large as the screen: seen from its first frame, whatever of
  /// the board is still on its way.
  final Widget child;

  @override
  State<BoardStage> createState() => _BoardStageState();
}

class _BoardStageState extends State<BoardStage> {
  _BoardHostState? _host;

  /// [BoardStage.onReady] was told of these pictures.
  var _ready = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final host = BoardHost._scope(context, _board).host;
    if (host == _host) return;
    _host?._left(this);
    _host = host.._came(this);
  }

  @override
  void didUpdateWidget(BoardStage old) {
    super.didUpdateWidget(old);
    final others = !listEquals(old.pictures, widget.pictures);
    if (others) _ready = false;
    if (others || old.hour != widget.hour || old.game != widget.game) {
      _host?._changed();
    }
  }

  @override
  void dispose() {
    _host?._left(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GroundScope(
    ground: GroundKind.night,
    child: DressScope(dress: Dress.paper, child: widget.child),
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

  /// The game it was asked for in.
  Object? _game;

  /// The hour everything stands still in; null while it changes.
  BoardHour? _still;

  /// The ground is there to be seen.
  var _grounded = false;
  var _laid = false;

  final _held = <ArtImage, ui.Image>{};

  /// Each read, including its retries, belongs to the stages asking for
  /// that picture. The board itself outlives them all.
  final _reading = <ArtImage, PictureReader>{};
  final _lost = <ArtImage>{};
  var _view = const _BoardView({}, {});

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
    final stage = _stages.lastOrNull?.widget;
    final game = stage?.game ?? _game;
    final kept = game == _game ? _hour : null;
    final hour = stage?.hour ?? kept ?? BoardHour.dusk;
    _game = game;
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
    _tellReady();
    _tell();
  }

  void _tellReady() {
    if (!_grounded) return;
    for (final stage in [..._stages]) {
      if (stage._ready || !stage.widget.pictures.every(_view._tried)) continue;
      stage._ready = true;
      stage.widget.onReady?.call();
    }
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

  void _show() {
    setState(() => _view = _BoardView({..._held}, {..._lost}));
    _tellReady();
  }

  /// Lets go of what no stage names any more.
  void _sweep(Set<ArtImage> wanted) {
    // Keep decoded stock for the next stage, but never keep asking for
    // missing stock when the last stage has gone.
    var forgot = false;
    _reading.removeWhere((art, reader) {
      if (_laid && wanted.contains(art)) return false;
      reader.close();
      forgot = _lost.remove(art) || forgot;
      return true;
    });
    final gone = [
      for (final art in _held.keys)
        if (!wanted.contains(art)) art,
    ].map(_held.remove).nonNulls.toList();
    if (gone.isEmpty && !forgot) return;
    _show();
    if (gone.isNotEmpty) _letGo(gone);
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

  /// What comes and goes round the screens never makes them begin anew.
  static const _screens = ValueKey('screens');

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
                offstage: !_grounded,
                child: LayoutBuilder(
                  builder: (context, room) => BoardGround(
                    places: _placed(context, room.biggest),
                    hour: hour,
                    // Between two games: the next one begins at dusk.
                    next: _laid ? null : BoardHour.dusk,
                    onReady: () {
                      setState(() => _grounded = true);
                      _tellReady();
                    },
                    onStill: (hour) {
                      if (_still == hour) return;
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
        // Under the screen, as the lamp it stands for: over no clock, no name
        // and no open card.
        if (_laid && !_grounded)
          GroundScope(
            ground: GroundKind.night,
            child: IgnorePointer(
              child: LayoutBuilder(
                builder: (context, room) =>
                    LampAhead(places: _placed(context, room.biggest)),
              ),
            ),
          ),
        // A clock that ticks or a card that moves draws nothing under it anew.
        RepaintBoundary(key: _screens, child: widget.child),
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

/// Asks for the board itself, whatever pictures it has.
const _board = #host;

class _BoardScope extends InheritedModel<Object> {
  const _BoardScope({
    required this.host,
    required this.view,
    required super.child,
  });

  final _BoardHostState host;
  final _BoardView view;

  @override
  bool updateShouldNotify(_BoardScope old) =>
      old.host != host || old.view != view;

  @override
  bool updateShouldNotifyDependent(_BoardScope old, Set<Object> asked) =>
      old.host != host ||
      asked.any(
        (one) => switch (one) {
          final ArtImage art => old.view._held[art] != view._held[art],
          _Tried(:final art) => old.view._tried(art) != view._tried(art),
          _ => false,
        },
      );
}
