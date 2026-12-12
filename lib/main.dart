import 'package:flutter/material.dart';
import 'screens/home_screen.dart';
import 'screens/splash_screen.dart';
import 'services/player_experience_service.dart';
import 'services/profile_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    GameHubApp(
      profileService: ProfileService(),
      experienceService: PlayerExperienceService(),
    ),
  );
}

class GameHubApp extends StatefulWidget {
  const GameHubApp({
    super.key,
    required this.profileService,
    this.experienceService,
  });
  final ProfileService profileService;
  final PlayerExperienceService? experienceService;

  @override
  State<GameHubApp> createState() => _GameHubAppState();
}

class _GameHubAppState extends State<GameHubApp> {
  late final PlayerExperienceService _experienceService =
      widget.experienceService ?? PlayerExperienceService();
  late Future<void> _profileReady;

  @override
  void initState() {
    super.initState();
    _profileReady = _loadServices();
  }

  void _retryProfileLoad() {
    setState(() => _profileReady = _loadServices());
  }

  Future<void> _loadServices() async {
    await Future.wait<void>([
      widget.profileService.load(),
      _experienceService.load(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    const gold = Color(0xFFFFC83D);
    return AnimatedBuilder(
      animation: _experienceService,
      builder: (context, _) {
        final settings = _experienceService.settings;
        final isDark = settings.themeMode == 'dark';
        final brightness = isDark ? Brightness.dark : Brightness.light;
        final scheme = ColorScheme.fromSeed(
          seedColor: Color(settings.accentColor),
          brightness: brightness,
        ).copyWith(
          secondary: gold,
          surface: isDark ? const Color(0xFF1B1922) : const Color(0xFFF4F0F7),
          onSecondary: const Color(0xFF17131D),
        );
        final theme = ThemeData(
          useMaterial3: true,
          brightness: brightness,
          colorScheme: scheme,
          scaffoldBackgroundColor:
              isDark ? const Color(0xFF0D0B12) : const Color(0xFFF7F4FA),
          appBarTheme: AppBarTheme(
            backgroundColor:
                isDark ? const Color(0xFF0D0B12) : const Color(0xFFF7F4FA),
            foregroundColor: isDark ? Colors.white : const Color(0xFF211A2B),
            centerTitle: false,
          ),
          cardTheme: CardThemeData(
            color: scheme.surface,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              backgroundColor: Color(settings.accentColor),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
            ),
          ),
        );
        return MaterialApp(
          title: 'GameHub by Komic',
          debugShowCheckedModeBanner: false,
          theme: theme,
          builder: (context, child) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              data: media.copyWith(
                disableAnimations:
                    media.disableAnimations || !settings.animations,
              ),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: FutureBuilder<void>(
            future: _profileReady,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return _StartupErrorScreen(
                  error: snapshot.error!,
                  onRetry: _retryProfileLoad,
                );
              }
              if (snapshot.connectionState != ConnectionState.done) {
                return const SplashScreen();
              }
              return HomeScreen(
                profileService: widget.profileService,
                experienceService: _experienceService,
              );
            },
          ),
        );
      },
    );
  }
}

class _StartupErrorScreen extends StatelessWidget {
  const _StartupErrorScreen({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline,
                color: Color(0xFFFFC83D),
                size: 44,
              ),
              const SizedBox(height: 16),
              const Text(
                'GameHub could not finish starting.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                '$error',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 20),
              FilledButton(onPressed: onRetry, child: const Text('Try again')),
            ],
          ),
        ),
      ),
    ),
  );
}
