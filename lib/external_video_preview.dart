import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// A lightweight preview card for YouTube and TikTok links shared as statuses.
/// YouTube thumbnails are derived from the public video ID; TikTok thumbnails
/// are resolved from TikTok's oEmbed metadata.
class ExternalVideoPreview extends StatefulWidget {
  final String url;
  final String platform;
  final VoidCallback onTap;
  final double? height;
  final bool fullScreen;

  const ExternalVideoPreview({
    super.key,
    required this.url,
    required this.platform,
    required this.onTap,
    this.height,
    this.fullScreen = false,
  });

  @override
  State<ExternalVideoPreview> createState() => _ExternalVideoPreviewState();
}

class _ExternalVideoPreviewState extends State<ExternalVideoPreview> {
  String? _thumbnail;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _resolveThumbnail();
  }

  @override
  void didUpdateWidget(covariant ExternalVideoPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url || oldWidget.platform != widget.platform) {
      _thumbnail = null;
      _loading = true;
      _resolveThumbnail();
    }
  }

  String? _youtubeId() {
    final uri = Uri.tryParse(widget.url);
    if (uri == null) return null;
    final host = uri.host.toLowerCase();
    String? id;
    if (host == 'youtu.be' || host == 'www.youtu.be') {
      id = uri.pathSegments.isEmpty ? null : uri.pathSegments.first;
    } else if (host.endsWith('youtube.com')) {
      id = uri.queryParameters['v'];
      if (id == null &&
          uri.pathSegments.length >= 2 &&
          ['shorts', 'embed', 'live'].contains(uri.pathSegments.first)) {
        id = uri.pathSegments[1];
      }
    }
    if (id == null || !RegExp(r'^[A-Za-z0-9_-]{6,20}$').hasMatch(id)) {
      return null;
    }
    return id;
  }

  Future<void> _resolveThumbnail() async {
    String? thumbnail;
    if (widget.platform == 'youtube') {
      final id = _youtubeId();
      if (id != null) {
        thumbnail = 'https://img.youtube.com/vi/$id/hqdefault.jpg';
      }
    } else {
      try {
        final response = await http
            .get(
              Uri.https('www.tiktok.com', '/oembed', {'url': widget.url}),
              headers: const {'Accept': 'application/json'},
            )
            .timeout(const Duration(seconds: 9));
        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          if (data is Map && data['thumbnail_url'] is String) {
            thumbnail = data['thumbnail_url'] as String;
          }
        }
      } catch (_) {
        // Keep a branded fallback when TikTok metadata is unavailable.
      }
    }
    if (!mounted) return;
    setState(() {
      _thumbnail = thumbnail;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final radius = widget.fullScreen ? 0.0 : 18.0;
    return Material(
      color: const Color(0xFF101820),
      child: InkWell(
        onTap: widget.onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: SizedBox(
            width: double.infinity,
            height: widget.height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (_thumbnail != null)
                  Image.network(
                    _thumbnail!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _fallback(),
                  )
                else
                  _fallback(),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: .08),
                        Colors.black.withValues(alpha: .68),
                      ],
                    ),
                  ),
                ),
                Center(
                  child: Container(
                    width: widget.fullScreen ? 82 : 62,
                    height: widget.fullScreen ? 82 : 62,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: .52),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white70, width: 1.4),
                    ),
                    child: Icon(
                      Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: widget.fullScreen ? 58 : 44,
                    ),
                  ),
                ),
                Positioned(
                  left: 14,
                  bottom: 13,
                  child: Row(
                    children: [
                      Icon(
                        widget.platform == 'youtube'
                            ? Icons.smart_display_rounded
                            : Icons.music_video_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                      const SizedBox(width: 7),
                      Text(
                        widget.platform == 'youtube' ? 'YouTube' : 'TikTok',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          shadows: [
                            Shadow(color: Colors.black54, blurRadius: 8),
                          ],
                        ),
                      ),
                      if (_loading) ...[
                        const SizedBox(width: 9),
                        const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.5,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const Positioned(
                  right: 13,
                  bottom: 14,
                  child: Text(
                    'Tap to watch',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _fallback() => Container(
    color: const Color(0xFF18252D),
    alignment: Alignment.center,
    child: Icon(
      widget.platform == 'youtube'
          ? Icons.smart_display_rounded
          : Icons.music_video_rounded,
      color: Colors.white24,
      size: widget.fullScreen ? 100 : 64,
    ),
  );
}
