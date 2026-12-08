import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:qingzhou_campus/pages/root_shell_page.dart';
import 'package:qingzhou_campus/providers/app_state_provider.dart';
import 'package:qingzhou_campus/providers/chaoxing_provider.dart';
import 'package:qingzhou_campus/providers/parcel_provider.dart';
import 'package:qingzhou_campus/providers/schedule_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ));
  } catch (_) {}

  final appState = AppStateProvider();
  final scheduleProvider = ScheduleProvider();
  final chaoxingProvider = ChaoxingProvider();
  final parcelProvider = ParcelProvider();

  // 核心设置与课表在进入首屏前安全加载（任何异常内部兜底，绝不阻塞 runApp）
  await Future.wait([
    appState.init(),
    scheduleProvider.init(),
  ]);
  // 学习通与快递态异步初始化，不拖慢冷启动
  chaoxingProvider.init();
  parcelProvider.init();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: appState),
        ChangeNotifierProvider.value(value: scheduleProvider),
        ChangeNotifierProvider.value(value: chaoxingProvider),
        ChangeNotifierProvider.value(value: parcelProvider),
      ],
      child: const CampusApp(),
    ),
  );
}

class CampusApp extends StatelessWidget {
  const CampusApp({super.key});

  @override
  Widget build(BuildContext context) {
    final themeMode = context.watch<AppStateProvider>().themeMode;
    const seed = Color(0xFF2563EB);

    return MaterialApp(
      title: '轻舟校园',
      debugShowCheckedModeBanner: false,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('zh', 'CN')],
      themeMode: themeMode,
      theme: ThemeData(
        colorSchemeSeed: seed,
        brightness: Brightness.light,
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorSchemeSeed: seed,
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: const RootShellPage(),
    );
  }
}
