/// Not the web: nothing tells the app; the socket's own silence does.
Stream<void> networkReturns() => const Stream.empty();

bool noNetwork() => false;
