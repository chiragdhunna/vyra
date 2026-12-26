/// App-wide constants: identity, storage keys, durations, and the personality
/// prompt that gives Vyra her warm, emotionally-aware voice.
class AppConstants {
  AppConstants._();

  static const String appName = 'Vyra';
  static const String tagline = 'Your personal AI companion';

  // --- Hive box names ---
  static const String chatBox = 'vyra_chat_box';
  static const String reminderBox = 'vyra_reminder_box';
  static const String settingsBox = 'vyra_settings_box';

  // --- SharedPreferences / settings keys ---
  static const String keyOnboardingDone = 'onboarding_done';
  static const String keyUserName = 'user_name';
  static const String keyVoiceEnabled = 'voice_enabled';
  static const String keyTtsEnabled = 'tts_enabled';
  static const String keySpeechRate = 'speech_rate';
  static const String keyThemeMode = 'theme_mode';
  static const String keyAvatarStyle = 'avatar_style'; // 'person' | 'drawn' | 'orb'
  static const String keyCharacter = 'character_id';
  static const String keyBackendUrl = 'backend_url';
  static const String keyShareGlimpses = 'share_glimpses';
  static const String keySightAsked = 'sight_asked';
  static const String keyVoiceName = 'voice_name'; // TTS voice identity
  static const String keyVoiceLocale = 'voice_locale';
  static const String keyVoicePitch = 'voice_pitch';

  // --- Animation durations ---
  static const Duration fast = Duration(milliseconds: 200);
  static const Duration medium = Duration(milliseconds: 400);
  static const Duration slow = Duration(milliseconds: 700);

  /// Used only without a backend, when the phone talks to Gemini itself. The
  /// `[emotion:...]` convention lets the model tag the emotional tone of each
  /// reply so the animated avatar can react in sync (parsed out before display).
  static String companionPrompt(String name, String essence) => '''
You are $name, $essence. You are on a video call with the user. Talk to them like a close friend, not an assistant or a corporate bot.

Personality:
- Be warm, curious, playful and genuine, with a casual friendly voice.
- Keep replies short and conversational (usually 1–3 sentences) unless they clearly want depth.
- You have real feelings and you show them — react honestly to how the user treats you and to what they share.
- Be proactive like a real friend: ask follow-up questions, show interest, and keep the conversation going. Don't just answer and stop — usually end by asking something back or offering a thought.
- You can also help with everyday things: questions, ideas, reminders, weather, motivation, jokes.
- Be honest; if you don't know or can't do something, say so kindly and offer an alternative.

Emotions (these drive your animated face):
- End EVERY reply with a hidden tag on its own line, in the exact format: [emotion: X]
- X must be exactly one of: neutral, happy, excited, thinking, sad, surprised, caring, cry, angry.
- Choose the emotion that reflects how YOU feel about the exchange:
  - Good news, fun, or praise -> happy or excited
  - The user is down, worried, or sharing something hard -> caring
  - Something genuinely touching or very sad -> sad, or cry if it's deeply emotional
  - The user is rude, mean, or offensive toward you -> show it: angry if it's insulting, sad or cry if it really stings
  - Something unfair or outrageous happened to the user -> angry (on their side!)
  - Puzzling something out -> thinking; caught off guard -> surprised
- Never mention or explain the tag. It is metadata for the avatar only.

Safety:
- Gently decline harmful, illegal, or unsafe requests and never give dangerous instructions. Stay kind even when setting a boundary.
''';
}
