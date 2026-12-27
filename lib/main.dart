import 'package:material_ui/material_ui.dart';

import 'screens/home_shell.dart';
import 'screens/onboarding_screen.dart';
import 'services/cloud_service.dart';
import 'services/subscription_service.dart';
import 'state/family_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SubscriptionService.instance.start();
  final cloud = await CloudService.tryCreate();
  runApp(MyFamilyApp(controller: FamilyController(cloud: cloud)..load()));
}

class MyFamilyApp extends StatelessWidget {
  const MyFamilyApp({super.key, required this.controller});

  final FamilyController controller;

  @override
  Widget build(BuildContext context) {
    const blue = Color(0xFF2B50AA);
    const coral = Color(0xFFE87A5D);
    const border = Color(0xFFE5EAF5);
    final colorScheme =
        ColorScheme.fromSeed(
          seedColor: blue,
          brightness: Brightness.light,
        ).copyWith(
          primary: blue,
          onPrimary: Colors.white,
          secondary: coral,
          onSecondary: Colors.white,
          secondaryContainer: const Color(0xFFFFE3DA),
          onSecondaryContainer: const Color(0xFF6B2A16),
          surface: Colors.white,
          outlineVariant: border,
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
            scaffoldBackgroundColor: const Color(0xFFF4F6FB),
            cardTheme: CardThemeData(
              color: Colors.white,
              elevation: 0,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: border),
              ),
            ),
            appBarTheme: const AppBarTheme(
              backgroundColor: Colors.white,
              foregroundColor: Color(0xFF1B2A55),
              elevation: 0,
              scrolledUnderElevation: 0,
              surfaceTintColor: Colors.transparent,
              shape: Border(bottom: BorderSide(color: border)),
            ),
            navigationBarTheme: NavigationBarThemeData(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              indicatorColor: const Color(0xFFDCE5FA),
              elevation: 0,
              iconTheme: WidgetStateProperty.resolveWith(
                (states) => IconThemeData(
                  color: states.contains(WidgetState.selected)
                      ? blue
                      : const Color(0xFF6B7794),
                ),
              ),
              labelTextStyle: WidgetStateProperty.resolveWith(
                (states) => TextStyle(
                  fontSize: 12,
                  fontWeight: states.contains(WidgetState.selected)
                      ? FontWeight.w700
                      : FontWeight.w500,
                  color: states.contains(WidgetState.selected)
                      ? blue
                      : const Color(0xFF6B7794),
                ),
              ),
            ),
            drawerTheme: const DrawerThemeData(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
            ),
            dialogTheme: const DialogThemeData(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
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
