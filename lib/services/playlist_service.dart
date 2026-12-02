import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class PlaylistService {
  // Storage Keys
  static const String _playlistsKey = 'playlists';
  static const String _historyKey = 'recently_played';
  static const String _favoritesKey = 'favorites';

  // ==========================
  // PLAYLIST MANAGEMENT
  // ==========================

  // Create a new empty playlist
  static Future<void> createPlaylist(String name) async {
    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic> playlists = jsonDecode(
      prefs.getString(_playlistsKey) ?? '{}',
    );

    if (!playlists.containsKey(name)) {
      playlists[name] = []; // Initialize empty list
      await prefs.setString(_playlistsKey, jsonEncode(playlists));
    }
  }

  // Add a song ID to a specific playlist
  static Future<void> addSongToPlaylist(String playlistName, int songId) async {
    await addSongsToPlaylist(playlistName, [songId]);
  }

  static Future<void> addSongsToPlaylist(
    String playlistName,
    Iterable<int> songIds,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic> playlists = jsonDecode(
      prefs.getString(_playlistsKey) ?? '{}',
    );

    if (playlists.containsKey(playlistName)) {
      List<dynamic> songs = playlists[playlistName];
      final knownIds = songs.toSet();
      final additions = songIds.where((id) => knownIds.add(id)).toList();
      if (additions.isNotEmpty) {
        songs.addAll(additions);
        await prefs.setString(_playlistsKey, jsonEncode(playlists));
      }
    }
  }

  // Remove a song from a playlist
  static Future<void> removeSongFromPlaylist(
    String playlistName,
    int songId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic> playlists = jsonDecode(
      prefs.getString(_playlistsKey) ?? '{}',
    );

    if (playlists.containsKey(playlistName)) {
      List<dynamic> songs = playlists[playlistName];
      songs.remove(songId); // Remove the ID
      playlists[playlistName] = songs; // Update map
      await prefs.setString(_playlistsKey, jsonEncode(playlists));
    }
  }

  // Delete an entire playlist
  static Future<void> deletePlaylist(String playlistName) async {
    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic> playlists = jsonDecode(
      prefs.getString(_playlistsKey) ?? '{}',
    );

    if (playlists.containsKey(playlistName)) {
      playlists.remove(playlistName);
      await prefs.setString(_playlistsKey, jsonEncode(playlists));
    }
  }

  // Get all playlists
  static Future<Map<String, List<dynamic>>> getPlaylists() async {
    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic> decoded = jsonDecode(
      prefs.getString(_playlistsKey) ?? '{}',
    );
    return decoded.map(
      (key, value) => MapEntry(key, List<dynamic>.from(value)),
    );
  }

  // ==========================
  // RECENTLY PLAYED HISTORY
  // ==========================

  static Future<void> addSongToHistory(int songId) async {
    final prefs = await SharedPreferences.getInstance();
    List<String> history = prefs.getStringList(_historyKey) ?? [];
    if (history.isNotEmpty && history.first == songId.toString()) return;

    // Remove if already exists (so we can move it to the top)
    history.remove(songId.toString());

    // Add to the front of the list
    history.insert(0, songId.toString());

    // Keep only the last 50 songs to save space
    if (history.length > 50) {
      history = history.sublist(0, 50);
    }

    await prefs.setStringList(_historyKey, history);
  }

  static Future<List<int>> getRecentlyPlayed() async {
    final prefs = await SharedPreferences.getInstance();
    List<String> history = prefs.getStringList(_historyKey) ?? [];
    return history.map((e) => int.parse(e)).toList();
  }

  // ==========================
  // FAVORITES (LIKED SONGS)
  // ==========================

  // Toggle: If liked, remove it. If not, add it. Returns new status.
  static Future<bool> toggleFavorite(int songId) async {
    final prefs = await SharedPreferences.getInstance();
    List<String> favorites = prefs.getStringList(_favoritesKey) ?? [];
    String idStr = songId.toString();

    bool isLiked;
    if (favorites.contains(idStr)) {
      favorites.remove(idStr);
      isLiked = false;
    } else {
      favorites.add(idStr);
      isLiked = true;
    }
    await prefs.setStringList(_favoritesKey, favorites);
    return isLiked;
  }

  // Check if a specific song is liked
  static Future<bool> isFavorite(int songId) async {
    final prefs = await SharedPreferences.getInstance();
    List<String> favorites = prefs.getStringList(_favoritesKey) ?? [];
    return favorites.contains(songId.toString());
  }

  // Get all favorite IDs
  static Future<List<int>> getFavorites() async {
    final prefs = await SharedPreferences.getInstance();
    List<String> favorites = prefs.getStringList(_favoritesKey) ?? [];
    return favorites.map((e) => int.parse(e)).toList();
  }
}
