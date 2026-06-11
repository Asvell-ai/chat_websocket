class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.text,
    required this.type,
    required this.audioBase64,
    required this.audioMimeType,
    required this.audioFileExtension,
    required this.audioDurationMillis,
    required this.senderId,
    required this.senderName,
    required this.platform,
    required this.createdAt,
  });

  final String id;
  final String text;
  final String type;
  final String audioBase64;
  final String audioMimeType;
  final String audioFileExtension;
  final int audioDurationMillis;
  final String senderId;
  final String senderName;
  final String platform;
  final int createdAt;

  bool get isVoice => type == 'voice' && audioBase64.trim().isNotEmpty;

  factory ChatMessage.fromMap(String id, Map<Object?, Object?> data) {
    return ChatMessage(
      id: id,
      text: (data['text'] ?? '').toString(),
      type: (data['type'] ?? 'text').toString(),
      audioBase64: (data['audioBase64'] ?? '').toString(),
      audioMimeType: (data['audioMimeType'] ?? '').toString(),
      audioFileExtension: (data['audioFileExtension'] ?? '').toString(),
      audioDurationMillis: _parseMillis(data['audioDurationMillis']),
      senderId: (data['senderId'] ?? '').toString(),
      senderName: (data['senderName'] ?? 'Guest').toString(),
      platform: (data['platform'] ?? '').toString(),
      createdAt: _parseCreatedAt(data),
    );
  }
}

int _parseCreatedAt(Map<Object?, Object?> data) {
  final serverCreatedAt = _parseMillis(data['createdAt']);
  if (serverCreatedAt > 0) {
    return serverCreatedAt;
  }
  return _parseMillis(data['clientCreatedAt']);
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
