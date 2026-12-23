import 'package:flutter/material.dart';

import '../engine/activity.dart';

enum HairStyle { long, tousled, bob, puffs, tied }

enum Outfit { hoodie, apron, cardigan, jacket, cloak }

enum WallStyle { plain, tiles, panels, stripes, stone }

/// Colours and shapes that make a character recognisable.
class Look {
  const Look({
    required this.hairStyle,
    required this.outfit,
    required this.skin,
    required this.skinShade,
    required this.hair,
    required this.hairShade,
    required this.hairShine,
    required this.eye,
    required this.eyeLight,
    required this.top,
    required this.topShade,
    required this.accent,
    required this.legs,
    required this.shoes,
    required this.line,
    this.broad = false,
    this.glasses = false,
  });

  final HairStyle hairStyle;
  final Outfit outfit;
  final Color skin, skinShade;
  final Color hair, hairShade, hairShine;
  final Color eye, eyeLight;
  final Color top, topShade, accent;
  final Color legs, shoes;
  final Color line;
  final bool broad;
  final bool glasses;
}

class RoomStyle {
  const RoomStyle({
    required this.wall,
    required this.wallShade,
    required this.pattern,
    required this.floor,
    required this.wood,
    required this.fabric,
    required this.rug,
    required this.glow,
  });

  final Color wall, wallShade;
  final WallStyle pattern;
  final Color floor, wood, fabric, rug, glow;
}

/// One of the people you can call. Personalities live in the backend
/// (`app/characters.py`); ids must match.
class Character {
  const Character({
    required this.id,
    required this.name,
    required this.tagline,
    required this.essence,
    required this.hello,
    required this.accent,
    required this.look,
    required this.room,
    required this.likes,
    this.masculineVoice = false,
    this.pitch = 1,
    this.pace = 1,
  });

  final String id, name, tagline, essence, hello;
  final Color accent;
  final Look look;
  final RoomStyle room;
  final Map<Activity, double> likes;
  final bool masculineVoice;
  final double pitch; // multiplies the user's own pitch setting
  final double pace;

  static Character byId(String id) =>
      all.firstWhere((c) => c.id == id, orElse: () => all.first);

  static const all = [vyra, kaito, mirei, sora, taren];

  static const vyra = Character(
    id: 'vyra',
    name: 'Vyra',
    tagline: 'Warm night owl in a purple hoodie',
    essence: 'a warm, playful night owl and illustrator',
    hello: 'Hey, there you are. Come sit, tell me things.',
    accent: Color(0xFFB79CFF),
    look: Look(
      hairStyle: HairStyle.long,
      outfit: Outfit.hoodie,
      skin: Color(0xFFFFE6DA),
      skinShade: Color(0xFFF2BFB4),
      hair: Color(0xFFCBC4E4),
      hairShade: Color(0xFF9C91C6),
      hairShine: Color(0xFFF4F0FF),
      eye: Color(0xFF54419C),
      eyeLight: Color(0xFFB59AF5),
      top: Color(0xFF5B4391),
      topShade: Color(0xFF412E6E),
      accent: Color(0xFFDDB6FF),
      legs: Color(0xFF3E3547),
      shoes: Color(0xFFEDE7F6),
      line: Color(0xFF2C2140),
    ),
    room: RoomStyle(
      wall: Color(0xFF7A6AA3),
      wallShade: Color(0xFF64558C),
      pattern: WallStyle.plain,
      floor: Color(0xFF8C6A62),
      wood: Color(0xFFB98A6C),
      fabric: Color(0xFFD9A6B8),
      rug: Color(0xFFE9DDF2),
      glow: Color(0xFFFFC98A),
    ),
    likes: {
      Activity.sketch: 3, Activity.tea: 2, Activity.phone: 1.5,
      Activity.gaze: 2, Activity.cook: 1, Activity.read: 1.5,
      Activity.water: 1.5, Activity.dance: 1, Activity.nap: 1,
      Activity.study: 1, Activity.stretch: 1, Activity.game: 1,
    },
    pitch: 1,
  );

  static const kaito = Character(
    id: 'kaito',
    name: 'Kaito',
    tagline: 'Cook, optimist, terrible at puns',
    essence: 'an upbeat home cook who makes awful puns',
    hello: 'Perfect timing! Something is on the stove.',
    accent: Color(0xFFFFB04F),
    look: Look(
      hairStyle: HairStyle.tousled,
      outfit: Outfit.apron,
      skin: Color(0xFFF3C79F),
      skinShade: Color(0xFFD99A72),
      hair: Color(0xFF7C452A),
      hairShade: Color(0xFF55291A),
      hairShine: Color(0xFFC47E4C),
      eye: Color(0xFF7A4312),
      eyeLight: Color(0xFFF0AE48),
      top: Color(0xFFF6ECDC),
      topShade: Color(0xFFD8C4AB),
      accent: Color(0xFFCB4F33),
      legs: Color(0xFF3F4B63),
      shoes: Color(0xFFE8E2D6),
      line: Color(0xFF3A2018),
      broad: true,
    ),
    room: RoomStyle(
      wall: Color(0xFFE9C48F),
      wallShade: Color(0xFFD5A86E),
      pattern: WallStyle.tiles,
      floor: Color(0xFFA96F48),
      wood: Color(0xFF8E5533),
      fabric: Color(0xFF5C8A78),
      rug: Color(0xFFD9674A),
      glow: Color(0xFFFFD58A),
    ),
    likes: {
      Activity.cook: 5, Activity.chop: 4, Activity.water: 1.5,
      Activity.phone: 1, Activity.tea: 1.5, Activity.game: 1,
      Activity.dance: 0.8, Activity.laptop: 0.6, Activity.stretch: 1,
    },
    masculineVoice: true,
    pitch: 0.84,
    pace: 1.05,
  );

  static const mirei = Character(
    id: 'mirei',
    name: 'Mirei',
    tagline: 'Calm bookworm with dry humour',
    essence: 'a calm, dry-humoured astronomy student',
    hello: 'You called. Good. I was three pages from talking to my tea.',
    accent: Color(0xFF6FD6CB),
    look: Look(
      hairStyle: HairStyle.bob,
      outfit: Outfit.cardigan,
      skin: Color(0xFFFBE3D2),
      skinShade: Color(0xFFE6B7A6),
      hair: Color(0xFF1F5862),
      hairShade: Color(0xFF123B45),
      hairShine: Color(0xFF63AEB1),
      eye: Color(0xFF1D6A6B),
      eyeLight: Color(0xFF86E3CF),
      top: Color(0xFFF0E2C8),
      topShade: Color(0xFFD0BA98),
      accent: Color(0xFF2B3D66),
      legs: Color(0xFF2B3D66),
      shoes: Color(0xFF6B4030),
      line: Color(0xFF172B35),
      glasses: true,
    ),
    room: RoomStyle(
      wall: Color(0xFF4E7C80),
      wallShade: Color(0xFF3E666C),
      pattern: WallStyle.panels,
      floor: Color(0xFF7A5642),
      wood: Color(0xFF6E4836),
      fabric: Color(0xFFD8B45E),
      rug: Color(0xFFB9553F),
      glow: Color(0xFFFFDDA0),
    ),
    likes: {
      Activity.study: 5, Activity.read: 4, Activity.tea: 3,
      Activity.gaze: 2, Activity.laptop: 2, Activity.water: 1,
      Activity.nap: 0.7, Activity.chop: 0.5,
    },
    pitch: 0.94,
    pace: 0.96,
  );

  static const sora = Character(
    id: 'sora',
    name: 'Sora',
    tagline: 'Dancer and gamer with endless energy',
    essence: 'a high-energy street dancer and gamer',
    hello: 'You made it! Quick, pick a song or a fight.',
    accent: Color(0xFFFF7D6B),
    look: Look(
      hairStyle: HairStyle.puffs,
      outfit: Outfit.jacket,
      skin: Color(0xFFA9694A),
      skinShade: Color(0xFF824730),
      hair: Color(0xFFF07A78),
      hairShade: Color(0xFFC24B5C),
      hairShine: Color(0xFFFFC3AE),
      eye: Color(0xFF8B3A12),
      eyeLight: Color(0xFFFFB45C),
      top: Color(0xFFFFC23D),
      topShade: Color(0xFFDB9220),
      accent: Color(0xFFF7F3EA),
      legs: Color(0xFF38629B),
      shoes: Color(0xFFFF6B57),
      line: Color(0xFF40191F),
    ),
    room: RoomStyle(
      wall: Color(0xFF5FA5C4),
      wallShade: Color(0xFF4A8BAB),
      pattern: WallStyle.stripes,
      floor: Color(0xFFC59A6B),
      wood: Color(0xFFE3C08E),
      fabric: Color(0xFFF08A5D),
      rug: Color(0xFFFFD873),
      glow: Color(0xFFFFE3A8),
    ),
    likes: {
      Activity.dance: 5, Activity.game: 4, Activity.phone: 2,
      Activity.stretch: 3, Activity.chop: 1, Activity.laptop: 1.5,
      Activity.nap: 0.8, Activity.water: 0.7,
    },
    pitch: 1.08,
    pace: 1.12,
  );

  static const taren = Character(
    id: 'taren',
    name: 'Taren',
    tagline: 'Lantern warden who walks the last hour of night',
    essence: 'a quiet lantern warden who guards a sleeping city',
    hello: 'The night was quiet. Good. Sit by the light.',
    accent: Color(0xFFFFA24D),
    look: Look(
      hairStyle: HairStyle.tied,
      outfit: Outfit.cloak,
      skin: Color(0xFFF0D0B4),
      skinShade: Color(0xFFCD9C81),
      hair: Color(0xFFA8432A),
      hairShade: Color(0xFF74271D),
      hairShine: Color(0xFFE98A55),
      eye: Color(0xFF1F6B45),
      eyeLight: Color(0xFFA5E38A),
      top: Color(0xFF3F5A48),
      topShade: Color(0xFF2A3F34),
      accent: Color(0xFFD9A44A),
      legs: Color(0xFF4A3B34),
      shoes: Color(0xFF33251F),
      line: Color(0xFF261A18),
      broad: true,
    ),
    room: RoomStyle(
      wall: Color(0xFF6B6A66),
      wallShade: Color(0xFF55544F),
      pattern: WallStyle.stone,
      floor: Color(0xFF5E4636),
      wood: Color(0xFF6D4A32),
      fabric: Color(0xFF7C3B2E),
      rug: Color(0xFF3F5A48),
      glow: Color(0xFFFFA24D),
    ),
    likes: {
      Activity.train: 5, Activity.tea: 3, Activity.gaze: 3,
      Activity.read: 2, Activity.study: 1.5, Activity.stretch: 1.5,
      Activity.cook: 1, Activity.water: 0.8,
    },
    masculineVoice: true,
    pitch: 0.72,
    pace: 0.92,
  );
}
