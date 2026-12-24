import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../models/role.dart';
import '../skin/art_set.dart';
import 'night_rail.dart' show RailFace;
import 'paper_flip.dart';
import 'player_token.dart';

/// A player's sign that turns over like a coin to the round face of [role]
/// (the night board: a team that meets): [token] wide as the sign, [turned]
/// wide as the face, both standing on the same foot, so what lies under it
/// never moves. Null: the sign.
///
/// Built with a [role] already there, it is already turned; it turns only when
/// the role comes. Nothing waits for it, and reduced motion cuts to the end.
class SignTurn extends StatefulWidget {
  const SignTurn({
    super.key,
    required this.owner,
    required this.token,
    required this.turned,
    this.role,
    this.ringColor,
  });

  final TokenId owner;
  final double token;
  final double turned;
  final RoleId? role;
  final Color? ringColor;

  /// The turned face's width on a card [card] wide: a share of it, and on a
  /// small card (ten at a small phone) up to a little wider than the card, so
  /// the face is still seen at a glance.
  static double turnedFor(double card) =>
      math.max(card * _share, math.min(_least, card * _overhang));
  static const _share = 0.72;
  static const _least = 40.0;
  static const _overhang = 1.2;

  /// The size the face is decoded at, on a board of any size: the one decoded
  /// ahead (`secretArt`), for the roles a phone can be shown this way.
  static const decodeAt = 70.0;
  static const roles = [RoleId.werewolf, RoleId.mason];

  @override
  State<SignTurn> createState() => _SignTurnState();
}

class _SignTurnState extends State<SignTurn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turn;

  @override
  void initState() {
    super.initState();
    // Here, not when first read: that is as the role comes, already turned.
    _turn = AnimationController.unbounded(
      vsync: this,
      value: widget.role == null ? 0 : 1,
    );
  }

  @override
  void didUpdateWidget(SignTurn old) {
    super.didUpdateWidget(old);
    final up = widget.role != null;
    if (up == (old.role != null)) return;
    if (!up || MediaQuery.disableAnimationsOf(context)) {
      _turn.value = up ? 1 : 0;
      return;
    }
    _turn.animateTo(1, duration: Motion.reveal, curve: PaperFlip.landing);
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sign = SizedBox.square(
      dimension: widget.token,
      child: FittedBox(
        child: PlayerToken(
          widget.owner,
          size: TokenSize.card,
          ringColor: widget.ringColor,
        ),
      ),
    );
    final role = widget.role;
    if (role == null) return sign;
    final layers = (
      sign: RepaintBoundary(child: sign),
      face: RepaintBoundary(
        child: SizedBox.square(
          dimension: widget.turned,
          child: RailFace(role, mine: true, decodeAt: SignTurn.decodeAt),
        ),
      ),
    );
    return SizedBox.square(
      dimension: widget.turned,
      child: AnimatedBuilder(
        animation: _turn,
        builder: (context, _) {
          final at = _turn.value;
          final up = PaperFlip.isFaceUp(at);
          final size = widget.token + (widget.turned - widget.token) * at;
          return Align(
            alignment: Alignment.bottomCenter,
            child: Transform(
              alignment: Alignment.bottomCenter,
              transform:
                  Matrix4.diagonal3Values(
                      size / (up ? widget.turned : widget.token),
                      size / (up ? widget.turned : widget.token),
                      1,
                    )
                    ..setEntry(3, 2, PaperFlip.perspective)
                    ..rotateY((up ? at - 1 : at) * math.pi),
              child: up ? layers.face : layers.sign,
            ),
          );
        },
      ),
    );
  }
}
