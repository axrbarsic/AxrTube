/// Файлы распознавания речи TinyASR: размер и сумма, под которой файл хранит git.
library;

/// Узнаёт язык и отличает речь от музыки.
const earCommon = [
  ('silero_vad.onnx.gz', 1936861, 'a7c248644718ed29544de783889463a292995045'),
  ('tinylid.bin.gz', 3878012, '80dfd7679551ab9c2e8e4319e77810aeadea3dd8'),
];

/// Модель понимает языки, перечисленные в её имени.
const earModels = {
  'en-es-it-pt': (32201841, 'fa7fd4dd5521159511303a93b307cef17dfbd7b7'),
  'en-ru-uk': (33400935, 'b3c9fc7d8f0270eaeae847dfb85d43e81450308f'),
  'fr-de': (32274593, '12ade73014b8d33d2b7b12fa23b8e8fd5e9180e0'),
  'zh': (37248441, 'ba43ae0609a817720c61a403bf7f7dd3039740b4'),
  'ja': (38764152, '72c82e4d2acc91d8a00adabec8f50d2e7c1266e4'),
  'ko': (37771646, 'f9bdfb76ffc02fc10a2ae16b1b759f62f5679b08'),
  'hi-mr-ur': (31845599, '27176a4e7ca0cb5f1b4fe709a5c60c257c372aeb'),
  'ar': (31288207, 'e5b5af55e1ffcb6a8810ac80c3f84070c519e02d'),
  'tr-az': (31313514, '1aaa2c366bd33dc6d269f126d5704a2b4aecc2c7'),
  'pl-cs-sk': (31813790, '793fdfaa21522e330f0e2d62b8bd8154be4d40df'),
  'id-ms': (31307751, 'e62b09365ba24bfeb475a8704dd6c37104669bf6'),
  'vi': (36794081, 'eeb9ddeb0ea627bf6e808eb1381d3c5a2d6fd790'),
  'nl-sv-no-da-is-af': (38278216, '3899856af968762647f00c6d296a93497e87b93b'),
  'hu-fi-et': (37774766, '06470ed242f8447ce4fbd9ff5474ab6a1bc18161'),
  'ro-sq': (36809390, '46092b338d97dc2892daa5025f33ea5ce5cccf6c'),
  'bg-sr-hr-bs-sl-mk': (36792926, 'b9ac452fb4267758da0232cb4420d6fa2fa7e804'),
  'lt-lv': (36807639, '86b59bf69fd4cba0d93dbf651f8c6f20320f57d8'),
  'be': (36771925, '4511fad2161cfce94c09f848f9a7ce9930f0c2af'),
  'el': (35845004, '5818dac493899ecc51719473660717419e3ff072'),
  'he': (37799563, '31950e1a4d12af7f8964f91aefaf7d0b8449eb45'),
  'fa': (35815700, '548616f1c77cf1bc24e23b851b1d4f83310f2871'),
  'ka-hy': (36813389, '912d07579523bce90740b97f6c34507873ecd3dd'),
  'kk-ky': (37766871, '2c7ee4f5d434a94861f4b47bc2fa406a59605ee1'),
  'uz': (34192850, 'c401f86636f691edb358866ac1deafed68cc812f'),
  'tg': (36742404, '4890e8659d226ac50c34392eb592f522c1387aa7'),
  'tk': (36778359, '4747052681da3087fc354083ac8924fad98e2e24'),
  'tt-ba': (37754690, 'a1416247f9cfb009222f5ae4fe6ee2463b132fdb'),
  'mn': (36715471, 'a41a44c3da359041fa0ba9e0a9220cd4bd11a799'),
  'bn': (35834382, 'ee34ebaeaf5d2688142e9a1fb9daab21744f19a0'),
  'gu-bn-pa-si-or-as': (38290793, '55dd275c1bdfaf5ed1d01f5681bac8d145a0c1f2'),
  'ta-te-kn-ml': (38749394, '023013fca051f4992c716fc187a42eb3ffd15deb'),
  'th-lo': (36804890, '63c26a1290c918b402e7cb198f3a9e934bc73ff5'),
  'en-km': (30127841, 'd27d2c9df9ecf6fdb60a7a4f5a08e22a402c2264'),
  'my': (35838550, '43675ed1906ef782fd3e6638925d9512b7a50d9a'),
  'am': (36730123, '16a7dd25be899759c681947841406842d7687f32'),
  'ku': (36787172, 'de6b8d4792a4e1aaaba0ccf8cc228ff0fa72f65a'),
  'yue': (39728127, '072482a3ba57013df0d1028769ff7af8dfa1e42d'),
};
