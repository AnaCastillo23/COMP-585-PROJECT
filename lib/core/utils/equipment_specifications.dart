class EquipmentSpecification {
  const EquipmentSpecification(this.label, this.value);

  final String label;
  final String value;
}

final _labeledLine = RegExp(r'^([A-Za-z][A-Za-z0-9 /&()+.-]{0,39}):\s*(.+)$');
final _newSentence = RegExp(r'\.\s+(?=[A-Z])');
final _clauses = RegExp(r'[\r\n;]+');
final _prefix = RegExp(r'^(?:[-•]\s*|and\s+)');
final _sensor = RegExp(
  r'^\d+(?:\.\d+)?\s*MP\b(?:\s+(?:APS-C|full[- ]frame|CMOS|MOS|BSI))*',
  caseSensitive: false,
);
final _cameraType = RegExp(
  r'\b(?:dual-lens 360 camera|mirrorless|DSLR|camcorder|action camera)\b',
  caseSensitive: false,
);
final _videoIntro = RegExp(r'^(?:Full HD|[24568]K)\b', caseSensitive: false);

/// Builds a display-only table. Staff can enter "Label: value" on separate
/// lines, while imported prose is grouped using the phrases already in it.
List<EquipmentSpecification> equipmentSpecifications(String description) {
  final sections = <String, (String, List<String>)>{};

  void add(String label, String value) {
    final clean = value
        .trim()
        .replaceFirst(_prefix, '')
        .replaceFirst(RegExp(r'\.$'), '');
    if (clean.isEmpty) {
      return;
    }

    final values = sections
        .putIfAbsent(label.toLowerCase(), () => (label, <String>[]))
        .$2;
    if (!values.contains(clean)) values.add(clean);
  }

  final paragraphs = description.trim().replaceAll(_newSentence, '.\n');
  for (final raw in paragraphs.split(_clauses)) {
    final part = raw.trim().replaceFirst(_prefix, '');
    if (part.isEmpty) {
      continue;
    }
    if (_labeledLine.firstMatch(part) case final match?) {
      add(match.group(1)!.trim(), match.group(2)!);
      continue;
    }

    // Commas followed by whitespace split a feature list, not a number.
    final phrases = part.split(RegExp(r',\s+'));
    for (var index = 0; index < phrases.length; index++) {
      final phrase = phrases[index];
      final separator = index == 0 ? phrase.indexOf(' with ') : -1;
      if (separator == -1) {
        add(_labelFor(phrase), phrase);
        continue;
      }

      final intro = phrase.substring(0, separator);
      final type = _cameraType.firstMatch(intro)?.group(0);
      if (type == null) {
        add('Type', intro);
      } else {
        if (_sensor.firstMatch(intro)?.group(0) case final sensor?) {
          add('Sensor', sensor);
        }
        add('Camera type', type);
        if (_videoIntro.firstMatch(intro)?.group(0) case final video?) {
          add('Video', video);
        }
      }
      final feature = phrase.substring(separator + ' with '.length);
      add(_labelFor(feature), feature);
    }
  }
  return [
    for (final (label, values) in sections.values)
      EquipmentSpecification(label, values.join(' • ')),
  ];
}

final _labels = <(String, RegExp)>[
  for (final (label, pattern) in [
    ('Includes', r'^(?:includes?|comes with)\b'),
    ('ISO range', r'\bISO\b'),
    ('Autofocus', r'\b(?:autofocus|dual pixel|AF II)\b'),
    (
      'Stabilization',
      r'\b(?:stabili[zs]ation|hyper smooth|hypersmooth|flowstate|O\.I\.S|horizon (?:lock|leveling))',
    ),
    ('Zoom', r'\b(?:optical zoom|digital zoom)\b'),
    ('Photo resolution', r'\b(?:photos?|still.image capture|megapixels)\b'),
    (
      'Video',
      r'\b(?:video|slow motion|frame rates?|single-lens mode|Full HD|[24568](?:\.\d)?K)\b',
    ),
    (
      'Lens',
      r'\b(?:lens|aperture|wide.angle view|filter thread|minimum focus|lens mount)\b',
    ),
    ('Processor', r'\b(?:DIGIC|Snapdragon|processor)\b'),
    ('Sensor', r'\b(?:sensor|APS-C|CMOS)\b'),
    ('Water resistance', r'\b(?:waterproof|water.resistan)'),
    (
      'Display & controls',
      r'\b(?:touchscreen|LCD|display|controls?|remote control)\b',
    ),
    (
      'Battery & power',
      r'\b(?:battery|batteries|rechargeable|charger|AC power|USB.powered|power adapter)\b',
    ),
    ('Storage', r'\b(?:microSD|SD card|CFexpress|storage)\b'),
    ('Memory', r'\bRAM\b'),
    ('Frequency response', r'\bfrequency (?:range|response)\b'),
    (
      'Audio recording',
      r'\b(?:WAV|MP3|stereo recording|recording format|track recording|onboard recording|\d+[- ]bit)\b',
    ),
    (
      'Connectivity',
      r'\b(?:Wi[- ]?Fi|Bluetooth|USB[- ]?C|HDMI|TRS|XLR|optical wireless|input/output|line outputs?)\b',
    ),
    ('Color temperature', r'\b(?:\d{4}\s*K|colou?r temperature)'),
    ('Brightness', r'\b(?:dimming|brightness|lux)\b'),
    ('Load capacity', r'\b(?:capacity|payload|load rating)\b'),
    (
      'Dimensions',
      r'\b(?:inches|inch|maximum height|folded length|\d+\s*(?:cm|mm|ft|feet))\b',
    ),
    (
      'Includes',
      r'\b(?:included|includes|carrying case|carrying bag|diffuser|stands?|accessories|windshield|headphones|battery pack)\b',
    ),
  ])
    (label, RegExp(pattern, caseSensitive: false)),
];

String _labelFor(String phrase) {
  for (final (label, pattern) in _labels) {
    if (pattern.hasMatch(phrase)) {
      return label;
    }
  }
  return 'Additional details';
}
