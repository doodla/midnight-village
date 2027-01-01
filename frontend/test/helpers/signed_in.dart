import 'package:flutter_riverpod/misc.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/domain/user.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';

/// The phone's account starts at [state], with nothing read or saved; it takes
/// the name the table has for the player, as the app's own does.
Override accountOf(AuthState state) =>
    authProvider.overrideWith(() => SignedIn(state));

class SignedIn extends AuthNotifier {
  SignedIn(this._start);

  final AuthState _start;

  @override
  AuthState build() => _start;

  @override
  Future<void> renamed(int id, String name) async {
    if (state case AuthAuthenticated(:final user) when user.id == id) {
      state = AuthState.authenticated(User(id: id, displayName: name));
    }
  }
}
