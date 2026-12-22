import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../data/datasources/youtube_webview_extractor.dart';

/// Full-screen in-app YouTube sign-in WebView.
/// Shares the exact same WKWebsiteDataStore / CookieManager as
/// [YouTubeWebViewExtractor], so signing in once resolves YouTube's
/// "Sign in to confirm you're not a bot" check for audio playback.
class YouTubeLoginPage extends StatefulWidget {
  const YouTubeLoginPage({super.key});

  @override
  State<YouTubeLoginPage> createState() => _YouTubeLoginPageState();
}

class _YouTubeLoginPageState extends State<YouTubeLoginPage> {
  late final WebViewController _controller;
  bool _loading = true;
  bool _signedInDetected = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(kMobileSafariUserAgent)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) setState(() => _loading = true);
          },
          onPageFinished: (url) {
            if (!mounted) return;
            final landedOnYouTube = url.startsWith('https://m.youtube.com') ||
                url.startsWith('https://www.youtube.com');
            setState(() {
              _loading = false;
              if (landedOnYouTube) _signedInDetected = true;
            });
          },
        ),
      )
      ..loadRequest(
        Uri.parse(
          'https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fm.youtube.com%2F',
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ล็อกอิน YouTube'),
        actions: <Widget>[
          TextButton.icon(
            onPressed: () => Navigator.of(context).pop(true),
            icon: Icon(
              Icons.check_circle_rounded,
              color: _signedInDetected
                  ? const Color(0xFF34D399)
                  : Colors.white70,
            ),
            label: Text(
              'เสร็จแล้ว',
              style: TextStyle(
                color: _signedInDetected
                    ? const Color(0xFF34D399)
                    : Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Container(
            width: double.infinity,
            color: _signedInDetected
                ? const Color(0xFF064E3B)
                : const Color(0xFF1F2937),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Text(
              _signedInDetected
                  ? 'เข้าหน้า YouTube แล้ว — กด "เสร็จแล้ว" มุมขวาบนเพื่อกลับไปเล่นเพลงได้เลย'
                  : 'ล็อกอินบัญชี Google/YouTube 1 ครั้งเพื่อผ่านการตรวจบอท (แนะนำใช้บัญชีรองได้)',
              style: const TextStyle(fontSize: 12, color: Colors.white),
            ),
          ),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          Expanded(child: WebViewWidget(controller: _controller)),
        ],
      ),
    );
  }
}
