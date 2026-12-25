import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Subtle, offline, rate-limited send sounds for Live Chat and AARTAV AI.
/// - Live Chat send: crisp short "tick" (`assets/sounds/chat_send_tick.wav`)
/// - AI Chat send: soft futuristic chime/pulse (`assets/sounds/ai_send_pulse.wav`)
/// Respects system silent/ringer mode (`assistanceSonification` + no audio focus
/// theft), avoids overlap on rapid taps, and fails silently in tests/muted hosts.
class SendSoundService {
  SendSoundService._();

  static final SendSoundService instance = SendSoundService._();

  static const String _prefKey = 'aartav_send_sounds_enabled';
  static const String liveChatAsset = 'sounds/chat_send_tick.wav';
  static const String aiSendAsset = 'sounds/ai_send_pulse.wav';

  static const Duration _chatMinInterval = Duration(milliseconds: 180);
  static const Duration _aiMinInterval = Duration(milliseconds: 280);

  AudioPlayer? _chatPlayer;
  AudioPlayer? _aiPlayer;
  bool _enabled = true;
  bool _prefsLoaded = false;
  bool _contextConfigured = false;
  DateTime? _lastChatPlayedAt;
  DateTime? _lastAiPlayedAt;

  bool get isEnabled => _enabled;

  Future<void> _ensurePrefsLoaded() async {
    if (_prefsLoaded) return;
    _prefsLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(_prefKey) ?? true;
    } catch (_) {
      _enabled = true;
    }
  }

  Future<void> setEnabled(bool enabled) async {
    _enabled = enabled;
    _prefsLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefKey, enabled);
    } catch (_) {}
  }

  Future<void> _configureAudioContextIfNeeded() async {
    if (_contextConfigured || kIsWeb) return;
    _contextConfigured = true;
    try {
      await AudioPlayer.global.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            isSpeakerphoneOn: false,
            stayAwake: false,
            contentType: AndroidContentType.sonification,
            usageType: AndroidUsageType.assistanceSonification,
            audioFocus: AndroidAudioFocus.none,
          ),
          iOS: AudioContextIOS(
            category: AVAudioSessionCategory.ambient,
          ),
        ),
      );
    } catch (_) {
      // Ignore gracefully in tests or unsupported platforms.
    }
  }

  Future<void> playLiveChatSend() async {
    if (!_canPlay(lastPlayed: _lastChatPlayedAt, minInterval: _chatMinInterval)) {
      return;
    }
    _lastChatPlayedAt = DateTime.now();
    await _ensurePrefsLoaded();
    if (!_enabled) return;

    await _playAsset(
      isAi: false,
      assetPath: liveChatAsset,
      volume: 0.42,
    );
  }

  Future<void> playAiSend() async {
    if (!_canPlay(lastPlayed: _lastAiPlayedAt, minInterval: _aiMinInterval)) {
      return;
    }
    _lastAiPlayedAt = DateTime.now();
    await _ensurePrefsLoaded();
    if (!_enabled) return;

    await _playAsset(
      isAi: true,
      assetPath: aiSendAsset,
      volume: 0.36,
    );
  }

  bool _canPlay({
    required DateTime? lastPlayed,
    required Duration minInterval,
  }) {
    if (lastPlayed == null) return true;
    return DateTime.now().difference(lastPlayed) >= minInterval;
  }

  Future<void> _playAsset({
    required bool isAi,
    required String assetPath,
    required double volume,
  }) async {
    try {
      await _configureAudioContextIfNeeded();
      final player = isAi
          ? (_aiPlayer ??= AudioPlayer(playerId: 'aartav_ai_send'))
          : (_chatPlayer ??= AudioPlayer(playerId: 'aartav_chat_send'));
      await player.stop();
      await player.setPlayerMode(PlayerMode.lowLatency);
      await player.play(AssetSource(assetPath), volume: volume);
    } catch (e) {
      // Never break messaging if audio hardware/platform is unavailable or muted.
      debugPrint('SendSoundService skipped: $e');
    }
  }

  /// Exposes rate-limit check strictly for unit tests.
  @visibleForTesting
  static bool canTriggerAfter({
    required DateTime? lastPlayed,
    required DateTime now,
    required Duration minInterval,
  }) {
    if (lastPlayed == null) return true;
    return now.difference(lastPlayed) >= minInterval;
  }

  Future<void> dispose() async {
    await _chatPlayer?.dispose();
    await _aiPlayer?.dispose();
    _chatPlayer = null;
    _aiPlayer = null;
  }
}
