import 'package:flutter/material.dart';
import '../services/playlist_service.dart';
import 'recently_played_screen.dart';
import 'favorites_screen.dart';
import 'folders_screen.dart';
import 'artists_screen.dart'; // Imported Artists Screen here

class LibraryScreen extends StatelessWidget {
  final VoidCallback onRecentlyAddedPressed;

  const LibraryScreen({super.key, required this.onRecentlyAddedPressed});

  void _showCreatePlaylistDialog(BuildContext context) {
    TextEditingController controller = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text(
          "New Playlist",
          style: TextStyle(color: Colors.white),
        ),
        content: TextField(
          controller: controller,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: "Enter name",
            hintStyle: TextStyle(color: Colors.white54),
            enabledBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: Colors.deepPurpleAccent),
            ),
          ),
        ),
        actions: [
          TextButton(
            child: const Text("Cancel"),
            onPressed: () => Navigator.pop(context),
          ),
          TextButton(
            child: const Text(
              "Create",
              style: TextStyle(color: Colors.deepPurpleAccent),
            ),
            onPressed: () async {
              if (controller.text.isNotEmpty) {
                await PlaylistService.createPlaylist(controller.text);
                if (context.mounted) Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text("Playlist Created")),
                );
              }
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Padding
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 20),
            child: Text(
              "Library",
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ),

          // 1. My Favorites
          _buildLibraryButton(context, Icons.favorite, "My Favorites", () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const FavoritesScreen()),
            );
          }),

          // NEW: 2. Artists Option Relocated here
          _buildLibraryButton(context, Icons.person, "Artists", () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => ArtistsScreen()),
            );
          }),

          // 3. New Playlist
          _buildLibraryButton(context, Icons.add_box, "New Playlist", () {
            _showCreatePlaylistDialog(context);
          }),

          // 4. Recently Played
          _buildLibraryButton(context, Icons.history, "Recently Played", () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const RecentlyPlayedScreen(),
              ),
            );
          }),

          // 5. Recently Added
          _buildLibraryButton(
            context,
            Icons.library_add,
            "Recently Added",
            onRecentlyAddedPressed,
          ),

          // 6. Folders
          _buildLibraryButton(context, Icons.folder, "Folders", () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const FoldersScreen()),
            );
          }),

          // Extra space at bottom
          const SizedBox(height: 100),
        ],
      ),
    );
  }

  Widget _buildLibraryButton(
    BuildContext context,
    IconData icon,
    String title,
    VoidCallback onTap,
  ) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(12), 
        border: Border.all(color: Colors.white.withOpacity(0.05)),
      ),
      child: ListTile(
        onTap: onTap,
        dense: true, 
        contentPadding: const EdgeInsets.only(
          left: 12,
          right: 12,
        ), 
        leading: Container(
          width: 45,
          height: 45,
          decoration: BoxDecoration(
            color: Colors.deepPurpleAccent.withOpacity(0.2),
            borderRadius: BorderRadius.circular(8), 
          ),
          child: Icon(icon, color: Colors.deepPurpleAccent, size: 24),
        ),
        title: Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        trailing: const Icon(
          Icons.arrow_forward_ios,
          color: Colors.white30,
          size: 14,
        ),
      ),
    );
  }
}