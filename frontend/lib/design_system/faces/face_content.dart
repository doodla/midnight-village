import 'package:flutter/foundation.dart';

import '../../core/logging/app_logger.dart';
import '../copy/copy.dart';
import '../copy/role_text.dart';
import '../models/role.dart';
import 'role_steps.dart';
import 'spoken_pieces.dart';

part 'face_night_prompt.dart';
part 'face_report.dart';
part 'face_team.dart';

// What a held face says (first-time play spec, sections 3, 7 and 8): pages
// of a portrait and a few lines, read from what the server sends (see
// night_report.dart). Hidden information: the page count of a face depends
// only on the moment (window 1 ran or not, a choose's result came), never on
// the role: a team told at waking stands in the picture on the role's card.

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
  const FacePage({required this.portrait, required this.lines, this.name})
    : steps = null,
      report = false;

  /// A role's whole card.
  FacePage.role(RoleSteps this.steps, {this.report = false})
    : portrait = steps.unseen == null
          ? RoleFacePortrait(steps.role)
          : const MoonFacePortrait(),
      name = steps.unseen == null ? steps.role.displayName : null,
      lines = steps.text.lines;

  final FacePortrait portrait;

  /// A role's name over the lines (not a word: copy rule 1).
  final String? name;
  final List<String> lines;

  /// The page is this role's card as picture steps (`RoleStepsCard`), which
  /// says its [name] and [lines] itself; null: the portrait over them.
  final RoleSteps? steps;

  /// The card says what this player's turn told or did ([FaceReport]).
  final bool report;

  /// Everything on the page, in reading order: what is read aloud when the
  /// player asks for it.
  String get spoken => spokenInTurn(steps?.spoken ?? [?name, ...lines]);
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
    NightStoryCopy.wasOnlyWerewolf,
    if (look case (final index, final role))
      SawCopy.centerLook.fill({
        'pos': centerName(index),
        'role': role.displayName,
      })
    else
      SawCopy.didNothing,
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
        ? NightStoryCopy.wasOnlyMason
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

  /// 04: the whole role card on one page (the role sheet's words), naming only
  /// the roles [inGame] (null: any).
  factory FaceContent.roleText(RoleId role, {Set<RoleId>? inGame}) =>
      FaceContent([FacePage.role(RoleSteps.of(role, inGame: inGame))]);

  /// "You" on the night board: the dealt role's card, the same as on 04; the
  /// board says what to do. Another window is never told here: "You slept."
  /// under the result of a turn just taken reads as wrong. Once the server has
  /// told this phone something ([saw]: its team when it woke, or what its turn
  /// showed or did), the card says that and no longer what to do
  /// ([FaceReport]); a lone Werewolf, by its prompt, is alone. [since]: the
  /// night is over ([RoleText.after]).
  factory FaceContent.nightYou({
    required RoleId dealt,
    required NightPrompt prompt,
    NightResult? saw,
    Set<RoleId>? inGame,
    String? since,
  }) => FaceContent([
    FacePage.role(switch (saw) {
      final result? => FaceReport.steps(
        dealt,
        result,
        inGame: inGame,
        since: since,
      ),
      null when since != null => _toldNothing(
        dealt,
        RoleText.of(dealt, inGame: inGame),
        since,
        inGame: inGame,
      ),
      null when prompt == NightPrompt.loneWerewolf => const FaceTeam.werewolves(
        [],
      ).steps(RoleText.of(dealt, inGame: inGame)),
      null => RoleSteps.of(dealt, inGame: inGame, live: true),
    }, report: saw != null || since != null),
  ]);

  /// "You" for the rest of the night once the Doppelganger's look has come
  /// back: the card of the role she is now, "You are now" over its name. Once
  /// her turn has shown or done something ([saw]: window 2's result, else her
  /// follow-up's) it says that, and whom she copied ([FaceReport]); until then
  /// whom is said only when she did not pick them. [since]: the night is over
  /// ([RoleText.after]), and the line over the name is whom she copied.
  factory FaceContent.became(
    CopiedResult look,
    NightPrompt prompt, {
    NightResult? saw,
    Set<RoleId>? inGame,
    String? since,
  }) {
    final result = saw ?? look.followUp;
    final text = RoleText.copied(look.role, inGame: inGame);
    final talk = since != null;
    final over = talk
        ? SawCopy.youCopied.fill({'name': look.name})
        : NightCopy.youAreNow;
    final steps = switch (result) {
      final result? => FaceReport.steps(
        look.role,
        result,
        copy: look,
        inGame: inGame,
        since: since,
      ),
      null when since != null => _toldNothing(
        look.role,
        text,
        since,
        copy: look,
        inGame: inGame,
      ),
      null when prompt == NightPrompt.loneWerewolf => const FaceTeam.werewolves(
        [],
      ).steps(text, over: over),
      null => RoleSteps(
        text,
        act: RoleSteps.actOf(look.role, live: true),
        over: over,
      ),
    };
    final copied = NightCopy.copied.fill({'name': look.name});
    // A team told, or nothing yet: the card does not name whom she copied.
    final said = talk || (result != null && result.told == null);
    return FaceContent([
      FacePage.role(
        look.chose || said ? steps : steps.also(copied),
        report: result != null || talk,
      ),
    ]);
  }

  /// The card after the night of [played], whose turn told this phone nothing:
  /// it slept, or did nothing. A Doppelganger slept too, but had seen a card.
  static RoleSteps _toldNothing(
    RoleId played,
    RoleText text,
    String since, {
    CopiedResult? copy,
    Set<RoleId>? inGame,
  }) {
    if (!text.sleeps) {
      return FaceReport.steps(
        played,
        const DidNothingResult._(),
        copy: copy,
        inGame: inGame,
        since: since,
      );
    }
    final after = text.after(since);
    return RoleSteps(
      copy == null ? after : after.tonight(const [NightCopy.slept]),
      act: RoleSteps.actOf(played),
      over: copy == null ? null : SawCopy.youCopied.fill({'name': copy.name}),
    );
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
