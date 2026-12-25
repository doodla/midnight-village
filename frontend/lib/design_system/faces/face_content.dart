import 'package:flutter/foundation.dart';

import '../../core/logging/app_logger.dart';
import '../copy/copy.dart';
import '../copy/role_text.dart';
import '../models/role.dart';
import 'spoken_pieces.dart';

part 'face_night_prompt.dart';
part 'face_team.dart';

// What a held face says (first-time play spec, sections 3, 7 and 8): pages
// of a portrait and a few lines, read from what the server sends (see
// night_report.dart). Hidden information: the page count of a face depends
// only on the moment (window 1 ran or not, a choose's result came), never on
// the role: a team told at waking fills the role's page's portrait slot.

/// What fills a face's portrait slot.
sealed class FacePortrait {
  const FacePortrait();
}

/// A role's portrait.
final class RoleFacePortrait extends FacePortrait {
  const RoleFacePortrait(this.role);

  final RoleId role;

  @override
  bool operator ==(Object other) =>
      other is RoleFacePortrait && other.role == role;

  @override
  int get hashCode => role.hashCode;
}

/// The moon: nothing seen, or a blind swap.
final class MoonFacePortrait extends FacePortrait {
  const MoonFacePortrait();
}

/// One page of a face.
@immutable
class FacePage {
  const FacePage({
    required this.portrait,
    required this.lines,
    this.name,
    this.tag,
    this.team,
    this.told,
    this.rules,
    this.rows,
    this.now,
    this.mates,
    this.notes = const [],
  });

  final FacePortrait portrait;

  /// The team this role was told when it woke: drawn in the portrait's place
  /// on a first page. Among it, the team's word says the role ([name] is
  /// null); a Minion's own card is small under it, [tag] over its [name].
  final FaceTeam? told;

  /// A role's name over the lines (not a word: copy rule 1).
  final String? name;

  /// A role's tag beside its name.
  final String? tag;

  /// The team the tag is coloured for (`TagChip.team`).
  final TeamId? team;
  final List<String> lines;

  /// A role's text, drawn as its rows (`RoleRules`) in place of [lines]
  /// (which carry the same words, for a screen reader).
  final RoleText? rules;

  /// The rows of [rules] shown, when some are past, said elsewhere on the
  /// screen, or said by [now]. Null: all of them, and the shared line.
  final List<RolePart>? rows;

  /// What to do now, while a clock runs: first under the name, and larger.
  final String? now;

  /// The others of the team told for the role [name] says, under its text.
  final FaceTeam? mates;

  /// Plain lines under everything about the role.
  final List<String> notes;

  /// Everything on the page, in reading order: what is read aloud when the
  /// player asks for it.
  String get spoken => spokenInTurn([
    ?told?.spokenOnYou,
    ?tag,
    ?name,
    ?now,
    ...lines,
    ?mates?.spoken,
    ...notes,
  ]);
}

/// A center card by its index: "Left", "Middle", "Right".
String centerName(int index) => NightCopy.center[index];

/// Several names as one gap ("Ana, Ben").
String nameList(Iterable<String> names) => names.join(', ');

/// The role named [name] by the server; anything else is a broken payload.
RoleId serverRole(Object? name) =>
    RoleId.fromServer(name as String) ??
    (throw FormatException('Not a role', name));

/// What a phone was told when a window closed (one `night_results` entry):
/// one row of the spec's "07 faces" table, a page of My night.
sealed class NightResult {
  const NightResult();

  /// One entry of `/me/`'s `night_results`.
  factory NightResult.fromEntry(Map<String, dynamic> entry) {
    final info = entry['revealed_info'] as Map<String, dynamic>;
    List<String> names() => (info['teammate_names'] as List).cast<String>();
    return switch (entry['action_type']) {
      'peek_player' => SeerPlayerResult._(
        name: info['target_name'] as String,
        role: serverRole(info['role']),
      ),
      'peek_center' => SeerCenterResult._([
        for (final (i, role) in (info['roles'] as List).indexed)
          ((info['center_indices'] as List)[i] as int, serverRole(role)),
      ]),
      // Chose, and nothing picked meant anything for the role (the server
      // lists the viewer's own skip, marked `nothing_chosen`).
      'skip' => const DidNothingResult._(),
      'swap_with_player' => RobbedResult._(
        name: info['target_name'] as String,
        role: serverRole(info['new_role']),
      ),
      'insomniac' => NewCardResult._(serverRole(info['current_role'])),
      'swap_others' => SwappedResult._(
        info['player1_name'] as String,
        info['player2_name'] as String,
      ),
      'swap_with_center' => DrunkResult._(info['card_index'] as int),
      'see_team' => switch (serverRole(info['role_acting_as'])) {
        RoleId.minion => MinionResult._(names()),
        RoleId.mason => MasonsResult._(names()),
        _ when names().isEmpty => LoneWerewolfResult._(
          switch (info['center_card']) {
            {'index': final int index, 'role': final role} => (
              index,
              serverRole(role),
            ),
            _ => null,
          },
        ),
        _ => WerewolvesResult._(names()),
      },
      final type => throw FormatException('Unknown night result', type),
    };
  }

  FacePortrait get portrait;

  /// What it says on My night, in the past: a fact of the night.
  List<String> get lines;

  /// The team a role is told when it wakes, shown while it is still night
  /// as cards; null for every other result.
  FaceTeam? get told => null;

  FacePage get page => FacePage(portrait: portrait, lines: lines);
}

/// The Seer looked at a player's card.
final class SeerPlayerResult extends NightResult {
  const SeerPlayerResult._({required this.name, required this.role});

  final String name;
  final RoleId role;

  @override
  FacePortrait get portrait => RoleFacePortrait(role);

  @override
  List<String> get lines => [
    SawCopy.seerPlayer.fill({'name': name, 'role': role.displayName}),
  ];
}

/// The Seer looked at two center cards, each named by its place
/// (`center_indices`, in the order of `roles`); the portrait is the first.
final class SeerCenterResult extends NightResult {
  const SeerCenterResult._(this.cards);

  final List<(int index, RoleId role)> cards;

  @override
  FacePortrait get portrait => RoleFacePortrait(cards.first.$2);

  @override
  List<String> get lines => [
    SawCopy.seerCenter.fill({
      'pos1': centerName(cards.first.$1),
      'role1': cards.first.$2.displayName,
      'pos2': centerName(cards.last.$1),
      'role2': cards.last.$2.displayName,
    }),
  ];
}

/// The player chose, and nothing they picked meant anything for the role.
final class DidNothingResult extends NightResult {
  const DidNothingResult._();

  @override
  FacePortrait get portrait => const MoonFacePortrait();

  @override
  List<String> get lines => const [SawCopy.didNothing];
}

/// The Robber took a player's card and looked at it.
final class RobbedResult extends NightResult {
  const RobbedResult._({required this.name, required this.role});

  final String name;
  final RoleId role;

  @override
  FacePortrait get portrait => RoleFacePortrait(role);

  @override
  List<String> get lines => [
    SawCopy.robbed.fill({'name': name, 'role': role.displayName}),
  ];
}

/// The Insomniac's card at the end of the night (no card moves after her).
final class NewCardResult extends NightResult {
  const NewCardResult._(this.role);

  final RoleId role;

  @override
  FacePortrait get portrait => RoleFacePortrait(role);

  @override
  List<String> get lines => [
    SawCopy.newCard.fill({'role': role.displayName}),
  ];
}

/// The Troublemaker swapped two players.
final class SwappedResult extends NightResult {
  const SwappedResult._(this.a, this.b);

  final String a;
  final String b;

  @override
  FacePortrait get portrait => const MoonFacePortrait();

  @override
  List<String> get lines => [
    SawCopy.swapped.fill({'a': a, 'b': b}),
  ];
}

/// The Drunk took a center card, chosen or by the server's seeded swap.
final class DrunkResult extends NightResult {
  const DrunkResult._(this.center);

  final int center;

  @override
  FacePortrait get portrait => const MoonFacePortrait();

  @override
  List<String> get lines => [
    SawCopy.drunk.fill({'pos': centerName(center)}),
  ];
}

/// The Werewolves saw each other.
final class WerewolvesResult extends NightResult {
  const WerewolvesResult._(this.names);

  final List<String> names;

  @override
  FacePortrait get portrait => const RoleFacePortrait(RoleId.werewolf);

  @override
  List<String> get lines => [
    SawCopy.werewolves.fill({'names': nameList(names)}),
  ];

  @override
  FaceTeam get told => FaceTeam.werewolves(names);
}

/// A lone Werewolf, with the center card it looked at, if it did.
final class LoneWerewolfResult extends NightResult {
  const LoneWerewolfResult._(this.look);

  final (int index, RoleId role)? look;

  @override
  FacePortrait get portrait => const RoleFacePortrait(RoleId.werewolf);

  @override
  List<String> get lines => [
    SawCopy.onlyYou,
    if (look case (final index, final role))
      SawCopy.centerLook.fill({
        'pos': centerName(index),
        'role': role.displayName,
      }),
  ];
}

/// The Minion saw the Werewolves, or that there are none.
final class MinionResult extends NightResult {
  const MinionResult._(this.names);

  final List<String> names;

  @override
  FacePortrait get portrait => const RoleFacePortrait(RoleId.minion);

  @override
  List<String> get lines => [
    names.isEmpty
        ? SawCopy.noWerewolves
        : SawCopy.werewolves.fill({'names': nameList(names)}),
  ];

  @override
  FaceTeam get told => FaceTeam.minion(names);
}

/// The Masons saw each other, or a lone Mason saw nobody.
final class MasonsResult extends NightResult {
  const MasonsResult._(this.names);

  /// The other Masons; empty for a lone Mason.
  final List<String> names;

  @override
  FacePortrait get portrait => const RoleFacePortrait(RoleId.mason);

  @override
  List<String> get lines => [
    names.isEmpty
        ? SawCopy.onlyYou
        : SawCopy.masons.fill({'names': nameList(names)}),
  ];

  @override
  FaceTeam get told => FaceTeam.masons(names);
}

/// Nothing came back: no choice, a choice of nothing, or a timeout.
final class SleptResult extends NightResult {
  const SleptResult._();

  /// The page for a window that told this phone nothing.
  static const none = SleptResult._();

  @override
  FacePortrait get portrait => const MoonFacePortrait();

  @override
  List<String> get lines => const [NightCopy.slept];
}

/// What a phone learned in window 1: the Doppelganger's copy (and her
/// follow-up's result, when the copied role acts at once); everyone else
/// slept.
sealed class WindowOneResult {
  const WindowOneResult();

  /// Window 1's `night_results` entries for this phone (wave 1): her look
  /// (a `peek_player` naming `copied_role`), then her follow-up's; none for
  /// everyone else.
  factory WindowOneResult.fromEntries(List<Map<String, dynamic>> entries) {
    if (entries.isEmpty) return const WindowOneSlept._();
    final look = entries.first['revealed_info'] as Map<String, dynamic>;
    return CopiedResult._(
      name: look['target_name'] as String,
      role: serverRole(look['copied_role']),
      chose: look['nothing_chosen'] != true,
      followUp: entries.length > 1 ? NightResult.fromEntry(entries[1]) : null,
    );
  }

  /// Its page on My night.
  FacePage get page;
}

final class CopiedResult extends WindowOneResult {
  const CopiedResult._({
    required this.name,
    required this.role,
    required this.chose,
    this.followUp,
  });

  final String name;
  final RoleId role;

  /// She picked whom to copy; false when the server did, out of time.
  final bool chose;

  /// A one-line result: window 1's follow-ups are the Seer's, the Robber's,
  /// the Troublemaker's and the Drunk's.
  final NightResult? followUp;

  @override
  FacePage get page => FacePage(
    portrait: RoleFacePortrait(role),
    lines: [
      NightCopy.copied.fill({'name': name}),
      ...?followUp?.lines,
    ],
  );
}

final class WindowOneSlept extends WindowOneResult {
  const WindowOneSlept._();

  @override
  FacePage get page => SleptResult.none.page;
}

/// A held face's pages, in the order holds show them.
@immutable
class FaceContent {
  const FaceContent(this.pages) : assert(pages.length > 0);

  final List<FacePage> pages;

  /// 04: the whole role card on one page (the role sheet's words).
  factory FaceContent.roleText(RoleId role) {
    final text = RoleText.of(role);
    return FaceContent([
      FacePage(
        portrait: RoleFacePortrait(role),
        name: role.displayName,
        tag: text.tag,
        team: text.team,
        lines: text.lines.skip(1).toList(),
        rules: text,
      ),
    ]);
  }

  /// "You" on the night board: the dealt role's name and what the prompt
  /// asks. Another window is never told here: "You slept." under the result of
  /// a turn just taken reads as wrong. A role told its team when it woke
  /// ([saw]'s; a lone Werewolf, by its prompt, is alone) has it on the first
  /// page, in the portrait's place, and no instruction: the board says what
  /// to do. Once the choose's answer has brought a result already settled
  /// ([saw]: the Seer's look, the Robber's new card, the Troublemaker's swap,
  /// the Drunk's slot, a lone Werewolf's look), it is the first page, as on My
  /// night.
  factory FaceContent.nightYou({
    required RoleId dealt,
    required NightPrompt prompt,
    NightResult? saw,
  }) {
    final told =
        saw?.told ??
        (saw == null && prompt == NightPrompt.loneWerewolf
            ? const FaceTeam.werewolves([])
            : null);
    if (told != null) return FaceContent([told.pageFor(dealt)]);
    if (saw == null && prompt == NightPrompt.noChoice) {
      return FaceContent([_sleeperPage(dealt)]);
    }
    return FaceContent([
      ?saw?.page,
      FacePage(
        portrait: RoleFacePortrait(dealt),
        name: dealt.displayName,
        // Nothing was asked of a sleeper the night still told something.
        lines: [if (prompt != NightPrompt.noChoice) prompt.instruction],
      ),
    ]);
  }

  /// "You" for the rest of the night once the Doppelganger's look has come
  /// back: the role she is now, one layout for every role: its art, "You are
  /// now", its name, what she can do now while it is her turn, how she wins
  /// (and what the role does later tonight; a sleeper's row is left out: the
  /// board says it), the others of a team told for it, then what her turn
  /// showed ([saw]: window 2's result, else her follow-up's). Whom she copied
  /// is said only when she did not pick them; My night always says it. A card
  /// her turn moved is no longer hers: the face is the result's, and names no
  /// role as her own.
  factory FaceContent.became(
    CopiedResult look,
    NightPrompt prompt, {
    NightResult? saw,
  }) {
    final result = switch (saw ?? look.followUp) {
      // A copied Insomniac's own card, still hers: nothing has changed.
      NewCardResult(role: RoleId.doppelganger) => null,
      final shown => shown,
    };
    if (result case RobbedResult() || DrunkResult() || NewCardResult()) {
      return FaceContent([
        FacePage(
          portrait: result!.portrait,
          lines: [
            ...result.lines,
            NightCopy.copiedCard.fill({
              'name': look.name,
              'role': look.role.displayName,
            }),
          ],
        ),
      ]);
    }
    final text = RoleText.of(look.role);
    final alone = result == null && prompt == NightPrompt.loneWerewolf;
    final mates = alone || result is LoneWerewolfResult
        ? const FaceTeam.werewolves([])
        : result?.told;
    // Her look's answer comes before the prompt that follows it: until then
    // the prompt still asks for the look, which is made.
    final asks = switch (prompt) {
      NightPrompt.noChoice || NightPrompt.doppelgangerLook => false,
      _ => true,
    };
    final later = !asks && mates == null && result == null;
    // A sleeper's is the answer to the board's button: no one is with her.
    final now =
        result == null &&
            (asks ||
                later && prompt == NightPrompt.noChoice && !_isTold(look.role))
        ? prompt.instruction
        : null;
    // Which of the Minion's two lines is hers: Werewolves to win with, or none.
    final wins = result is MinionResult
        ? RolePart(text.wins.label, [
            result.names.isEmpty ? text.wins.lines.last : text.wins.lines.first,
          ])
        : text.wins;
    final rows = later ? _stillToCome(text) : [wins];
    // A card she saw has its portrait; anything else is a line.
    final seen = result is SeerPlayerResult || result is SeerCenterResult;
    return FaceContent([
      FacePage(
        portrait: RoleFacePortrait(look.role),
        name: look.role.displayName,
        tag: NightCopy.youAreNow,
        team: text.team,
        lines: [
          for (final part in rows) ...[part.label, ...part.lines],
        ],
        rules: text,
        rows: rows,
        now: now,
        mates: mates,
        notes: [
          if (!look.chose) NightCopy.copied.fill({'name': look.name}),
          if (result is LoneWerewolfResult)
            ...result.lines.skip(1)
          else if (result != null && mates == null && !seen)
            ...result.lines,
        ],
      ),
      if (seen) result!.page,
    ]);
  }

  /// 08's My night: what window 2 told this phone first (the page most
  /// wanted), window 1's page when it ran, then the dealt card; the same
  /// count on every phone.
  factory FaceContent.myNight({
    required RoleId dealt,
    WindowOneResult? windowOne,
    required NightResult saw,
  }) => FaceContent([
    saw.page,
    ?windowOne?.page,
    FacePage(
      portrait: RoleFacePortrait(dealt),
      lines: [
        TalkCopy.dealt.fill({'role': dealt.displayName}),
      ],
    ),
  ]);
}
