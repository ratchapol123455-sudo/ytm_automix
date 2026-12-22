import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../audio_source/domain/entities/track.dart';
import '../../domain/entities/history_entry.dart';

class SharedPrefsHistoryStorage {
  const SharedPrefsHistoryStorage({required this.prefs});

  static const String _kSearchHistory = 'ytm_search_history_v1';
  static const String _kPlayHistory = 'ytm_play_history_v1';
  static const String _kLikedTracks = 'ytm_liked_tracks_v1';
  static const String _kAutoplayRadio = 'ytm_autoplay_radio_v1';

  final SharedPreferences prefs;

  HistoryState load() {
    final searches = prefs.getStringList(_kSearchHistory) ?? const <String>[];
    final rawPlays = prefs.getString(_kPlayHistory);
    final plays = <PlayHistoryEntry>[];
    if (rawPlays != null && rawPlays.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawPlays);
        if (decoded is List) {
          for (final item in decoded.whereType<Map<String, dynamic>>()) {
            final parsed = PlayHistoryEntry.fromJson(item);
            if (parsed != null) plays.add(parsed);
          }
        }
      } catch (_) {
        // Ignore corrupted history JSON and start fresh.
      }
    }

    final rawLiked = prefs.getString(_kLikedTracks);
    final liked = <Track>[];
    if (rawLiked != null && rawLiked.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawLiked);
        if (decoded is List) {
          for (final item in decoded.whereType<Map<String, dynamic>>()) {
            final parsed = PlayHistoryEntry.trackFromJson(item);
            if (parsed != null) liked.add(parsed);
          }
        }
      } catch (_) {
        // Ignore corrupted liked tracks JSON and start fresh.
      }
    }

    return HistoryState(
      searchHistory: searches,
      playHistory: plays,
      likedTracks: liked,
      autoplayRadioEnabled: prefs.getBool(_kAutoplayRadio) ?? true,
    );
  }

  Future<void> save(HistoryState state) async {
    await prefs.setStringList(_kSearchHistory, state.searchHistory);
    await prefs.setString(
      _kPlayHistory,
      jsonEncode(state.playHistory.map((e) => e.toJson()).toList()),
    );
    await prefs.setString(
      _kLikedTracks,
      jsonEncode(
        state.likedTracks.map(PlayHistoryEntry.trackToJson).toList(),
      ),
    );
    await prefs.setBool(_kAutoplayRadio, state.autoplayRadioEnabled);
  }
}
