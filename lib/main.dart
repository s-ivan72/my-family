import 'package:material_ui/material_ui.dart';

import 'screens/home_shell.dart';
import 'screens/onboarding_screen.dart';
import 'services/cloud_service.dart';
import 'state/family_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final cloud = await CloudService.tryCreate();
  runApp(MyFamilyApp(controller: FamilyController(cloud: cloud)..load()));
}

class MyFamilyApp extends StatelessWidget {
  const MyFamilyApp({super.key, required this.controller});

  final FamilyController controller;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF1B7A5A),
      brightness: Brightness.light,
    );

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final textScale = controller.settings.seniorSimpleMode ? 1.25 : 1.0;

        return MaterialApp(
          title: 'Моя семья',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            colorScheme: colorScheme,
            useMaterial3: true,
            scaffoldBackgroundColor: const Color(0xFFF6F9F6),
            cardTheme: CardThemeData(
              elevation: 0.5,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          builder: (context, child) {
            final mediaQuery = MediaQuery.of(context);
            return MediaQuery(
              data: mediaQuery.copyWith(
                textScaler: TextScaler.linear(textScale),
              ),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: !controller.initialized
              ? const Scaffold(body: Center(child: CircularProgressIndicator()))
              : controller.isInFamily
              ? HomeShell(controller: controller)
              : OnboardingScreen(controller: controller),
        );
      },
    );
  }
}
