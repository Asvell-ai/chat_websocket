import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../notification_service.dart';

/// Foydalanuvchi tanlagan notification musiqasini saqlaydi va native tomonga yuboradi.
class CustomNotificationSoundService {
  CustomNotificationSoundService({
    required SharedPreferences preferences,
    required NotificationService notificationService,
  }) : _preferences = preferences,
       _notificationService = notificationService;

  static const _soundPathKey = 'custom_notification_sound_path_v1';
  static const _soundNameKey = 'custom_notification_sound_name_v1';

  static const _knownAudioExtensions = <String>{
    'mp3',
    'wav',
    'ogg',
    'm4a',
    'aac',
    'flac',
    'opus',
    'amr',
    '3gp',
    'aiff',
    'aif',
    'caf',
    'wma',
    'mid',
    'midi',
    'mp4',
    'webm',
  };

  final SharedPreferences _preferences;
  final NotificationService _notificationService;

  String? get savedSoundPath => _preferences.getString(_soundPathKey);
  String? get savedSoundName => _preferences.getString(_soundNameKey);

  Future<String?> pickAndSaveSound() async {
    if (kIsWeb || !Platform.isAndroid) {
      return null;
    }

    final picked = await _pickAudioFile();
    if (picked == null) {
      return null;
    }

    final extension = _normalizeExtension(picked.extension, picked.name);
    final appDir = await getApplicationDocumentsDirectory();
    final soundsDir = Directory('${appDir.path}/notification_sounds');
    if (!await soundsDir.exists()) {
      await soundsDir.create(recursive: true);
    }

    final targetFile = File('${soundsDir.path}/custom_notification.$extension');
    final bytes = picked.bytes;
    if (bytes != null) {
      await targetFile.writeAsBytes(bytes, flush: true);
    } else if (picked.path != null && picked.path!.isNotEmpty) {
      await File(picked.path!).copy(targetFile.path);
    } else {
      return null;
    }

    await _preferences.setString(_soundPathKey, targetFile.path);
    await _preferences.setString(
      _soundNameKey,
      picked.name.isNotEmpty ? picked.name : targetFile.path.split('/').last,
    );

    await _notificationService.syncCustomNotificationSound(targetFile.path);
    return targetFile.path;
  }

  Future<void> clearCustomSound() async {
    final path = savedSoundPath;
    if (path != null) {
      try {
        final file = File(path);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {
        // Fayl o'chirilmasa ham default ovozga qaytamiz.
      }
    }

    await _preferences.remove(_soundPathKey);
    await _preferences.remove(_soundNameKey);
    await _notificationService.clearCustomNotificationSound();
  }

  Future<PlatformFile?> _pickAudioFile() async {
    final audioResult = await FilePicker.platform.pickFiles(
      type: FileType.audio,
      withData: true,
      allowMultiple: false,
    );
    final audioFile = audioResult?.files.single;
    if (audioFile != null) {
      return audioFile;
    }

    final anyResult = await FilePicker.platform.pickFiles(
      type: FileType.any,
      withData: true,
      allowMultiple: false,
    );
    final anyFile = anyResult?.files.single;
    if (anyFile == null) {
      return null;
    }

    if (_isLikelyAudioFile(anyFile)) {
      return anyFile;
    }

    return null;
  }

  bool _isLikelyAudioFile(PlatformFile file) {
    final extension = _normalizeExtension(file.extension, file.name);
    if (_knownAudioExtensions.contains(extension)) {
      return true;
    }

    final lowerName = file.name.toLowerCase();
    return _knownAudioExtensions.any((ext) => lowerName.endsWith('.$ext'));
  }

  String _normalizeExtension(String? extension, String fileName) {
    final normalized = extension?.trim().toLowerCase();
    if (normalized != null && normalized.isNotEmpty) {
      return normalized;
    }

    final dotIndex = fileName.lastIndexOf('.');
    if (dotIndex != -1 && dotIndex < fileName.length - 1) {
      return fileName.substring(dotIndex + 1).toLowerCase();
    }

    return 'mp3';
  }
}
