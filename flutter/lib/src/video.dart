import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Ce qu'un lecteur vidéo reçoit. Le SDK utilise le paquet officiel video_player ; pour brancher le vôtre :
/// `EasyAdVideoPlayer.builder = (context, request) => …`.
class EasyAdVideoRequest {
  const EasyAdVideoRequest({required this.url, this.start, this.end, required this.muted, required this.paused, required this.fit, this.onReady, this.onEnd, this.onError});
  final String url;

  /// Extrait choisi par l'annonceur.
  final Duration? start, end;
  final bool muted;
  final bool paused;
  final BoxFit fit;
  final VoidCallback? onReady, onEnd, onError;
}

/// Vidéo d'une annonce, jouée une fois, sans commandes.
class EasyAdVideoPlayer extends StatefulWidget {
  const EasyAdVideoPlayer(this.request, {super.key});
  final EasyAdVideoRequest request;

  /// Votre propre lecteur, à la place de video_player.
  static Widget Function(BuildContext context, EasyAdVideoRequest request)? builder;

  static Widget create(BuildContext context, EasyAdVideoRequest r) => builder?.call(context, r) ?? EasyAdVideoPlayer(r);

  @override
  State<EasyAdVideoPlayer> createState() => _EasyAdVideoPlayerState();
}

class _EasyAdVideoPlayerState extends State<EasyAdVideoPlayer> {
  late final VideoPlayerController _c;
  bool _ready = false, _ended = false, _failed = false;

  @override
  void initState() {
    super.initState();
    // mixWithOthers : la musique de la personne ne s'arrête pas pour une publicité muette
    _c = VideoPlayerController.networkUrl(Uri.parse(widget.request.url), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
    _start();
  }

  Future<void> _start() async {
    try {
      await _c.initialize();
      if (!mounted) return;
      await _c.setVolume(widget.request.muted ? 0 : 1);
      if (widget.request.start != null) await _c.seekTo(widget.request.start!);
      if (!mounted) return;
      _c.addListener(_tick);
      setState(() => _ready = true);
      widget.request.onReady?.call();
      if (!widget.request.paused) await _c.play();
    } catch (_) {
      _fail();
    }
  }

  void _fail() {
    if (_failed || !mounted) return;
    _failed = true;
    widget.request.onError?.call();
  }

  void _tick() {
    final v = _c.value;
    if (v.hasError) return _fail();
    final end = widget.request.end;
    if (!_ended && (v.isCompleted || (end != null && v.position >= end))) {
      _ended = true;
      unawaited(_c.pause());
      widget.request.onEnd?.call();
    }
  }

  @override
  void didUpdateWidget(EasyAdVideoPlayer old) {
    super.didUpdateWidget(old);
    if (!_ready) return;
    if (old.request.muted != widget.request.muted) unawaited(_c.setVolume(widget.request.muted ? 0 : 1));
    if (old.request.paused != widget.request.paused && !_ended) unawaited(widget.request.paused ? _c.pause() : _c.play());
  }

  @override
  void dispose() {
    _c.removeListener(_tick);
    unawaited(_c.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const ColoredBox(color: Color(0xFF0B1220), child: SizedBox.expand());
    return ClipRect(
      child: FittedBox(fit: widget.request.fit, clipBehavior: Clip.hardEdge, child: SizedBox(width: _c.value.size.width, height: _c.value.size.height, child: VideoPlayer(_c))),
    );
  }
}
