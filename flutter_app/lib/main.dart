import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'data/app_database.dart';
import 'data/app_state.dart';
import 'theme/app_theme.dart';
import 'ui/app_shell.dart';
import 'ui/screens/activation_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await AppDatabase.open();
  final appState = AppState(db: db);
  await appState.initialize();
  runApp(KhairAlShamApp(appState: appState));
}

class KhairAlShamApp extends StatelessWidget {
  const KhairAlShamApp({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<AppState>.value(
      value: appState,
      child: Consumer<AppState>(
        builder: (context, state, _) {
          return MaterialApp(
            title: 'خير الشام',
            debugShowCheckedModeBanner: false,
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar')],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: state.themeMode,
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: state.isLicensed ? const AppShell() : const ActivationScreen(),
            ),
          );
        },
      ),
    );
  }
}
