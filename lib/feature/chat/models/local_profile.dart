class LocalProfile {
  const LocalProfile({required this.userId, required this.displayName});

  final String userId;
  final String displayName;

  LocalProfile copyWith({String? userId, String? displayName}) {
    return LocalProfile(
      userId: userId ?? this.userId,
      displayName: displayName ?? this.displayName,
    );
  }
}
