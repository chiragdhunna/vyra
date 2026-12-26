import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/settings_provider.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../services/ai/backend_ai_service.dart';
import '../../companion/presentation/screens/companion_screen.dart';
import '../../home/presentation/screens/home_screen.dart';
import '../../settings/presentation/screens/settings_screen.dart';
import '../engine/scene_director.dart';
import '../models/character.dart';
import '../person/person_scene.dart';
import '../widgets/live_scene.dart';

/// The app's front door: swipe through the people you can call, each at home.
class LobbyScreen extends ConsumerStatefulWidget {
  const LobbyScreen({super.key});

  @override
  ConsumerState<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends ConsumerState<LobbyScreen> {
  late int _index;
  late final PageController _pages;

  @override
  void initState() {
    super.initState();
    final saved = ref.read(settingsProvider).characterId;
    _index = Character.all.indexOf(Character.byId(saved));
    _pages = PageController(initialPage: _index);
    unawaited(BackendAiService().wake());
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _call() async {
    await ref
        .read(settingsProvider.notifier)
        .setCharacter(Character.all[_index].id);
    if (mounted) _open(const CompanionScreen());
  }

  void _open(Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) => LobbyView(
        controller: _pages,
        index: _index,
        onChanged: (i) => setState(() => _index = i),
        onCall: _call,
        onTools: () => _open(const HomeScreen()),
        onSettings: () => _open(const SettingsScreen()),
        drawn: ref.watch(settingsProvider.select((s) => s.drawnAvatar)),
      );
}

class LobbyView extends StatelessWidget {
  const LobbyView({
    super.key,
    required this.controller,
    required this.index,
    required this.onChanged,
    required this.onCall,
    required this.onTools,
    required this.onSettings,
    this.now,
    this.drawn = false,
  });

  /// Illustrated instead of lifelike.
  final bool drawn;
  final PageController controller;
  final int index;
  final ValueChanged<int> onChanged;
  final VoidCallback onCall, onTools, onSettings;
  final DateTime Function()? now;

  static const _ink = Color(0xFF160F1F);

  @override
  Widget build(BuildContext context) {
    final person = Character.all[index];
    final still = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      backgroundColor: _ink,
      body: Stack(
        children: [
          PageView.builder(
            controller: controller,
            onPageChanged: onChanged,
            itemCount: Character.all.length,
            itemBuilder: (context, i) => drawn
                ? LiveScene(
                    character: Character.all[i],
                    portrait: true,
                    playing: i == index && !still,
                    now: now,
                    input: () => const SceneInput(emotion: 'happy'),
                  )
                : PersonScene(
                    character: Character.all[i],
                    portrait: true,
                    playing: i == index && !still,
                    input: () => const SceneInput(emotion: 'happy'),
                  ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: IgnorePointer(
              child: Container(
                height: 430,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [_ink, Color(0xE6160F1F), Color(0x00160F1F)],
                    stops: [0, 0.5, 1],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 12, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      _corner(Icons.chat_bubble_outline_rounded, 'Chat and tools', onTools),
                      const SizedBox(width: 8),
                      _corner(Icons.settings_outlined, 'Settings', onSettings),
                    ],
                  ),
                  const Spacer(),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    layoutBuilder: (current, previous) => Stack(
                      alignment: Alignment.bottomLeft,
                      children: [...previous, if (current != null) current],
                    ),
                    child: Column(
                      key: ValueKey(person.id),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(person.name,
                            style: AppTextStyles.display
                                .copyWith(fontSize: 52, color: Colors.white)),
                        const SizedBox(height: 4),
                        Text(person.tagline,
                            style: AppTextStyles.body.copyWith(
                                fontSize: 17,
                                color: Colors.white.withValues(alpha: 0.86))),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: SizedBox(
                      width: double.infinity,
                      height: 58,
                      child: FilledButton.icon(
                        onPressed: onCall,
                        style: FilledButton.styleFrom(
                          backgroundColor: person.accent,
                          foregroundColor: _ink,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20)),
                        ),
                        icon: const Icon(Icons.videocam_rounded),
                        label: Text('Call ${person.name}',
                            style: AppTextStyles.button.copyWith(fontSize: 17)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Row(
                      children: [
                        for (var i = 0; i < Character.all.length; i++)
                          Expanded(child: _name(i)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _corner(IconData icon, String label, VoidCallback onTap) =>
      IconButton.filled(
        tooltip: label,
        onPressed: onTap,
        style: IconButton.styleFrom(
            backgroundColor: _ink.withValues(alpha: 0.5),
            foregroundColor: Colors.white),
        icon: Icon(icon),
      );

  Widget _name(int i) {
    final chosen = i == index;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => controller.animateToPage(i,
          duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Text(
          Character.all[i].name,
          textAlign: TextAlign.center,
          maxLines: 1,
          style: AppTextStyles.label.copyWith(
            fontSize: 14,
            color: chosen
                ? Character.all[i].accent
                : Colors.white.withValues(alpha: 0.7),
          ),
        ),
      ),
    );
  }
}
