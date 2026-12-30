/// The four tabs.
library;

import 'package:material_ui/material_ui.dart';

import '../widgets/kit.dart';
import 'accounts.dart';
import 'analysis.dart';
import 'features.dart';
import 'home.dart';

/// Bumped when a flow ends on the home tab.
final homeRequests = ValueNotifier<int>(0);

class RootScreen extends StatefulWidget {
  const RootScreen({super.key});

  @override
  State<RootScreen> createState() => _RootScreenState();
}

class _RootScreenState extends State<RootScreen> {
  var _tab = 0;
  final _built = <int>{0};

  void _goHome() => setState(() => _tab = 0);

  @override
  void initState() {
    super.initState();
    homeRequests.addListener(_goHome);
  }

  @override
  void dispose() {
    homeRequests.removeListener(_goHome);
    super.dispose();
  }

  static const _pages = [HomeScreen(), AnalysisScreen(), AccountsScreen(), FeaturesScreen()];

  @override
  Widget build(BuildContext context) {
    final theme = context.smb;
    final tabs = [(T('首頁'), 'fa-house'), (T('分析'), 'fa-chart-pie'), (T('資產'), 'fa-wallet'), (T('功能'), 'fa-grip')];
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          // A tab is built when first opened and then keeps its place.
          for (var i = 0; i < _pages.length; i++) _built.contains(i) ? _pages[i] : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() {
          _tab = i;
          _built.add(i);
        }),
        destinations: [
          for (final (title, icon) in tabs)
            NavigationDestination(
              label: title,
              icon: Fa(icon, size: 20, color: theme.muted),
              selectedIcon: Fa(icon, size: 20, color: theme.primary),
            ),
        ],
      ),
    );
  }
}
