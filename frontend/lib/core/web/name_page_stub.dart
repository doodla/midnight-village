/// The name typed on the web page before the app was there (#607).
abstract interface class NamePage {
  /// The name, once Join is tapped there; after [taken] the next one.
  Future<String> get name;

  /// Somebody at the table has that name: the page says so and asks again.
  void taken();

  /// Takes the page away once what it covers is on the glass.
  Future<void> close();
}

/// Not the web: there is no such page (`name_page_web.dart`).
NamePage? openNamePage() => null;
