import 'package:flutter/material.dart';

const _background = Color(0xFF0A0E10);
const _surface = Color(0xFF12191B);
const _raised = Color(0xFF1A2325);
const _line = Color(0xFF293436);
const _lime = Color(0xFFC5F36B);
const _muted = Color(0xFF8B999A);

void main() {
  runApp(const KadranApp());
}

class KadranApp extends StatelessWidget {
  const KadranApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kadran',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: _background,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _lime,
          brightness: Brightness.dark,
          surface: _background,
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: _background,
          indicatorColor: const Color(0xFF26321B),
          labelTextStyle: WidgetStateProperty.resolveWith(
            (states) => TextStyle(
              color: states.contains(WidgetState.selected) ? _lime : _muted,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.1,
            ),
          ),
        ),
      ),
      home: const KadranHome(),
    );
  }
}

class KadranHome extends StatefulWidget {
  const KadranHome({super.key});

  @override
  State<KadranHome> createState() => _KadranHomeState();
}

class _KadranHomeState extends State<KadranHome> {
  int _selectedTab = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      const _SurfacePage(),
      const _DevicesPage(),
      const _SettingsPage(),
    ];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: KeyedSubtree(
            key: ValueKey(_selectedTab),
            child: pages[_selectedTab],
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedTab,
        onDestinationSelected: (index) => setState(() => _selectedTab = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.tune_rounded),
            label: 'SURFACE',
          ),
          NavigationDestination(
            icon: Icon(Icons.radar_rounded),
            label: 'DEVICES',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_rounded),
            label: 'SETTINGS',
          ),
        ],
      ),
    );
  }
}

class _SurfacePage extends StatelessWidget {
  const _SurfacePage();

  @override
  Widget build(BuildContext context) {
    return _PageFrame(
      kicker: 'PIXEL STEREO  ·  LIVE CONTROL',
      title: 'Kadran',
      trailing: const _StatusPill(),
      child: Expanded(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 36),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 94,
                    height: 94,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: _line),
                      color: _surface,
                    ),
                    child: const Icon(
                      Icons.graphic_eq_rounded,
                      size: 38,
                      color: _lime,
                    ),
                  ),
                  const SizedBox(height: 28),
                  const Text(
                    'Your rig.\nAt a touch.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 36,
                      height: 1.05,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -1.5,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Build a pocket control surface for the gear you already own.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: _muted, fontSize: 14, height: 1.5),
                  ),
                  const SizedBox(height: 28),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: _surface,
                      border: Border.all(color: _line),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.wifi_tethering_rounded, color: _lime),
                        SizedBox(width: 13),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Nothing connected yet',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'Your control surface will appear here.',
                                style: TextStyle(color: _muted, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, color: _muted),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Connect an OSCQuery device to get started',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _muted,
                      fontSize: 11,
                      letterSpacing: .2,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DevicesPage extends StatelessWidget {
  const _DevicesPage();

  @override
  Widget build(BuildContext context) {
    return _PageFrame(
      kicker: 'YOUR LOCAL NETWORK',
      title: 'Devices',
      child: const Expanded(
        child: Center(
          child: Text(
            'Device discovery comes next.',
            style: TextStyle(color: _muted, fontSize: 14),
          ),
        ),
      ),
    );
  }
}

class _SettingsPage extends StatelessWidget {
  const _SettingsPage();

  @override
  Widget build(BuildContext context) {
    return _PageFrame(
      kicker: 'PREFERENCES',
      title: 'Settings',
      child: const Expanded(
        child: Center(
          child: Text(
            'Kadran Mobile  ·  Early access',
            style: TextStyle(color: _muted, fontSize: 13),
          ),
        ),
      ),
    );
  }
}

class _PageFrame extends StatelessWidget {
  const _PageFrame({
    required this.kicker,
    required this.title,
    required this.child,
    this.trailing,
  });

  final String kicker;
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = constraints.maxWidth > 560
            ? (constraints.maxWidth - 520) / 2
            : 22.0;
        return Padding(
          padding: EdgeInsets.fromLTRB(horizontal, 24, horizontal, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          kicker,
                          style: const TextStyle(
                            color: _lime,
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.7,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 32,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (trailing != null) trailing!,
                ],
              ),
              const SizedBox(height: 24),
              child,
            ],
          ),
        );
      },
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: _surface,
        border: Border.all(color: _line),
        borderRadius: BorderRadius.circular(30),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 7, color: _muted),
          SizedBox(width: 7),
          Text(
            'OFFLINE',
            style: TextStyle(
              color: _muted,
              fontSize: 9,
              fontWeight: FontWeight.w800,
              letterSpacing: 1,
            ),
          ),
        ],
      ),
    );
  }
}
