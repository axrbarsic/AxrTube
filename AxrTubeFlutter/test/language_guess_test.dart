import 'package:axrtube/tale/language_guess.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const phrases = {
    'en': ['Good morning', 'Where is the station?', 'Thank you very much', 'I love this café'],
    'es': ['Buenos días', '¿Dónde está el baño?', 'Muchas gracias', 'Me gusta la playa', 'No entiendo nada'],
    'fr': ['Bonjour', 'Merci beaucoup', 'Ça va bien', "Je ne comprends pas", "C'est la vie", 'Où est la gare ?'],
    'de': ['Guten Morgen', 'Wo ist der Bahnhof?', 'Ich verstehe nicht', 'Vielen Dank, das ist schön'],
    'it': ['Buongiorno', 'Dove è la stazione?', 'Grazie mille', 'Non capisco niente', 'Come stai oggi'],
    'pt': ['Bom dia', 'Muito obrigado', 'Onde fica a estação?', 'Eu não entendo'],
    'pl': ['Dzień dobry', 'Gdzie jest dworzec?', 'Nie rozumiem', 'Dziękuję bardzo'],
    'tr': ['Günaydın', 'Teşekkür ederim', 'İstasyon nerede?', 'Çok güzel'],
    'id': ['Selamat pagi', 'Terima kasih', 'Saya tidak mengerti'],
    'nl': ['Goedemorgen', 'Waar is het station?', 'Ik begrijp het niet', 'Dank je wel'],
    'sv': ['God morgon', 'Jag förstår inte', 'Tack så mycket'],
    'da': ['Jeg forstår ikke', 'Hvor er stationen?', 'Mange tak'],
    'fi': ['Hyvää huomenta', 'Kiitos paljon', 'Missä on asema?'],
    'cs': ['Dobrý den', 'Děkuji mnohokrát', 'Kde je nádraží?'],
    'sk': ['Ďakujem pekne', 'Kde je stanica, prosím? Nerozumiem, čo je to'],
    'hr': ['Hvala lijepa, kako ste danas', 'Gdje je kolodvor?'],
    'ro': ['Bună ziua', 'Mulțumesc mult', 'Unde este gara?'],
    'hu': ['Jó napot', 'Köszönöm szépen', 'Nem értem'],
    'et': ['Tere hommikust', 'Ma ei saa aru, palun'],
    'lv': ['Labdien', 'Liels paldies', 'Es nesaprotu, kur ir stacija'],
    'lt': ['Laba diena', 'Ačiū labai', 'Kur yra stotis?'],
    'vi': ['Xin chào', 'Cảm ơn bạn', 'Tôi không hiểu'],
  };
  for (final MapEntry(key: language, value: texts) in phrases.entries) {
    test('короткие фразы: $language', () {
      expect({for (final text in texts) text: guessLanguage(text)}, {for (final text in texts) text: language});
    });
  }

  test('чужие буквы решают сразу, даже рядом с латиницей', () {
    expect(guessLanguage('Открой YouTube, please'), 'ru');
    expect(guessLanguage('Де мій телефон і ключі?'), 'uk');
    expect(guessLanguage('こんにちは'), 'ja');
    expect(guessLanguage('안녕하세요'), 'ko');
  });

  test('без примет остаётся английский', () {
    expect(guessLanguage(''), 'en');
    expect(guessLanguage('12345'), 'en');
    expect(guessLanguage('YouTube'), 'en');
  });
}
