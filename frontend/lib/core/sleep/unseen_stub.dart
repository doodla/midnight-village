/// Not the web: an app is opened by someone.
Future<void>? unseenUntil() => null;

/// Only a page in a browser comes back from its memory.
void Function() onReturnFromMemory(void Function() then) => () {};
