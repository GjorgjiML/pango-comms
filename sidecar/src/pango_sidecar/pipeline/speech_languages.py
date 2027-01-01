# Icarus Pango addition — Apache-2.0
"""Whisper language codes the recorder and analyze path accept.

Translate always means into English. English itself is transcribed, not translated.
"""

from __future__ import annotations

# Codes from the Whisper tokenizer. Keep in sync with lib/pango/record/speech_languages.dart.
WHISPER_LANGUAGES = frozenset({
    "af", "am", "ar", "as", "az", "ba", "be", "bg", "bn", "bo", "br", "bs", "ca", "cs", "cy",
    "da", "de", "el", "en", "es", "et", "eu", "fa", "fi", "fo", "fr", "gl", "gu", "ha", "haw",
    "he", "hi", "hr", "ht", "hu", "hy", "id", "is", "it", "ja", "jw", "ka", "kk", "km", "kn",
    "ko", "la", "lb", "ln", "lo", "lt", "lv", "mg", "mi", "mk", "ml", "mn", "mr", "ms", "mt",
    "my", "ne", "nl", "nn", "no", "oc", "pa", "pl", "ps", "pt", "ro", "ru", "sa", "sd", "si",
    "sk", "sl", "sn", "so", "sq", "sr", "su", "sv", "sw", "ta", "te", "tg", "th", "tk", "tl",
    "tr", "tt", "uk", "ur", "uz", "vi", "yi", "yo", "yue", "zh",
})


def normalize_language(code: str | None, default: str = "en", *, allow_auto: bool = False) -> str:
    value = (code or default).strip().lower()
    if allow_auto and value == "auto":
        return "auto"
    if value not in WHISPER_LANGUAGES:
        raise ValueError(value)
    return value


def wants_translate(language: str, translate: bool) -> bool:
    return bool(translate) and language != "en"
