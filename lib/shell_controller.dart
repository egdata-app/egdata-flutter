import 'package:flutter/foundation.dart';

import 'models/app_page.dart';

class ShellController extends ChangeNotifier {
  AppPage _currentPage = AppPage.dashboard;
  String _currentVersion = '';
  void Function(AppPage page)? _onPageSelectedFromOverlay;

  AppPage get currentPage => _currentPage;
  String get currentVersion => _currentVersion;

  void updateFromShell({
    AppPage? currentPage,
    String? currentVersion,
    void Function(AppPage)? onPageSelectedFromOverlay,
  }) {
    bool changed = false;
    if (currentPage != null && currentPage != _currentPage) {
      _currentPage = currentPage;
      changed = true;
    }
    if (currentVersion != null && currentVersion != _currentVersion) {
      _currentVersion = currentVersion;
      changed = true;
    }
    if (onPageSelectedFromOverlay != null) {
      _onPageSelectedFromOverlay = onPageSelectedFromOverlay;
    }
    if (changed) notifyListeners();
  }

  void selectPage(AppPage page) {
    if (_currentPage == page) return;
    _currentPage = page;
    _onPageSelectedFromOverlay?.call(page);
    notifyListeners();
  }
}
