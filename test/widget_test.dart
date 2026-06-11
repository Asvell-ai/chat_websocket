import 'package:flutter_test/flutter_test.dart';

import 'package:chat_app/feature/chat/services/chat_service.dart';

void main() {
  test('guest name uses stable last 4 chars', () {
    expect(ChatService.buildGuestName('user_12345678'), 'Guest 5678');
    expect(ChatService.buildGuestName('ab'), 'Guest ab');
  });
}
