import 'package:flutter/material.dart';
import 'package:on_audio_query/on_audio_query.dart';

import '../services/song_artwork_cache.dart';
import 'song_thumbnail.dart';

/// Artwork caches are shared across routes, with separate small/large images.
class CachedArtwork extends StatelessWidget {
  const CachedArtwork({
    super.key,
    required this.id,
    required this.type,
    this.artworkWidth = 50,
    this.artworkHeight = 50,
    this.artworkBorder,
    this.artworkFit = BoxFit.cover,
    this.artworkQuality = FilterQuality.low,
    this.size = SongArtworkCache.thumbnailSize,
    this.nullArtworkWidget,
  });

  final int id;
  final ArtworkType type;
  final double artworkWidth;
  final double artworkHeight;
  final BorderRadius? artworkBorder;
  final BoxFit artworkFit;
  final FilterQuality artworkQuality;
  final int size;
  final Widget? nullArtworkWidget;

  @override
  Widget build(BuildContext context) {
    final cache = type == ArtworkType.ALBUM
        ? SongArtworkCache.albums
        : size > 200
        ? SongArtworkCache.covers
        : SongArtworkCache.audio;
    return SizedBox(
      width: artworkWidth,
      height: artworkHeight,
      child: ClipRRect(
        borderRadius: artworkBorder ?? BorderRadius.circular(12),
        child: SongThumbnail(
          key: ValueKey((id, cache)),
          songId: id,
          cache: cache,
          decodeSize: size > 200 ? 600 : SongArtworkCache.thumbnailSize,
          fit: artworkFit,
          filterQuality: artworkQuality,
          placeholder: nullArtworkWidget,
        ),
      ),
    );
  }
}
