/// Ilova qaysi holatda ekanligini bildiradi.
/// - [foreground]: foydalanuvchi chat ekranida
/// - [background]: ilova yopilgan yoki boshqa ilovada, lekin telefon ochiq
/// - [locked]: ekran o'chiq yoki qulf (lock screen) faol
enum AppPresenceState {
  foreground,
  background,
  locked;

  String get label => switch (this) {
    AppPresenceState.foreground => 'Foreground',
    AppPresenceState.background => 'Background',
    AppPresenceState.locked => 'Lock',
  };

  String get description => switch (this) {
    AppPresenceState.foreground =>
      'Ilova ochiq va ekranda ko\'rinmoqda',
    AppPresenceState.background =>
      'Ilovadan chiqilgan, lekin telefon ochiq',
    AppPresenceState.locked =>
      'Telefon qulflangan yoki ekran o\'chiq',
  };

  static AppPresenceState? fromKey(String? key) {
    return switch (key) {
      'foreground' => AppPresenceState.foreground,
      'background' => AppPresenceState.background,
      'locked' => AppPresenceState.locked,
      _ => null,
    };
  }

  String get storageKey => name;
}
