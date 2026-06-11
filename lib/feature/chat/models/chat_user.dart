class ChatUser {
  const ChatUser({
    required this.id,
    required this.name,
    required this.isOnline,
    required this.platform,
    required this.lastSeen,
  });

  final String id;
  final String name;
  final bool isOnline;
  final String platform;
  final int lastSeen;

  factory ChatUser.fromMap(String id, Map<Object?, Object?> data) {
    return ChatUser(
      id: id,
      name: (data['name'] ?? 'Guest').toString(),
      isOnline: data['isOnline'] == true,
      platform: (data['platform'] ?? '').toString(),
      lastSeen: _parseMillis(data['lastSeen']),
    );
  }
}

int _parseMillis(dynamic value) {
  if (value is int) {
    return value;
  }
  if (value is double) {
    return value.toInt();
  }
  if (value is String) {
    return int.tryParse(value) ?? 0;
  }
  return 0;
}
