import 'package:flutter/material.dart';
import 'package:giftkey/presentation/screens/advisor_screen.dart';
import 'package:giftkey/presentation/screens/discover_screen.dart';
import 'package:giftkey/presentation/screens/home_screen.dart';
import 'package:giftkey/presentation/screens/profile_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  int _index = 0;
  static const _pages = [
    HomeScreen(),
    AdvisorScreen(),
    DiscoverScreen(),
    ProfileScreen(),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(bottom: false, child: _pages[_index]),
    bottomNavigationBar: NavigationBar(
      selectedIndex: _index,
      onDestinationSelected: (index) => setState(() => _index = index),
      destinations: const [
        NavigationDestination(icon: Icon(LucideIcons.home), label: '首页'),
        NavigationDestination(
          icon: Icon(LucideIcons.messageCircle),
          label: '\u987e\u95ee',
        ),
        NavigationDestination(icon: Icon(LucideIcons.compass), label: '发现'),
        NavigationDestination(icon: Icon(LucideIcons.userRound), label: '个人'),
      ],
    ),
  );
}
