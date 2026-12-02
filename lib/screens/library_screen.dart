import 'package:flutter/material.dart';
import '../services/playlist_service.dart';
import 'recently_played_screen.dart';
import 'favorites_screen.dart';
import 'folders_screen.dart';
import 'artists_screen.dart'; // Imported Artists Screen here
import '../theme/app_theme.dart';
import 'settings_screen.dart';

class LibraryScreen extends StatelessWidget {
  final VoidCallback onRecentlyAddedPressed;

  const LibraryScreen({super.key, required this.onRecentlyAddedPressed});

  void _showCreatePlaylistDialog(BuildContext context) {
    TextEditingController controller = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.backgroundLight,
        title: Text("New Playlist", style: AppTheme.textTheme.titleLarge),
        content: TextField(
          controller: controller,
          style: AppTheme.textTheme.bodyLarge,
          decoration: InputDecoration(
            hintText: "Enter name",
            hintStyle: AppTheme.textTheme.bodyLarge?.copyWith(
              color: AppTheme.textMuted,
            ),
            enabledBorder: const UnderlineInputBorder(
              borderSide: BorderSide(color: AppTheme.accentPrimary),
            ),
          ),
        ),
        actions: [
          TextButton(
            child: const Text("Cancel"),
            onPressed: () => Navigator.pop(context),
          ),
          TextButton(
            child: Text(
              "Create",
              style: AppTheme.textTheme.labelLarge?.copyWith(
                color: AppTheme.accentPrimary,
              ),
            ),
            onPressed: () async {
              if (controller.text.isNotEmpty) {
                await PlaylistService.createPlaylist(controller.text);
                if (!context.mounted) return;
                final messenger = ScaffoldMessenger.of(context);
                Navigator.pop(context);
                messenger.showSnackBar(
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
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header Padding
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 20,
                ),
                child: Text("Library", style: AppTheme.textTheme.displayMedium),
              ),

              // 1. My Favorites
              _buildLibraryButton(
                context,
                Icons.favorite_rounded,
                "My Favorites",
                () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const FavoritesScreen(),
                    ),
                  );
                },
              ),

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
              _buildLibraryButton(
                context,
                Icons.history,
                "Recently Played",
                () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const RecentlyPlayedScreen(),
                    ),
                  );
                },
              ),

              // 5. Recently Added
              _buildLibraryButton(
                context,
                Icons.library_add,
                "Recently Added",
                onRecentlyAddedPressed,
              ),

              // 6. Folders
              _buildLibraryButton(context, Icons.folder_rounded, "Folders", () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const FoldersScreen(),
                  ),
                );
              }),

              // Extra space at bottom
              _buildLibraryButton(
                context,
                Icons.settings_outlined,
                'Settings',
                () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const SettingsScreen()),
                  );
                },
              ),
              const SizedBox(height: 100),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLibraryButton(
    BuildContext context,
    IconData icon,
    String title,
    VoidCallback onTap,
  ) {
    return AppTheme.buildGlassContainer(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      borderRadius: 16,
      opacity: 0.05,
      child: ListTile(
        onTap: onTap,
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        leading: Container(
          width: 45,
          height: 45,
          decoration: BoxDecoration(
            color: AppTheme.accentPrimary.withValues(alpha: 0.2),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: AppTheme.accentPrimary, size: 24),
        ),
        title: Text(
          title,
          style: AppTheme.textTheme.titleMedium?.copyWith(fontSize: 16),
        ),
        trailing: const Icon(
          Icons.arrow_forward_ios,
          color: AppTheme.textMuted,
          size: 14,
        ),
      ),
    );
  }
}
