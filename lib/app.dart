import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:permission_handler/permission_handler.dart';

import 'cubit/chat_cubit.dart';
import 'cubit/chat_state.dart';
import 'feature/chat/models/local_profile.dart';
import 'feature/chat/screens/auth_screen.dart';
import 'feature/chat/screens/home_shell.dart';
import 'feature/chat/services/chat_service.dart';
import 'feature/chat/services/lifecycle/lifecycle_config_repository.dart';
import 'feature/chat/services/notification/custom_notification_sound_service.dart';
import 'feature/chat/services/notification_service.dart';

class ChatApp extends StatelessWidget {
  const ChatApp({
    super.key,
    required this.chatService,
    required this.notificationService,
    required this.lifecycleConfigRepository,
    required this.customNotificationSoundService,
    required this.profile,
  });

  final ChatService chatService;
  final NotificationService notificationService;
  final LifecycleConfigRepository lifecycleConfigRepository;
  final CustomNotificationSoundService customNotificationSoundService;
  final LocalProfile profile;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,

      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2563EB),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF5F7FB),
      ),
      home: BlocProvider(
        create: (_) => ChatCubit(
          chatService: chatService,
          notificationService: notificationService,
          lifecycleConfigRepository: lifecycleConfigRepository,
          customNotificationSoundService: customNotificationSoundService,
          initialProfile: profile,
        ),
        child: const _RootScreen(),
      ),
    );
  }
}

class _RootScreen extends StatefulWidget {
  const _RootScreen();

  @override
  State<_RootScreen> createState() => _RootScreenState();
}

class _RootScreenState extends State<_RootScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ChatCubit>().notifyFlutterUiReady();
      _requestPermissions();
    });
  }

  Future<void> _requestPermissions() async {
    await [
      Permission.notification,
      Permission.microphone,
      Permission.systemAlertWindow,
      Permission.ignoreBatteryOptimizations,
    ].request();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ChatCubit, ChatState>(
      builder: (context, state) {
        if (!state.isAuthenticated) {
          return const AuthScreen();
        }

        return const HomeShell();
      },
    );
  }
}
