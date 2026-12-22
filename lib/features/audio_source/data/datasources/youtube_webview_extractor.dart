import 'dart:async';
import 'dart:convert';

import 'package:webview_flutter/webview_flutter.dart';

import '../../../settings/domain/entities/automix_settings.dart';
import '../../domain/entities/audio_stream_info.dart';
import '../../domain/repositories/webview_audio_extractor.dart';

/// Shared Mobile Safari User-Agent used by both the hidden extractor and
/// the in-app YouTube sign-in page so iPadOS does not redirect m.youtube.com
/// to desktop YouTube and YouTube serves iOS-native HLS + M4A streams.
const String kMobileSafariUserAgent =
    'Mozilla/5.0 (iPhone; CPU iPhone OS 18_3_2 like Mac OS X) '
    'AppleWebKit/605.1.15 (KHTML, like Gecko) '
    'Version/18.3 Mobile/15E148 Safari/604.1';

/// Extracts playable YouTube audio stream URLs using a real mounted WebView
/// (WKWebView on iOS / Android WebView) that shares the app's YouTube login
/// cookies and runs YouTube's own JS engine natively.
class YouTubeWebViewExtractor implements WebViewAudioExtractor {
  YouTubeWebViewExtractor() {
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(kMobileSafariUserAgent)
      ..addJavaScriptChannel(
        'YtmAudioBridge',
        onMessageReceived: _onBridgeMessage,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) => _injectIfActive(),
          onPageFinished: (_) => _injectIfActive(),
        ),
      );
  }

  late final WebViewController _controller;

  /// Exposed so the root app widget mounts a 1x1 hidden WebViewWidget,
  /// ensuring iOS WKWebView stays active in the view hierarchy.
  WebViewController get controller => _controller;

  Future<void> _queue = Future<void>.value();
  Completer<AudioStreamInfo>? _activeCompleter;
  String? _activeVideoId;
  bool _activeRequireIos = true;
  AudioQuality _activeQuality = AudioQuality.highest;
  Timer? _pollTimer;
  Timer? _timeoutTimer;
  bool _disposed = false;

  @override
  Future<AudioStreamInfo> extractAudioStream(
    String videoId, {
    required bool requireIosCompatibleCodec,
    AudioQuality quality = AudioQuality.highest,
  }) {
    final next = _queue.then(
      (_) => _extractSerial(
        videoId,
        requireIosCompatibleCodec: requireIosCompatibleCodec,
        quality: quality,
      ),
    );
    _queue = next.then<void>((_) {}, onError: (_) {});
    return next;
  }

  Future<AudioStreamInfo> _extractSerial(
    String videoId, {
    required bool requireIosCompatibleCodec,
    required AudioQuality quality,
  }) async {
    if (_disposed) {
      throw StateError('YouTubeWebViewExtractor has been disposed');
    }

    _cleanupTimers();
    final completer = Completer<AudioStreamInfo>();
    _activeCompleter = completer;
    _activeVideoId = videoId;
    _activeRequireIos = requireIosCompatibleCodec;
    _activeQuality = quality;

    _timeoutTimer = Timer(const Duration(seconds: 15), () {
      _failActive(
        StateError('WebView ดึงสตรีมเสียงไม่ทันเวลาสำหรับ $videoId'),
      );
    });

    final watchUrl = Uri.parse(
      'https://m.youtube.com/watch?v=$videoId&bpctr=9999999999&has_verified=1',
    );
    await _controller.loadRequest(watchUrl);

    _pollTimer = Timer.periodic(const Duration(milliseconds: 400), (_) {
      _injectIfActive();
    });

    try {
      return await completer.future;
    } finally {
      _cleanupTimers();
      _activeCompleter = null;
      _activeVideoId = null;
      // Unload the watch page immediately so the hidden WebView never keeps
      // media or background timers alive.
      unawaited(
        _controller
            .loadRequest(Uri.parse('about:blank'))
            .catchError((_) {}),
      );
    }
  }

  void _injectIfActive() {
    final videoId = _activeVideoId;
    final completer = _activeCompleter;
    if (_disposed || videoId == null || completer == null || completer.isCompleted) {
      return;
    }
    final js = _buildExtractorJs(
      videoId: videoId,
      requireIosCompatibleCodec: _activeRequireIos,
      targetBitrateKbps: _targetBitrateKbps(_activeQuality),
    );
    unawaited(_controller.runJavaScript(js).catchError((_) {}));
  }

  void _onBridgeMessage(JavaScriptMessage message) {
    final completer = _activeCompleter;
    if (completer == null || completer.isCompleted) return;

    try {
      final decoded = jsonDecode(message.message);
      if (decoded is! Map<String, dynamic>) return;

      final expectedId = _activeVideoId;
      final msgVideoId = decoded['videoId'] as String?;
      if (expectedId != null &&
          msgVideoId != null &&
          msgVideoId.isNotEmpty &&
          msgVideoId != expectedId) {
        return;
      }

      final type = decoded['type'] as String?;
      if (type == 'login_required') {
        final reason = (decoded['reason'] as String?) ??
            'Sign in to confirm you are not a bot';
        _failActive(
          YouTubeLoginRequiredException(
            'YouTube ขอให้ล็อกอินเพื่อยืนยันตัวตน ($reason) — แตะปุ่ม "ล็อกอิน YouTube" ด้านล่าง',
          ),
        );
        return;
      }

      if (type == 'unplayable') {
        final reason = (decoded['reason'] as String?) ?? 'Video unplayable';
        _failActive(StateError('WebView: $reason'));
        return;
      }

      if (type == 'stream') {
        final rawUrl = decoded['url'] as String?;
        if (rawUrl == null || rawUrl.isEmpty) return;
        final uri = Uri.tryParse(rawUrl);
        if (uri == null || !uri.hasScheme) return;

        final isHls = decoded['isHls'] == true ||
            rawUrl.contains('.m3u8') ||
            rawUrl.contains('manifest.googlevideo.com');
        final container =
            (decoded['container'] as String?) ?? (isHls ? 'm3u8' : 'mp4');
        final codec =
            (decoded['codec'] as String?) ?? (isHls ? 'hls-aac' : 'mp4a.40.2');
        final bitrate = (decoded['bitrateKbps'] as num?)?.round();
        final ua = (decoded['ua'] as String?) ?? kMobileSafariUserAgent;

        // Native iOS AVPlayer streams Apple HLS (.m3u8) directly without custom
        // headers; direct googlevideo.com audio URLs carry Safari User-Agent.
        final headers = isHls
            ? const <String, String>{}
            : <String, String>{
                'User-Agent': ua,
                'Origin': 'https://m.youtube.com',
                'Referer': 'https://m.youtube.com/',
              };

        completer.complete(
          AudioStreamInfo(
            url: uri,
            container: container,
            codec: codec,
            bitrateKbps: bitrate,
            headers: headers,
          ),
        );
      }
    } catch (_) {
      // Ignore malformed bridge payloads and let polling continue until timeout.
    }
  }

  void _failActive(Object error) {
    final completer = _activeCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(error);
    }
  }

  void _cleanupTimers() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _timeoutTimer?.cancel();
    _timeoutTimer = null;
  }

  int _targetBitrateKbps(AudioQuality quality) => switch (quality) {
        AudioQuality.highest => 9999,
        AudioQuality.high => 160,
        AudioQuality.normal => 128,
        AudioQuality.low => 64,
      };

  String _buildExtractorJs({
    required String videoId,
    required bool requireIosCompatibleCodec,
    required int targetBitrateKbps,
  }) {
    final encodedId = jsonEncode(videoId);
    final preferMp4 = requireIosCompatibleCodec ? 'true' : 'false';
    return '''
(function() {
  var targetId = $encodedId;
  var preferMp4 = $preferMp4;
  var targetKbps = $targetBitrateKbps;

  function post(payload) {
    try {
      if (window.YtmAudioBridge && window.YtmAudioBridge.postMessage) {
        window.YtmAudioBridge.postMessage(JSON.stringify(payload));
      }
    } catch (_) {}
  }

  function silenceMedia() {
    try {
      var els = document.querySelectorAll('video, audio');
      for (var i = 0; i < els.length; i++) {
        els[i].muted = true;
        els[i].volume = 0;
        if (!els[i].paused) {
          els[i].pause();
        }
      }
    } catch (_) {}
  }

  function pickAudioFromStreamingData(sd) {
    if (!sd) return null;
    var adaptive = Array.isArray(sd.adaptiveFormats) ? sd.adaptiveFormats : [];
    var audioList = [];
    for (var i = 0; i < adaptive.length; i++) {
      var f = adaptive[i];
      if (!f || !f.url || !f.mimeType) continue;
      if (f.mimeType.indexOf('audio/') !== 0) continue;
      var isMp4 = f.mimeType.indexOf('audio/mp4') === 0 || f.mimeType.indexOf('mp4a') !== -1;
      audioList.push({
        url: f.url,
        mimeType: f.mimeType,
        isMp4: isMp4,
        kbps: Math.round((f.averageBitrate || f.bitrate || 128000) / 1000)
      });
    }

    var pool = preferMp4
      ? audioList.filter(function(a) { return a.isMp4; })
      : audioList;
    if (pool.length === 0) pool = audioList;

    if (pool.length > 0) {
      pool.sort(function(a, b) { return a.kbps - b.kbps; });
      var chosen = pool[pool.length - 1];
      if (targetKbps < 9999) {
        var best = pool[0];
        var bestDiff = Math.abs(best.kbps - targetKbps);
        for (var j = 1; j < pool.length; j++) {
          var d = Math.abs(pool[j].kbps - targetKbps);
          if (d < bestDiff) {
            best = pool[j];
            bestDiff = d;
          }
        }
        chosen = best;
      }
      return {
        type: 'stream',
        videoId: targetId,
        url: chosen.url,
        container: chosen.isMp4 ? 'mp4' : 'webm',
        codec: chosen.isMp4 ? 'mp4a.40.2' : 'opus',
        bitrateKbps: chosen.kbps,
        isHls: false,
        ua: navigator.userAgent
      };
    }

    if (typeof sd.hlsManifestUrl === 'string' && sd.hlsManifestUrl.indexOf('http') === 0) {
      return {
        type: 'stream',
        videoId: targetId,
        url: sd.hlsManifestUrl,
        container: 'm3u8',
        codec: 'hls-aac',
        bitrateKbps: 128,
        isHls: true,
        ua: navigator.userAgent
      };
    }

    var formats = Array.isArray(sd.formats) ? sd.formats : [];
    for (var k = 0; k < formats.length; k++) {
      var pf = formats[k];
      if (pf && pf.url && pf.mimeType && pf.mimeType.indexOf('mp4') !== -1) {
        return {
          type: 'stream',
          videoId: targetId,
          url: pf.url,
          container: 'mp4',
          codec: 'mp4a.40.2',
          bitrateKbps: 128,
          isHls: false,
          ua: navigator.userAgent
        };
      }
    }
    return null;
  }

  function inspectPlayerResponse(pr) {
    if (!pr || typeof pr !== 'object') return false;
    var vid = pr.videoDetails && pr.videoDetails.videoId;
    if (vid && vid !== targetId) return false;

    var status = pr.playabilityStatus && pr.playabilityStatus.status;
    var reason = (pr.playabilityStatus && pr.playabilityStatus.reason) || '';
    if (status === 'LOGIN_REQUIRED' ||
        reason.toLowerCase().indexOf('not a bot') !== -1 ||
        reason.toLowerCase().indexOf('sign in') !== -1) {
      post({ type: 'login_required', videoId: targetId, reason: reason || status });
      return true;
    }

    var picked = pickAudioFromStreamingData(pr.streamingData);
    if (picked) {
      silenceMedia();
      post(picked);
      return true;
    }
    return false;
  }

  if (!window.__ytmNetworkHooked) {
    window.__ytmNetworkHooked = true;
    var origFetch = window.fetch;
    if (typeof origFetch === 'function') {
      window.fetch = function() {
        var reqUrl = '';
        try {
          reqUrl = typeof arguments[0] === 'string' ? arguments[0] : (arguments[0] && arguments[0].url) || '';
        } catch (_) {}
        if (reqUrl.indexOf('manifest.googlevideo.com') !== -1 || reqUrl.indexOf('.m3u8') !== -1) {
          post({ type: 'stream', videoId: targetId, url: reqUrl, container: 'm3u8', codec: 'hls-aac', bitrateKbps: 128, isHls: true, ua: navigator.userAgent });
        } else if (reqUrl.indexOf('googlevideo.com/videoplayback') !== -1 && (reqUrl.indexOf('mime=audio%2Fmp4') !== -1 || reqUrl.indexOf('mime=audio/mp4') !== -1)) {
          post({ type: 'stream', videoId: targetId, url: reqUrl, container: 'mp4', codec: 'mp4a.40.2', bitrateKbps: 128, isHls: false, ua: navigator.userAgent });
        }
        var p = origFetch.apply(this, arguments);
        if (reqUrl.indexOf('/youtubei/v1/player') !== -1 && p && typeof p.then === 'function') {
          p.then(function(resp) {
            try { resp.clone().json().then(inspectPlayerResponse).catch(function(){}); } catch (_) {}
          }).catch(function(){});
        }
        return p;
      };
    }
  }

  silenceMedia();

  if (window.ytInitialPlayerResponse && inspectPlayerResponse(window.ytInitialPlayerResponse)) {
    return;
  }

  try {
    var mp = document.getElementById('movie_player');
    if (mp && typeof mp.getPlayerResponse === 'function') {
      var pr = mp.getPlayerResponse();
      if (inspectPlayerResponse(pr)) return;
    }
  } catch (_) {}

  try {
    var vids = document.querySelectorAll('video');
    for (var m = 0; m < vids.length; m++) {
      var src = vids[m].currentSrc || vids[m].src || '';
      if (src.indexOf('http') === 0 && (src.indexOf('googlevideo.com') !== -1 || src.indexOf('.m3u8') !== -1)) {
        silenceMedia();
        post({
          type: 'stream',
          videoId: targetId,
          url: src,
          container: src.indexOf('.m3u8') !== -1 ? 'm3u8' : 'mp4',
          codec: src.indexOf('.m3u8') !== -1 ? 'hls-aac' : 'mp4a.40.2',
          bitrateKbps: 128,
          isHls: src.indexOf('.m3u8') !== -1,
          ua: navigator.userAgent
        });
        return;
      }
    }
  } catch (_) {}
})();
''';
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _cleanupTimers();
    _failActive(StateError('YouTubeWebViewExtractor disposed'));
  }
}
