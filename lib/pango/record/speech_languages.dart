// Icarus Pango addition — Apache-2.0
//
// Spoken languages Whisper can hear. Overlay and review text are English
// unless the session language is already English.

class SpeechLanguage {
  const SpeechLanguage(this.code, this.label);

  final String code;
  final String label;

  bool get translateToEnglish => code != 'en';
}

/// Translate only when the user left translation on and the speech is not English.
bool shouldTranslateToEnglish(String language, {bool translate = true}) =>
    translate && language != 'en';


/// English and Finnish first, then the rest of Whisper's list by name.
const autoSpeechLanguage = SpeechLanguage('auto', 'Auto-detect');

List<SpeechLanguage> get reviewSpeechLanguages => <SpeechLanguage>[
      autoSpeechLanguage,
      ...speechLanguages,
    ];

SpeechLanguage reviewSpeechLanguageByCode(String? code) {
  if (code == null || code.isEmpty || code == 'auto') return autoSpeechLanguage;
  return speechLanguages.firstWhere(
    (l) => l.code == code,
    orElse: () => autoSpeechLanguage,
  );
}

const speechLanguages = <SpeechLanguage>[
  SpeechLanguage('en', 'English'),
  SpeechLanguage('fi', 'Finnish'),
  SpeechLanguage('af', 'Afrikaans'),
  SpeechLanguage('sq', 'Albanian'),
  SpeechLanguage('am', 'Amharic'),
  SpeechLanguage('ar', 'Arabic'),
  SpeechLanguage('hy', 'Armenian'),
  SpeechLanguage('as', 'Assamese'),
  SpeechLanguage('az', 'Azerbaijani'),
  SpeechLanguage('ba', 'Bashkir'),
  SpeechLanguage('eu', 'Basque'),
  SpeechLanguage('be', 'Belarusian'),
  SpeechLanguage('bn', 'Bengali'),
  SpeechLanguage('bs', 'Bosnian'),
  SpeechLanguage('br', 'Breton'),
  SpeechLanguage('bg', 'Bulgarian'),
  SpeechLanguage('yue', 'Cantonese'),
  SpeechLanguage('ca', 'Catalan'),
  SpeechLanguage('zh', 'Chinese'),
  SpeechLanguage('hr', 'Croatian'),
  SpeechLanguage('cs', 'Czech'),
  SpeechLanguage('da', 'Danish'),
  SpeechLanguage('nl', 'Dutch'),
  SpeechLanguage('et', 'Estonian'),
  SpeechLanguage('fo', 'Faroese'),
  SpeechLanguage('fr', 'French'),
  SpeechLanguage('gl', 'Galician'),
  SpeechLanguage('ka', 'Georgian'),
  SpeechLanguage('de', 'German'),
  SpeechLanguage('el', 'Greek'),
  SpeechLanguage('gu', 'Gujarati'),
  SpeechLanguage('ht', 'Haitian Creole'),
  SpeechLanguage('ha', 'Hausa'),
  SpeechLanguage('haw', 'Hawaiian'),
  SpeechLanguage('he', 'Hebrew'),
  SpeechLanguage('hi', 'Hindi'),
  SpeechLanguage('hu', 'Hungarian'),
  SpeechLanguage('is', 'Icelandic'),
  SpeechLanguage('id', 'Indonesian'),
  SpeechLanguage('it', 'Italian'),
  SpeechLanguage('ja', 'Japanese'),
  SpeechLanguage('jw', 'Javanese'),
  SpeechLanguage('kn', 'Kannada'),
  SpeechLanguage('kk', 'Kazakh'),
  SpeechLanguage('km', 'Khmer'),
  SpeechLanguage('ko', 'Korean'),
  SpeechLanguage('lo', 'Lao'),
  SpeechLanguage('la', 'Latin'),
  SpeechLanguage('lv', 'Latvian'),
  SpeechLanguage('ln', 'Lingala'),
  SpeechLanguage('lt', 'Lithuanian'),
  SpeechLanguage('lb', 'Luxembourgish'),
  SpeechLanguage('mk', 'Macedonian'),
  SpeechLanguage('mg', 'Malagasy'),
  SpeechLanguage('ms', 'Malay'),
  SpeechLanguage('ml', 'Malayalam'),
  SpeechLanguage('mt', 'Maltese'),
  SpeechLanguage('mi', 'Maori'),
  SpeechLanguage('mr', 'Marathi'),
  SpeechLanguage('mn', 'Mongolian'),
  SpeechLanguage('my', 'Myanmar'),
  SpeechLanguage('ne', 'Nepali'),
  SpeechLanguage('no', 'Norwegian'),
  SpeechLanguage('nn', 'Nynorsk'),
  SpeechLanguage('oc', 'Occitan'),
  SpeechLanguage('ps', 'Pashto'),
  SpeechLanguage('fa', 'Persian'),
  SpeechLanguage('pl', 'Polish'),
  SpeechLanguage('pt', 'Portuguese'),
  SpeechLanguage('pa', 'Punjabi'),
  SpeechLanguage('ro', 'Romanian'),
  SpeechLanguage('ru', 'Russian'),
  SpeechLanguage('sa', 'Sanskrit'),
  SpeechLanguage('sr', 'Serbian'),
  SpeechLanguage('sn', 'Shona'),
  SpeechLanguage('sd', 'Sindhi'),
  SpeechLanguage('si', 'Sinhala'),
  SpeechLanguage('sk', 'Slovak'),
  SpeechLanguage('sl', 'Slovenian'),
  SpeechLanguage('so', 'Somali'),
  SpeechLanguage('es', 'Spanish'),
  SpeechLanguage('su', 'Sundanese'),
  SpeechLanguage('sw', 'Swahili'),
  SpeechLanguage('sv', 'Swedish'),
  SpeechLanguage('tl', 'Tagalog'),
  SpeechLanguage('tg', 'Tajik'),
  SpeechLanguage('ta', 'Tamil'),
  SpeechLanguage('tt', 'Tatar'),
  SpeechLanguage('te', 'Telugu'),
  SpeechLanguage('th', 'Thai'),
  SpeechLanguage('bo', 'Tibetan'),
  SpeechLanguage('tr', 'Turkish'),
  SpeechLanguage('tk', 'Turkmen'),
  SpeechLanguage('uk', 'Ukrainian'),
  SpeechLanguage('ur', 'Urdu'),
  SpeechLanguage('uz', 'Uzbek'),
  SpeechLanguage('vi', 'Vietnamese'),
  SpeechLanguage('cy', 'Welsh'),
  SpeechLanguage('yi', 'Yiddish'),
  SpeechLanguage('yo', 'Yoruba'),
];

SpeechLanguage speechLanguageByCode(String code) {
  for (final language in speechLanguages) {
    if (language.code == code) return language;
  }
  return speechLanguages[1];
}
