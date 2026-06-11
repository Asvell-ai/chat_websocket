import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'firebase_options.dart';
import 'feature/chat/services/chat_service.dart';
import 'feature/chat/services/lifecycle/lifecycle_config_repository.dart';
import 'feature/chat/services/notification/custom_notification_sound_service.dart';
import 'feature/chat/services/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final results = await Future.wait([
    Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform),
    SharedPreferences.getInstance(),
  ]);
  final prefs = results[1] as SharedPreferences;
  final isDesired = prefs.getBool('socket_connection_desired') ?? false;

  final notificationService = NotificationService(preferences: prefs);
  final lifecycleConfigRepository = LifecycleConfigRepository(prefs);
  final customNotificationSoundService = CustomNotificationSoundService(
    preferences: prefs,
    notificationService: notificationService,
  );
  final chatService = ChatService(
    preferences: prefs,
    notificationService: notificationService,
    initialConnectionDesired: isDesired,
  );
  final profile = await chatService.loadLocalProfile();

  runApp(
    ChatApp(
      chatService: chatService,
      notificationService: notificationService,
      lifecycleConfigRepository: lifecycleConfigRepository,
      customNotificationSoundService: customNotificationSoundService,
      profile: profile,
    ),
  );
}
