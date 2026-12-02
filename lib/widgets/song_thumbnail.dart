import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/song_artwork_cache.dart';
import '../theme/app_theme.dart';

class SongThumbnail extends StatefulWidget {
  const SongThumbnail({
    super.key,
    required this.songId,
    required this.cache,
    this.decodeSize = SongArtworkCache.thumbnailSize,
    this.fit = BoxFit.cover,
    this.filterQuality = FilterQuality.low,
    this.placeholder,
  });

  final int songId;
  final SongArtworkCache cache;
  final int decodeSize;
  final BoxFit fit;
  final FilterQuality filterQuality;
  final Widget? placeholder;

  @override
  State<SongThumbnail> createState() => _SongThumbnailState();
}

class _SongThumbnailState extends State<SongThumbnail> {
  Uint8List? _bytes;
  Timer? _retryTimer;
  ArtworkRequest? _request;
  bool _requested = false;
  int _requestVersion = 0;
  int _cacheRevision = 0;

  @override
  void initState() {
    super.initState();
    _useCachedArtwork();
  }

  void _useCachedArtwork() {
    _cacheRevision = widget.cache.revision;
    _requested = widget.cache.contains(widget.songId);
    _bytes = widget.cache.peek(widget.songId);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tryLoad();
  }

  @override
  void didUpdateWidget(covariant SongThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.songId != widget.songId ||
        oldWidget.cache != widget.cache ||
        _cacheRevision != widget.cache.revision) {
      _requestVersion++;
      _retryTimer?.cancel();
      _request?.cancel();
      _request = null;
      _retryTimer = null;
      _useCachedArtwork();
      _tryLoad();
    }
  }

  void _tryLoad() {
    if (_requested || !mounted) return;
    // Wait out fast flings before requesting uncached artwork.
    if (!widget.cache.contains(widget.songId) &&
        Scrollable.recommendDeferredLoadingForContext(context)) {
      _retryTimer ??= Timer(const Duration(milliseconds: 100), () {
        _retryTimer = null;
        _tryLoad();
      });
      return;
    }
    _requested = true;
    final version = _requestVersion;
    final request = _request = widget.cache.request(widget.songId);
    request.future.then((bytes) {
      if (!mounted || version != _requestVersion) return;
      setState(() => _bytes = bytes);
    });
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _request?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) return _placeholder();
    return Image.memory(
      bytes,
      cacheWidth: widget.decodeSize,
      cacheHeight: widget.decodeSize,
      fit: widget.fit,
      filterQuality: widget.filterQuality,
      errorBuilder: (context, error, stackTrace) => _placeholder(),
    );
  }

  Widget _placeholder() {
    if (widget.placeholder != null) return widget.placeholder!;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppTheme.accentPrimary.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Center(
        child: Icon(Icons.music_note, color: Colors.purpleAccent),
      ),
    );
  }
}
