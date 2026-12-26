import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

/// Lower-face moods, mouth shapes and jaw steps on the mouth sheet, in order.
const mouthMoods = ['neutral', 'happy', 'sad'];
const mouthShapes = ['round', 'plain', 'wide'];
const mouthSteps = 4;

/// Brow moods and lid steps (open, half, shut) on the eye sheet, in order;
/// the four gaze pictures follow them.
const eyeMoods = ['neutral', 'happy', 'worried', 'raised', 'cross'];
const lidSteps = 3;
const gazes = ['left', 'right', 'up', 'down'];

/// A sheet of small pictures that are laid over one part of the portrait.
class PatchSheet {
  const PatchSheet(this.image, this.rect, this.cell, this.columns,
      this.across, this.down, this._moves);

  final ui.Image image;
  final ui.Rect rect; // where a patch belongs on the portrait
  final ui.Size cell; // the size of one picture on the sheet
  final int columns;

  /// Squares in the grid that [move] is known for.
  final int across, down;
  final Int8List _moves; // x, y per grid point per picture, in thirds of a pixel

  /// How far grid point [point] of the resting picture has moved in picture
  /// [index]: the corner of the lips in a smile, say. Lining pictures up by
  /// this before mixing them is what keeps half a smile sharp.
  double moveX(int index, int point) =>
      _moves[(index * (across + 1) * (down + 1) + point) * 2] / 3;
  double moveY(int index, int point) =>
      _moves[(index * (across + 1) * (down + 1) + point) * 2 + 1] / 3;

  ui.Rect source(int index) => ui.Rect.fromLTWH(
        (index % columns) * cell.width,
        (index ~/ columns) * cell.height,
        cell.width,
        cell.height,
      );
}

/// Everything needed to show one lifelike person: their room, themselves cut
/// out of it, and photographs of every mouth and eye position. All of it is
/// computer made; none of these people exist.
class PersonArt {
  PersonArt._({
    required this.scene,
    required this.person,
    required this.mouth,
    required this.eyes,
    required this.size,
    required this.face,
    required this.chin,
    required this.shoulder,
  });

  final ui.Image scene;
  final ui.Image person;
  final PatchSheet mouth;
  final PatchSheet eyes;
  final ui.Size size;
  final ui.Rect face; // around brows, ears and chin
  final double chin; // where the head begins to turn into the neck
  final double shoulder; // below this nothing follows the head

  static String _folder(String id) => 'assets/people/$id';

  static Future<PersonArt> load(String id, {AssetBundle? bundle}) async {
    final assets = bundle ?? rootBundle;
    Future<ui.Image> image(String name) async {
      final data = await assets.load('${_folder(id)}/$name.webp');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    }

    final map = jsonDecode(await assets.loadString('${_folder(id)}/map.json'))
        as Map<String, dynamic>;
    List<double> numbers(Object? raw) =>
        [for (final n in raw as List) (n as num).toDouble()];
    ui.Rect rect(Object? raw) {
      final n = numbers(raw);
      return ui.Rect.fromLTWH(n[0], n[1], n[2], n[3]);
    }

    final images = await Future.wait(
        [image('scene'), image('person'), image('mouth'), image('eyes')]);
    final moves = await assets.load('${_folder(id)}/moves.bin');
    var used = 0;
    PatchSheet sheet(String name, ui.Image picture, int pictures) {
      final info = map[name] as Map<String, dynamic>;
      final cell = numbers(info['cell']), grid = numbers(info['grid']);
      final across = grid[0].toInt(), down = grid[1].toInt();
      final length = pictures * (across + 1) * (down + 1) * 2;
      final own = Int8List.sublistView(moves, used, used + length);
      used += length;
      return PatchSheet(picture, rect(info['rect']), ui.Size(cell[0], cell[1]),
          (info['columns'] as num).toInt(), across, down, own);
    }

    // In the order they were written to the file.
    final mouth = sheet('mouth', images[2],
        mouthMoods.length * mouthShapes.length * mouthSteps);
    final eyes = sheet(
        'eyes', images[3], eyeMoods.length * lidSteps + gazes.length);

    final size = numbers(map['size']);
    return PersonArt._(
      scene: images[0],
      person: images[1],
      mouth: mouth,
      eyes: eyes,
      size: ui.Size(size[0], size[1]),
      face: rect(map['face']),
      chin: (map['chin'] as num).toDouble(),
      shoulder: (map['shoulder'] as num).toDouble(),
    );
  }

  void dispose() {
    scene.dispose();
    person.dispose();
    mouth.image.dispose();
    eyes.image.dispose();
  }
}
