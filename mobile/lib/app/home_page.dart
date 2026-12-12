import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'online_action.dart';

class HomePage extends ConsumerWidget {
  const HomePage({super.key, required this.navigation});

  final Widget navigation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('首页')),
      bottomNavigationBar: navigation,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            ListTile(
              leading: const Icon(Icons.book_outlined),
              title: const Text('个人本'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/diary'),
            ),
            ListTile(
              leading: const Icon(Icons.auto_stories_outlined),
              title: const Text('日记本'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                if (requireOnlineAction(context, ref)) {
                  context.push('/notebooks');
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('写日记'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/diary/new'),
            ),
            ListTile(
              leading: const Icon(Icons.calendar_month_outlined),
              title: const Text('月历'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/diary/calendar'),
            ),
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: const Text('本地草稿'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/drafts'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('最近删除'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                if (requireOnlineAction(context, ref)) {
                  context.push('/diary/deleted');
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

class MainNavigation extends StatelessWidget {
  const MainNavigation({super.key, required this.selectedIndex});

  final int selectedIndex;

  @override
  Widget build(BuildContext context) {
    return NavigationBar(
      selectedIndex: selectedIndex,
      onDestinationSelected: (index) {
        if (index != selectedIndex) {
          context.go(index == 0 ? '/home' : '/settings');
        }
      },
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home),
          label: '首页',
        ),
        NavigationDestination(
          icon: Icon(Icons.settings_outlined),
          selectedIcon: Icon(Icons.settings),
          label: '设置',
        ),
      ],
    );
  }
}
