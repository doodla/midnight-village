/// A part of a screen, or some, made anew only when what it is made from is
/// another. Flutter does not build the same widget again, so a screen that is
/// handed everything the server tells builds only what changed.
class Kept<T extends Object> {
  Object? _from;
  T? _made;

  T call(Object from, T Function() make) {
    if (_made case final made? when _from == from) return made;
    _from = from;
    return _made = make();
  }
}
