import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app_providers.dart';
import 'app/router.dart';
import 'app/theme.dart';
import 'core/config/app_config.dart';
import 'features/drafts/draft_sync_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final config = _readConfig();
  if (config == null) {
    runApp(const ConfigErrorApp());
    return;
  }
  runApp(
    ProviderScope(
      overrides: [appConfigProvider.overrideWithValue(config)],
      child: const LoveDayApp(),
    ),
  );
}

AppConfig? _readConfig() {
  try {
    return AppConfig.fromEnvironment();
  } on AppConfigException {
    return null;
  }
}

class LoveDayApp extends ConsumerWidget {
  const LoveDayApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.read(draftSyncControllerProvider);
    return MaterialApp.router(
      title: '恋爱日记',
      debugShowCheckedModeBanner: false,
      theme: LoveDayTheme.light,
      routerConfig: ref.watch(routerProvider),
    );
  }
}

class ConfigErrorApp extends StatelessWidget {
  const ConfigErrorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '恋爱日记',
      debugShowCheckedModeBanner: false,
      theme: LoveDayTheme.light,
      home: const Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('服务地址配置缺失，无法启动应用', textAlign: TextAlign.center),
            ),
          ),
        ),
      ),
    );
  }
}
