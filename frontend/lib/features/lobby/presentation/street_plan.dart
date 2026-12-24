import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;

import '../../../design_system/layout/space.dart';
import '../../../design_system/village/friend_house.dart';

/// How a street stands in the room it has: how many houses to a row, how wide
/// each is, the size every name is set at. Pure, so it is tested alone.
@immutable
class StreetPlan {
  const StreetPlan({
    required this.across,
    required this.place,
    required this.house,
    required this.nameSize,
    required this.slip,
    this.twoHeights = false,
    this.ends = 0,
  });

  /// Houses side by side in a full row.
  final int across;

  /// The width each friend has, their name's room.
  final double place;

  /// A house's width: its place's, so they stand wall to wall, unless long
  /// names need rows enough to push the cards away ([lowRows]).
  final double house;

  /// The size names are set at, before the phone's own text scale.
  final double nameSize;

  /// The widest a name's slip may be.
  final double slip;

  /// Long names: some slips hang lower ([StreetHang]), so each may reach
  /// under its neighbours' houses and the houses stay side by side.
  final bool twoHeights;

  /// How far past a full row's two ends a slip may reach and stay on the
  /// screen.
  final double ends;

  /// How far a slip in a row of [houses] may reach past the row's ends: a
  /// shorter row has more room there.
  double endsOf(int houses) => ends + place * (across - houses) / 2;

  /// From this many rows, and in one row on a short screen
  /// ([Sizes.shortScreen]), the houses are at most [low] wide.
  static const lowRows = 3;
  static const low = 72.0;

  /// On a short screen ([Sizes.shortScreen]) houses in two rows are this
  /// share of their place, so every name is in view.
  static const lowShare = 0.75;

  @override
  bool operator ==(Object other) =>
      other is StreetPlan &&
      across == other.across &&
      place == other.place &&
      house == other.house &&
      nameSize == other.nameSize &&
      slip == other.slip &&
      twoHeights == other.twoHeights &&
      ends == other.ends;

  @override
  int get hashCode =>
      Object.hash(across, place, house, nameSize, slip, twoHeights, ends);

  /// The least a name shrinks to for one more house in the row.
  static const _leastShare = 0.875;

  /// Where each row of [houses] starts and ends, as even as they can be.
  List<(int, int)> rowsOf(int houses) {
    final rows = (houses / across).ceil();
    final ends = [
      for (var row = 0; row <= rows; row++) (houses * row / rows).ceil(),
    ];
    return [for (var row = 0; row < rows; row++) (ends[row], ends[row + 1])];
  }

  /// Plans [houses] in [room]. [widestWord] is the widest word of any name at
  /// [nameSize], text scale included; [padding] what its slip adds; [margin]
  /// how far past the room a slip at a row's end may reach; [short] a screen
  /// with little room for the street's height. A name is never set under
  /// [leastName]: before that, each house has a row of its own.
  static StreetPlan of({
    required int houses,
    required double room,
    required double widestWord,
    required double nameSize,
    required double padding,
    double leastName = 0,
    double margin = 0,
    bool short = false,
  }) {
    // Rows as even as they can be: up to five in one, then two rows.
    final wanted = houses <= 5 ? houses : (houses / 2).ceil();
    for (var across = wanted; across > 1; across--) {
      final place = math.min(room / across, FriendHouse.widest);
      // How far the row's ends stand from the room's: a slip may use it.
      final ends = (room - place * across) / 2 + margin;
      for (final twoHeights in [false, true]) {
        final slip = twoHeights
            ? _slipAt(across, place, ends)
            : math.min(room / across, place + 2 * ends);
        final share = (slip - padding) / widestWord;
        // The last hair is left out, so a word never meets its slip's edge.
        final fitted = share >= 1 ? 1.0 : math.max(0, share) * 0.99;
        final last = across == 2 && twoHeights;
        if (last ? nameSize * fitted < leastName : share < _leastShare) {
          continue;
        }
        // A name that needs more than a house keeps its place.
        final width = twoHeights
            ? place
            : math.max(place, math.min(slip, widestWord * fitted + padding));
        final rows = (houses / across).ceil();
        return StreetPlan(
          across: across,
          place: width,
          house: rows >= lowRows || (rows == 1 && short)
              ? math.min(place, low)
              : rows == 2 && short
              ? place * lowShare
              : place,
          nameSize: nameSize * fitted,
          slip: twoHeights ? slip : width,
          twoHeights: twoHeights,
          ends: ends,
        );
      }
    }
    return StreetPlan(
      across: 1,
      place: room,
      house: math.min(room, FriendHouse.widest),
      nameSize: nameSize,
      slip: room,
    );
  }
}

/// The widest slip when every other one hangs lower: slips at one height are
/// two places apart, less what the row's ends give up to stay in [ends].
double _slipAt(int across, double place, double ends) =>
    math.min(2 * place - Space.xs, switch (across) {
      2 => place + 2 * ends,
      // Both slips at one height are the row's ends.
      3 => (3 * place + 2 * ends - Space.xs) / 2,
      _ => (5 * place + 2 * ends - 2 * Space.xs) / 3,
    });
