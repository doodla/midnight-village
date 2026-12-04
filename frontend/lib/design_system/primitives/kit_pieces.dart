import 'package:flutter/widgets.dart';

import 'board_pieces.dart';
import 'death_mark.dart';
import 'face_down_card.dart';
import 'paper_banner.dart';
import 'paper_card.dart';
import 'paper_piece.dart';
import 'paper_scrap.dart';
import 'paper_seal.dart';
import 'player_token.dart';
import 'role_card.dart';
import 'sliced_art.dart';
import 'vote_tag.dart';
import 'you_seal.dart';

/// A piece of the kit: paper, a card, a tag, a slip, the banner, a seal, a
/// token. What a player sees as a thing lying on the screen.
bool isKitPiece(Widget w) =>
    w is PaperPiece ||
    w is PaperCard ||
    w is BoardCard ||
    w is BoardCardBack ||
    w is FaceDownCard ||
    w is RoleCard ||
    w is PaperSlip ||
    w is BannerSlice ||
    w is PaperBanner ||
    w is VoteTag ||
    w is YouSeal ||
    w is DeathRibbon ||
    w is PaperSeal ||
    w is PlayerToken;
