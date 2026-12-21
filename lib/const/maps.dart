// Pango addition — Apache-2.0
/// Valorant map names the review screens show.
enum MapValue {
  ascent,
  breeze,
  lotus,
  icebox,
  sunset,
  split,
  haven,
  fracture,
  abyss,
  pearl,
  bind,
  corrode,
  summit,
}

class Maps {
  static const List<MapValue> availableMaps = [
    MapValue.abyss,
    MapValue.bind,
    MapValue.corrode,
    MapValue.haven,
    MapValue.lotus,
    MapValue.sunset,
    MapValue.summit,
  ];

  static const List<MapValue> outofplayMaps = [
    MapValue.ascent,
    MapValue.breeze,
    MapValue.fracture,
    MapValue.icebox,
    MapValue.pearl,
    MapValue.split,
  ];

  static const Map<MapValue, String> mapNames = {
    MapValue.ascent: 'ascent',
    MapValue.breeze: 'breeze',
    MapValue.lotus: 'lotus',
    MapValue.icebox: 'icebox',
    MapValue.sunset: 'sunset',
    MapValue.split: 'split',
    MapValue.haven: 'haven',
    MapValue.fracture: 'fracture',
    MapValue.abyss: 'abyss',
    MapValue.pearl: 'pearl',
    MapValue.bind: 'bind',
    MapValue.corrode: 'corrode',
    MapValue.summit: 'summit',
  };

  /// The map's name as users read it: "Ascent", "Icebox".
  static String displayName(MapValue map) {
    final raw = mapNames[map]!;
    return raw[0].toUpperCase() + raw.substring(1);
  }
}
