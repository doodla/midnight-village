import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../layout/space.dart';
import '../primitives/art_picture.dart';
import '../skin/skin.dart';
import 'board_places.dart';
import 'board_sign.dart';
import 'lobby_friend.dart';
import 'lobby_paper.dart';
import 'lobby_places.dart';

/// How the names of a table are written: one size for all of them, the largest
/// the longest still fits its place at; on two lines where one would be under
/// the reading floor.
class LobbyNames {
  const LobbyNames._(this.places, this._written);

  /// The places for [friends] on this screen and their names measured in them.
  factory LobbyNames.of(
    List<LobbyFriend> friends, {
    required Size size,
    required double foot,
    required double textScale,
    required Skin skin,
  }) {
    LobbyPlaces lay({required bool twoLines}) => LobbyPlaces(
      size: size,
      foot: foot,
      textScale: textScale,
      twoLines: twoLines,
    );
    var places = lay(twoLines: false);
    const by = 100.0;
    var longest = 0.0;
    for (final friend in friends) {
      longest = math.max(longest, _wide(friend.name, _style(skin, by), 1) / by);
    }
    final least =
        LobbyPlaces.leastName * textScale.clamp(1.0, LobbyPlaces.mostScale);
    double fits(LobbyPlaces places) =>
        (places.names.first.width - 1 - around - BoardPlaces.tokenMore) /
        (longest + 1);
    var written = math.min(places.nameSize, fits(places));
    if (written < least) {
      places = lay(twoLines: true);
      written = math.max(places.nameSize, LobbyPlaces.leastName);
    }
    final most =
        places.names.first.width - 1 - around - BoardPlaces.tokenMore - written;
    return LobbyNames._(places, {
      for (final friend in friends)
        friend.id: _fitted(
          friend.name,
          _style(skin, written),
          most,
          places.nameLines,
        ),
    });
  }

  final LobbyPlaces places;
  final Map<int, LobbyName> _written;

  LobbyName operator [](LobbyFriend friend) => _written[friend.id]!;

  /// A sign's paper beside its name and its token.
  static const around =
      BoardPlaces.signBefore + BoardPlaces.signGap + BoardPlaces.signAfter;

  static TextStyle _style(Skin skin, double size) => skin.typography.nameSmall
      .copyWith(color: BoardPaper.ink, fontSize: size, height: 1);

  static double _wide(String text, TextStyle style, int lines, [double? most]) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: lines,
    )..layout(maxWidth: most ?? double.infinity);
    final width = painter.computeLineMetrics().fold(
      0.0,
      (most, line) => math.max(most, line.width),
    );
    final cut = painter.didExceedMaxLines;
    painter.dispose();
    return cut ? double.infinity : width;
  }

  /// [name] whole within [most]: on one line, or parted between its words. A
  /// word too long for a line has its name written smaller, down to the reading
  /// floor, and only then goes on inside it on the next.
  static LobbyName _fitted(
    String name,
    TextStyle style,
    double most,
    int lines,
  ) {
    if (lines == 1) return LobbyName(name, _wide(name, style, 1), style, 1);
    var fitted = style;
    double word() =>
        name.split(' ').map((word) => _wide(word, fitted, 1)).reduce(math.max);
    while (word() > most && fitted.fontSize! > LobbyPlaces.leastName) {
      fitted = fitted.copyWith(
        fontSize: math.max(LobbyPlaces.leastName, fitted.fontSize! - 0.5),
      );
    }
    final whole = _wide(name, fitted, 1);
    if (whole <= most) return LobbyName(name, whole, fitted, 1);
    var text = name;
    var width = word() > most
        ? double.infinity
        : _wide(text, fitted, lines, most);
    if (width.isInfinite) {
      text = name.characters.join('\u200B');
      width = _wide(text, fitted, lines, most);
    }
    // Past even that (the widest letters there are): a smaller size, whole.
    while (width.isInfinite && fitted.fontSize! > 8) {
      fitted = fitted.copyWith(fontSize: fitted.fontSize! - 0.5);
      width = _wide(text, fitted, lines, most);
    }
    return LobbyName(text, width, fitted, lines);
  }
}

/// One name as its sign writes it.
@immutable
class LobbyName {
  const LobbyName(this.text, this.width, this.style, this.lines);

  final String text;
  final double width;
  final TextStyle style;
  final int lines;

  double get token => style.fontSize! + BoardPlaces.tokenMore;
}

/// Everyone at the table on the ten places: the viewer first, in amber; a place
/// the table waits for is a bare nail. Only what changes moves.
class LobbySigns extends StatelessWidget {
  const LobbySigns({
    super.key,
    required this.friends,
    required this.self,
    required this.seated,
    required this.names,
    this.seats,
    this.onOwn,
  });

  final List<LobbyFriend> friends;
  final int self;

  /// Each friend's place, by id (`LobbySeats`).
  final Map<int, int> seated;
  final LobbyNames names;

  /// How many the table is set for; null: as many as come.
  final int? seats;

  /// A tap on the viewer's own name.
  final VoidCallback? onOwn;

  @override
  Widget build(BuildContext context) {
    final places = names.places.names;
    final taken = seated.values.toSet();
    var bare = math.max(0, (seats ?? 0) - friends.length);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (var i = 0; i < places.length; i++)
          if (!taken.contains(i) && bare-- > 0)
            Positioned.fromRect(
              key: ValueKey(('nail', i)),
              rect: places[i],
              child: const Center(child: Nail()),
            ),
        for (final friend in friends)
          if (seated[friend.id] case final at? when at < places.length)
            Positioned.fromRect(
              key: ValueKey(friend.id),
              rect: places[at],
              child: _Arrives(
                child: LobbySign(
                  friend: friend,
                  name: names[friend],
                  own: friend.id == self,
                  onTap: friend.id == self ? onOwn : null,
                ),
              ),
            ),
      ],
    );
  }
}

/// A sign as it is hung up: down on its nail from a little above, once.
class _Arrives extends StatefulWidget {
  const _Arrives({required this.child});

  final Widget child;

  @override
  State<_Arrives> createState() => _ArrivesState();
}

class _ArrivesState extends State<_Arrives>
    with SingleTickerProviderStateMixin {
  late final _down = AnimationController(vsync: this, duration: Motion.settle);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_down.isDismissed) {
      MediaQuery.disableAnimationsOf(context)
          ? _down.value = 1
          : _down.forward();
    }
  }

  @override
  void dispose() {
    _down.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _down,
    builder: (context, child) => Transform.translate(
      offset: Offset(
        0,
        -Space.md * (1 - Curves.easeOut.transform(_down.value)),
      ),
      child: child,
    ),
    child: RepaintBoundary(child: widget.child),
  );
}

/// A friend's token and name on a strip of paper, as wide as they are, in the
/// middle of its place.
class LobbySign extends StatelessWidget {
  const LobbySign({
    super.key,
    required this.friend,
    required this.name,
    required this.own,
    this.onTap,
  });

  final LobbyFriend friend;
  final LobbyName name;
  final bool own;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final practice = friend.practice ? _practice(context) : null;
    final words = math.max(name.width, practice?.$2 ?? 0) + 1;
    return LayoutBuilder(
      builder: (context, room) {
        final paper = Size(
          math.min(room.maxWidth, LobbyNames.around + name.token + words),
          math.min(
            room.maxHeight,
            name.style.fontSize! * name.lines +
                (practice == null ? 0 : _tagLine) +
                (name.lines == 1 && practice == null
                    ? Space.smPlus
                    : Space.xxs),
          ),
        );
        final sign = SizedBox.fromSize(
          size: paper,
          child: Stack(
            clipBehavior: Clip.none,
            fit: StackFit.expand,
            children: [
              SignPaper(own: own, size: paper),
              Positioned(
                left: BoardPlaces.signBefore,
                width: name.token,
                top: 0,
                bottom: 0,
                child: Center(
                  child: friend.token == null
                      ? null
                      : DecoratedBox(
                          decoration: const BoxDecoration(
                            color: BoardPaper.disc,
                            shape: BoxShape.circle,
                          ),
                          child: Padding(
                            padding: EdgeInsets.all(name.token * 0.1),
                            child: SizedBox.square(
                              dimension: name.token * 0.8,
                              child: ArtPicture(skin.art.token(friend.token!)),
                            ),
                          ),
                        ),
                ),
              ),
              Positioned(
                left: BoardPlaces.signBefore + name.token + BoardPlaces.signGap,
                width: words,
                top: 0,
                bottom: 0,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.text,
                      style: name.style,
                      maxLines: name.lines,
                      softWrap: name.lines > 1,
                      textScaler: TextScaler.noScaling,
                    ),
                    if (practice case (final style, _))
                      Text(
                        TableCopy.practice,
                        style: style,
                        textScaler: TextScaler.noScaling,
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
        return Semantics(
          container: true,
          button: onTap != null,
          label: friend.practice
              ? '${friend.name}, ${TableCopy.practice}'
              : friend.name,
          onTap: onTap,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Center(
              child: friend.away
                  ? Opacity(opacity: 1 - (1 - skin.dimmed) / 3, child: sign)
                  : sign,
            ),
          ),
        );
      },
    );
  }

  static const _tagLine = 12.0;

  static (TextStyle, double) _practice(BuildContext context) {
    final style = context.skin.typography.tag.copyWith(
      color: BoardPaper.ink,
      height: 1,
    );
    return (style, LobbyNames._wide(TableCopy.practice, style, 1));
  }
}
