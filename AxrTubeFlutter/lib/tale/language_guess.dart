/// Догадка о языке: на случай, если система его не узнала. Чужие буквы решают сразу, латиницу различают
/// частые слова и особые буквы.
String guessLanguage(String text) {
  bool has(String letters) => RegExp('[$letters]').hasMatch(text);
  if (has('іїєґІЇЄҐ')) return 'uk';
  if (has('а-яА-Я')) return 'ru';
  if (has('\u3040-\u30ff')) return 'ja';
  if (has('\uac00-\ud7af')) return 'ko';
  if (has('\u0600-\u06ff')) return 'ar';
  if (has('\u0900-\u097f')) return 'hi';
  if (has('α-ωΑ-Ω')) return 'el';
  return _latin(text.toLowerCase());
}

/// Чем меньше языков знают слово или букву, тем они весомее. При равенстве выигрывает тот, кто выше в списке.
String _latin(String text) {
  final words = RegExp(r'\p{L}+', unicode: true).allMatches(text).map((match) => match[0]!).toSet();
  final letters = text.split('').where(_marked.contains).toSet();
  final scores = {for (final language in _words.keys) language: 0.0};
  void add(Iterable<String> signs, Map<String, Set<String>> known, {double missing = 0}) {
    for (final sign in signs) {
      final owners = [
        for (final MapEntry(:key, :value) in known.entries)
          if (value.contains(sign)) key,
      ];
      for (final language in scores.keys) {
        scores[language] = scores[language]! + (owners.contains(language) ? 1 / owners.length : -missing);
      }
    }
  }

  add(words.where(_known.contains), _words);
  add(letters, _letters, missing: .5);
  return scores.entries.reduce((best, one) => one.value > best.value ? one : best).key;
}

final _known = {for (final words in _words.values) ...words};
final _marked = {for (final letters in _letters.values) ...letters};

final _letters = {
  for (final MapEntry(:key, :value) in const {
    'es': 'áéíóúüñ¿¡',
    'fr': 'àâçéèêëîïôùûœ',
    'de': 'äöüß',
    'it': 'àèéìòù',
    'pt': 'áâãàçéêíóôõú',
    'pl': 'ąćęłńóśźż',
    'tr': 'çğıöşü',
    'nl': 'éëï',
    'sv': 'åäö',
    'da': 'åæø',
    'fi': 'äö',
    'cs': 'áčďéěíňóřšťúůýž',
    'sk': 'áäčďéíĺľňóôŕšťúýž',
    'sl': 'čšž',
    'hr': 'čćđšž',
    'ro': 'ăâîșțşţ',
    'hu': 'áéíóöőúüű',
    'et': 'äõöüšž',
    'lv': 'āčēģīķļņšūž',
    'lt': 'ąčęėįšųūž',
    'vi': 'ăâđêôơưàáảãạằắẳẵặầấẩẫậèéẻẽẹềếểễệìíỉĩịòóỏõọồốổỗộờớởỡợùúủũụừứửữựỳýỷỹỵ',
  }.entries)
    key: value.split('').toSet(),
};

final _words = {
  for (final MapEntry(:key, :value) in const {
    'en':
        'the a an and or of to in on is are was were be i you he she it we they my your his her this that what where '
        'when who how why not no yes do does did have has had can will would with for from at by but so if me please '
        'thank thanks hello hi good morning night there here much very one all about know want need like go come time',
    'es':
        'el la los las un una y o de del al en es son está están estoy era ser yo tú él ella nosotros ellos mi tu su '
        'este esta esto ese eso qué que dónde donde cuándo cuando quién quien cómo como por para con sin pero si sí no '
        'muy más hay tengo tiene tienes quiero quiere puedo puede me te se lo le hola gracias buenos buenas días '
        'noches tardes favor bien hoy mañana aquí cuánto cuesta vamos todo nada soy eres hasta luego',
    'fr':
        'le la les un une des et ou de du au aux en est sont était être je tu il elle nous vous ils elles on mon ton '
        'son ma ta sa mes ce cette ces ça que qui quoi où quand comment pourquoi pas ne n d l j c s qu non oui avec '
        'sans pour par dans sur mais si très plus ai as a avons avez ont suis es sommes veux veut voudrais peux peut '
        'bonjour bonsoir salut merci bien revoir combien aujourd hui demain ici tout rien faire va vais moi toi plaît',
    'de':
        'der die das den dem des ein eine einen einem einer und oder ist sind war waren sein ich du er sie es wir ihr '
        'mein dein unser was wo wann wer wie warum nicht nein ja mit ohne für von zu zum zur im in auf an aus bei aber '
        'wenn sehr mehr habe hast hat haben kann kannst können will möchte muss mir mich dir dich hallo danke guten '
        'morgen tag abend nacht bitte gut heute hier viel alles nichts kein keine bin bist geht auch noch',
    'it':
        'il lo la i gli le un uno una e o di del della dei al alla in nel è sono era essere io tu lui lei noi voi loro '
        'mio tuo suo questo questa quello che cosa dove quando chi come perché non no sì con senza per da su ma se '
        'molto più ho hai ha abbiamo hanno voglio vuoi vorrei posso può mi ti si ci ciao grazie buongiorno buonasera '
        'buona notte bene oggi domani qui quanto costa tutto niente sei fare andiamo prego favore',
    'pt':
        'o a os as um uma e ou de do da dos das ao em no na nos nas é são está estou era ser eu você ele ela nós eles '
        'meu minha teu seu sua este esta isto isso que onde quando quem como por porque para com sem mas se não sim '
        'muito mais há tenho tem quero quer posso pode me te lhe olá oi obrigado obrigada bom boa dia noite tarde '
        'favor bem hoje amanhã aqui quanto custa tudo nada vamos sou até logo',
    'pl':
        'i a w z na do od o po za się nie tak jest są był była być ja ty on ona my wy oni mój moja twój to ten ta co '
        'gdzie kiedy kto jak dlaczego czy ale jeśli bardzo więcej mam masz ma chcę chcesz mogę może dla przez przy '
        'cześć dziękuję dzień dobry dobra dobranoc proszę dobrze dziś dzisiaj jutro tutaj tu ile kosztuje wszystko nic '
        'jestem jesteś już tylko też mnie ciebie',
    'tr':
        'bir ve bu şu o ben sen biz siz onlar benim senin ne nerede nereye zaman kim nasıl neden niçin değil hayır evet '
        'ile için ama çok daha var yok mı mi mu mü da de ki gibi istiyorum istiyor merhaba selam teşekkür teşekkürler '
        'ederim günaydın iyi geceler akşamlar lütfen bugün yarın burada kadar her şey hiç güzel nasılsın tamam',
    'id':
        'yang dan di ke dari ini itu adalah saya aku kamu anda dia kami kita mereka apa dimana mana kapan siapa '
        'bagaimana mengapa kenapa tidak bukan ya dengan untuk pada tetapi tapi jika sangat lebih ada bisa mau ingin '
        'akan sudah belum halo terima kasih selamat pagi siang malam tolong baik hari besok sini berapa harganya semua',
    'nl':
        'de het een en of van te in op is zijn was waren ik jij je hij zij ze wij we jullie mijn jouw dit dat deze die '
        'wat waar wanneer wie hoe waarom niet geen nee ja met zonder voor naar bij maar als heel zeer meer heb hebt '
        'heeft hebben kan kun wil moet mij me hallo dank bedankt goedemorgen goedenavond goede nacht alsjeblieft goed '
        'vandaag morgen hier veel alles niets ben bent gaat ook nog uw u',
    'sv':
        'och eller att det den en ett är var vara jag du han hon vi ni de min din sin detta vad där när vem hur varför '
        'inte nej ja med utan för från till på i av men om mycket mer har hade kan vill ska måste mig dig hej tack god '
        'morgon kväll natt snälla bra idag imorgon här allt inget som så också mår heter',
    'da':
        'og eller at det den en et er var være jeg du han hun vi i de min din sin dette hvad hvor hvornår hvem hvordan '
        'hvorfor ikke nej ja med uden for fra til på af men hvis meget mere har havde kan vil skal må mig dig hej mange tak '
        'god godmorgen aften nat venligst godt dag morgen her alt intet som så også hedder',
    'fi':
        'ja tai on ovat oli olla minä sinä hän me te he minun sinun tämä se mikä mitä missä milloin kuka miten miksi '
        'ei en et kyllä kanssa ilman mutta jos hyvin enemmän minulla sinulla haluan voin voi täytyy hei moi kiitos '
        'hyvää huomenta iltaa yötä päivää ole hyvä tänään huomenna täällä paljon kaikki mitään olen olet kuuluu että',
    'cs':
        'a i nebo v ve z ze na do od o po za se si je jsou byl byla být já ty on ona my vy oni můj moje tvůj to ten ta '
        'co kde kdy kdo jak proč ne ano ale jestli pokud velmi více mám máš má chci chceš mohu můžu může pro přes při '
        'ahoj děkuji díky dobrý den dobré ráno noc prosím dobře dnes zítra tady kolik stojí všechno nic jsem jsi už',
    'sk':
        'a i alebo v vo z zo na do od o po za sa si je sú bol bola byť ja ty on ona my vy oni môj moje tvoj to ten tá '
        'čo kde kedy kto ako prečo nie áno ale či ak veľmi viac mám máš má chcem chceš môžem môže pre cez pri ahoj '
        'ďakujem vďaka dobrý deň dobré ráno noc prosím dobre dnes zajtra tu koľko stojí všetko nič som už',
    'sl':
        'in ali v z s na do od o po za se je so bil bila biti jaz ti on ona mi vi oni moj moja tvoj to ta kaj kje kdaj '
        'kdo kako zakaj ne ja da pa če zelo več imam imaš ima hočem želim lahko pri živjo zdravo hvala dober dan dobro '
        'jutro noč prosim danes jutri tukaj koliko stane vse nič sem si že tudi',
    'hr':
        'i ili u s sa na do od o po za se je su bio bila biti ja ti on ona mi vi oni moj moja tvoj to ovo ta što gdje '
        'kada tko kako zašto ne da ali ako vrlo jako više imam imaš ima želim hoću mogu može pri bok zdravo hvala dobar '
        'dan dobro jutro noć molim danas sutra ovdje koliko košta sve ništa sam si već također nije',
    'ro':
        'și sau de la în din pe cu fără pentru este e sunt era fi eu tu el ea noi voi ei meu mea tău acest această asta '
        'ce unde când cine cum de nu da dar dacă foarte mai am ai are vreau vrei pot poate mă te îmi îți bună salut '
        'mulțumesc mersi ziua dimineața seara noapte vă rog bine azi astăzi mâine aici cât costă tot nimic ești un o',
    'hu':
        'a az egy és vagy van vannak volt lenni én te ő mi ti ők ez mit hol mikor ki hogyan hogy miért nem igen de ha '
        'nagyon több kell akarok szeretnék lehet tud szia helló köszönöm jó napot reggelt estét éjszakát kérem jól ma '
        'holnap itt mennyi mennyibe kerül minden semmi vagyok már is csak',
    'et':
        'ja või on oli olla mina ma sina sa tema ta meie te nad minu sinu see mis kus millal kes kuidas miks ei jah '
        'koos ilma aga kui väga rohkem mul sul tahan võin võib pean tere aitäh tänan hommikust õhtut head ööd palun '
        'hästi täna homme siin palju kõik midagi olen oled ka',
    'lv':
        'un vai ir bija būt es tu viņš viņa mēs jūs viņi mans mana tavs šis tas kas kur kad kā kāpēc nē jā nav ar bez '
        'no uz par bet ja ļoti vairāk man tev gribu vēlos varu var sveiki paldies labrīt labdien labvakar lūdzu labi '
        'šodien rīt šeit cik maksā viss nekas esmu esi jau',
    'lt':
        'ir ar yra buvo būti aš tu jis ji mes jūs jie mano tavo šis tai kas kur kada kaip kodėl ne taip su be iš į ant '
        'apie bet jei labai daugiau turiu turi noriu nori galiu gali man tau labas sveiki ačiū rytas diena vakaras '
        'prašau gerai šiandien rytoj čia kiek kainuoja viskas nieko esu esi jau',
    'vi':
        'và hoặc của là có không tôi bạn anh chị em nó chúng họ này đó gì đâu khi nào ai thế như sao với cho từ ở trong '
        'nhưng nếu rất hơn muốn thể phải xin chào cảm ơn buổi sáng tối ngon vui lòng tốt hôm nay ngày mai đây bao nhiêu '
        'tiền tất cả một đi khỏe tên được',
  }.entries)
    key: value.split(' ').toSet(),
};
