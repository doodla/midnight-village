import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../models/role.dart';
import '../primitives/screen_frame.dart';
import '../skin/dress.dart';
import '../skin/ground.dart';
import '../skin/ground_scope.dart';
import '../skin/skin.dart';
import 'board_foot.dart';
import 'board_ground.dart';
import 'board_hour.dart';
import 'board_places.dart';
import 'lobby_cards_paper.dart';
import 'lobby_code_paper.dart';
import 'lobby_friend.dart';
import 'lobby_names.dart';
import 'lobby_places.dart';
import 'lobby_windows.dart';

/// Tonight's cards as the board shows them ([LobbyCardsPaper]).
@immutable
class LobbyDeck {
  const LobbyDeck({
    required this.title,
    required this.length,
    required this.cards,
    required this.label,
  });

  final String? title;
  final String? length;
  final Map<RoleId, int> cards;
  final String label;
}

/// The table before the game, on the painted village board at dusk: the way in
/// and tonight's cards on two papers, everyone who is here on the names under
/// them, and a window over the roof lit for each.
///
/// - Everything has its place for ten from the start ([LobbyPlaces]): a friend
///   who comes lights a window and gets the next free place, and nothing else
///   moves.
/// - The [foot] stands on the ground under the cloth ([BoardWithFoot]).
/// - What went wrong ([notice]) hangs in the sky, over nothing that is used.
/// - It comes up whole, once the board's own pictures are unpacked.
class LobbyBoard extends StatefulWidget {
  const LobbyBoard({
    super.key,
    required this.friends,
    required this.self,
    this.seats,
    required this.code,
    this.link,
    required this.deck,
    required this.foot,
    this.notice,
    this.onShare,
    this.onDeck,
    this.onOwnName,
    this.onStill,
  });

  /// Everyone here, in the order they sat down.
  final List<LobbyFriend> friends;
  final int self;

  /// How many the table is set for; null: as many as come.
  final int? seats;
  final String code;
  final Uri? link;
  final LobbyDeck deck;
  final Widget foot;
  final Widget? notice;
  final ValueChanged<Uri>? onShare;
  final VoidCallback? onDeck;
  final VoidCallback? onOwnName;

  /// As `BoardGround.onStill`.
  final VoidCallback? onStill;

  @override
  State<LobbyBoard> createState() => _LobbyBoardState();
}

class _LobbyBoardState extends State<LobbyBoard> {
  late final _seats = LobbySeats(widget.self);
  late Map<int, int> _seated = _seats.follow(widget.friends);
  var _grounded = false;

  @override
  void didUpdateWidget(LobbyBoard old) {
    super.didUpdateWidget(old);
    _seated = _seats.follow(widget.friends);
  }

  (Size, double, double, Skin, String)? _laidFor;
  late LobbyNames _names;

  /// The places and the names on them, worked out again only when something
  /// they stand on is another.
  LobbyNames _laid(BuildContext context, Size size, double foot) {
    final skin = context.skin;
    final text = MediaQuery.textScalerOf(context).scale(1);
    final from = (
      size,
      foot,
      text,
      skin,
      widget.friends.map((friend) => '${friend.id} ${friend.name}').join('\n'),
    );
    if (_laidFor != from) {
      _laidFor = from;
      _names = LobbyNames.of(
        widget.friends,
        size: size,
        foot: foot,
        textScale: text,
        skin: skin,
      );
    }
    return _names;
  }

  @override
  Widget build(BuildContext context) => GroundScope(
    ground: GroundKind.night,
    child: DressScope(
      dress: Dress.paper,
      child: FrameMark(
        child: ColoredBox(
          color: const Color(0xFF14172F),
          child: BoardWithFoot(
            ground: (screen) {
              final shape = BoardShape.nearest(screen);
              return shape.foot * screen.height / shape.size.height;
            },
            foot: Visibility(
              visible: _grounded,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: widget.foot,
            ),
            board: (context, foot) => LayoutBuilder(
              builder: (context, room) => Offstage(
                offstage: !_grounded,
                child: _board(context, room.biggest, foot),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _board(BuildContext context, Size size, double foot) {
    final names = _laid(context, size, foot);
    final places = names.places;
    final painted = BoardPlaces(size: size, friends: 1);
    final up = Offset(0, places.top);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        BoardGround(
          places: painted,
          hour: BoardHour.dusk,
          onReady: () => setState(() => _grounded = true),
          onStill: (_) => widget.onStill?.call(),
        ),
        Positioned.fill(
          child: LobbyWindows(places: painted, friends: widget.friends),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: places.top,
          height: places.bottom - places.top,
          child: SingleChildScrollView(
            // Only at very large text on a low phone is there more than fits.
            physics: places.overflow > 0
                ? null
                : const NeverScrollableScrollPhysics(),
            clipBehavior: places.overflow > 0 ? Clip.hardEdge : Clip.none,
            child: SizedBox(
              height: places.bottom - places.top + places.overflow,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fromRect(
                    rect: places.code.shift(-up),
                    child: LobbyCodePaper(
                      places: places,
                      code: widget.code,
                      link: widget.link,
                      onShare: widget.onShare,
                    ),
                  ),
                  Positioned.fromRect(
                    rect: places.cards.shift(-up),
                    child: MediaQuery.withClampedTextScaling(
                      maxScaleFactor: LobbyPlaces.mostScale,
                      child: LobbyCardsPaper(
                        title: widget.deck.title,
                        length: widget.deck.length,
                        cards: widget.deck.cards,
                        label: widget.deck.label,
                        big: places.big,
                        onTap: widget.onDeck,
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: -places.top,
                    height: places.names.last.bottom,
                    child: LobbySigns(
                      friends: widget.friends,
                      self: widget.self,
                      seated: _seated,
                      seats: widget.seats,
                      names: names,
                      onOwn: widget.onOwnName,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (widget.notice case final notice?)
          Positioned(
            left: Space.md,
            right: Space.md,
            top: MediaQuery.paddingOf(context).top + Space.md,
            child: notice,
          ),
      ],
    );
  }
}
