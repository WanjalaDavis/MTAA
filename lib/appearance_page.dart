import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'main.dart';

class AppearancePage extends StatefulWidget {
  const AppearancePage({super.key});

  @override
  State<AppearancePage> createState() => _AppearancePageState();
}

class _AppearancePageState extends State<AppearancePage> {
  int selectedIcon = 0;
  bool loading = true, changingIcon = false;

  static const iconNames = ['Classic', 'Bubble', 'Minimal'];
  static const iconGlyphs = [
    Icons.forum_rounded,
    Icons.chat_bubble_rounded,
    Icons.bubble_chart_rounded,
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      selectedIcon = (prefs.getInt('mtaa_app_icon') ?? 0).clamp(0, 2);
      loading = false;
    });
    mtaaLightTheme.value = prefs.getBool('mtaa_light_theme') ?? false;
  }

  Future<void> _chooseTheme(bool light) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('mtaa_light_theme', light);
    mtaaLightTheme.value = light;
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(light ? 'Light theme applied' : 'Dark theme applied'),
        ),
      );
  }

  Future<void> _chooseIcon(int index) async {
    if (changingIcon || index == selectedIcon) return;
    setState(() => changingIcon = true);
    try {
      await native.invokeMethod('setAppIcon', {'icon': index});
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('mtaa_app_icon', index);
      if (mounted) {
        setState(() => selectedIcon = index);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${iconNames[index]} app icon selected')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not change app icon: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => changingIcon = false);
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: mtaaLightTheme,
    builder: (context, lightMode, child) => Scaffold(
      backgroundColor: canvas,
      appBar: AppBar(
        title: Text(
          'Appearance',
          style: TextStyle(fontWeight: FontWeight.w800, color: ink),
        ),
        backgroundColor: canvas,
        foregroundColor: ink,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 30),
        children: [
          Text(
            'APP THEME',
            style: TextStyle(
              color: mutedInk,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            'Choose between the original dark appearance and a clean light appearance.',
            style: TextStyle(color: ink, fontSize: 14),
          ),
          const SizedBox(height: 14),
          for (final option in [false, true])
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => _chooseTheme(option),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: panel,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: lightMode == option
                          ? purple
                          : (isMtaaLight
                                ? const Color(0xFFDCE4E8)
                                : const Color(0xFF26343B)),
                      width: lightMode == option ? 2 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 54,
                        height: 48,
                        decoration: BoxDecoration(
                          color: option
                              ? const Color(0xFFF4F7F8)
                              : const Color(0xFF0B141A),
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: option
                                ? const Color(0xFFDCE4E8)
                                : const Color(0xFF26343B),
                          ),
                        ),
                        child: Icon(
                          option
                              ? Icons.light_mode_rounded
                              : Icons.dark_mode_rounded,
                          color: purple,
                          size: 25,
                        ),
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              option ? 'Light theme' : 'Dark theme',
                              style: TextStyle(
                                color: ink,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              option
                                  ? 'Bright surfaces with dark, readable text'
                                  : 'The original MTAA dark appearance',
                              style: TextStyle(color: mutedInk, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                      if (lightMode == option)
                        Icon(Icons.check_circle_rounded, color: purple),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: 22),
          Text(
            'APP ICON',
            style: TextStyle(
              color: mutedInk,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            'Choose how MTAA appears on your phone home screen.',
            style: TextStyle(color: ink, fontSize: 14),
          ),
          const SizedBox(height: 14),
          if (loading)
            const Center(child: CircularProgressIndicator())
          else
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: List.generate(
                iconNames.length,
                (i) => InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: changingIcon ? null : () => _chooseIcon(i),
                  child: Container(
                    width: 102,
                    padding: const EdgeInsets.symmetric(
                      vertical: 15,
                      horizontal: 8,
                    ),
                    decoration: BoxDecoration(
                      color: panel,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: selectedIcon == i
                            ? purple
                            : (isMtaaLight
                                  ? const Color(0xFFDCE4E8)
                                  : const Color(0xFF26343B)),
                        width: selectedIcon == i ? 2 : 1,
                      ),
                    ),
                    child: Column(
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: [
                              const Color(0xFF123B32),
                              const Color(0xFF163D68),
                              const Color(0xFF452D63),
                            ][i],
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Icon(
                            iconGlyphs[i],
                            color: Colors.white,
                            size: 29,
                          ),
                        ),
                        const SizedBox(height: 9),
                        Text(
                          iconNames[i],
                          style: TextStyle(
                            color: ink,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                        if (selectedIcon == i)
                          Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: Icon(
                              Icons.check_circle,
                              color: purple,
                              size: 16,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 18),
          Text(
            'More app icons will be added over time. Premium icon designs may be introduced later.',
            style: TextStyle(color: mutedInk, fontSize: 12, height: 1.5),
          ),
        ],
      ),
    ),
  );
}
