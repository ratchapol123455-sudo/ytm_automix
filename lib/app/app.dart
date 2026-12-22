import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../features/history/presentation/pages/home_page.dart';
import '../features/library/presentation/pages/library_page.dart';
import '../features/playback/presentation/pages/player_page.dart';
import '../features/playback/presentation/pages/search_page.dart';
import '../features/settings/presentation/pages/settings_page.dart';
import 'di/providers.dart';
import 'theme/dark_theme.dart';

class YtmAutoMixApp extends ConsumerStatefulWidget {
  const YtmAutoMixApp({super.key});

  @override
  ConsumerState<YtmAutoMixApp> createState() => _YtmAutoMixAppState();
}

class _YtmAutoMixAppState extends ConsumerState<YtmAutoMixApp> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final webViewExtractor = ref.watch(webViewAudioExtractorProvider);
    final pages = <Widget>[
      HomePage(
        onTrackStarted: () => setState(() => _tabIndex = 1),
        onOpenSearch: () => setState(() => _tabIndex = 2),
      ),
      const PlayerPage(),
      SearchPage(onTrackStarted: () => setState(() => _tabIndex = 1)),
      LibraryPage(onTrackStarted: () => setState(() => _tabIndex = 1)),
      const SettingsPage(),
    ];

    return MaterialApp(
      title: 'YTM AutoMix',
      debugShowCheckedModeBanner: false,
      theme: buildMinimalDarkTheme(),
      home: Stack(
        children: <Widget>[
          Scaffold(
            appBar: AppBar(title: const Text('YTM AutoMix')),
            body: IndexedStack(index: _tabIndex, children: pages),
            bottomNavigationBar: NavigationBar(
              selectedIndex: _tabIndex,
              onDestinationSelected: (i) => setState(() => _tabIndex = i),
              destinations: const <NavigationDestination>[
                NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home_rounded),
                  label: 'Home',
                ),
                NavigationDestination(
                  icon: Icon(Icons.play_circle_outline),
                  selectedIcon: Icon(Icons.play_circle_filled),
                  label: 'Player',
                ),
                NavigationDestination(
                  icon: Icon(Icons.search_rounded),
                  label: 'Search',
                ),
                NavigationDestination(
                  icon: Icon(Icons.library_music_outlined),
                  selectedIcon: Icon(Icons.library_music_rounded),
                  label: 'Library',
                ),
                NavigationDestination(
                  icon: Icon(Icons.tune_rounded),
                  label: 'Settings',
                ),
              ],
            ),
          ),
          if (webViewExtractor != null)
            Positioned(
              left: 0,
              top: 0,
              width: 1,
              height: 1,
              child: IgnorePointer(
                child: Opacity(
                  opacity: 0.01,
                  child: WebViewWidget(controller: webViewExtractor.controller),
                ),
              ),
            ),
        ],
      ),
    );
  }
}