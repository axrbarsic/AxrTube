# Ударения для русского голоса

Собраны скриптом `Tools/stress_pack.py` из [RUAccent](https://github.com/Den4ikAI/ruaccent)
([accentuator](https://huggingface.co/ruaccent/accentuator), [accentuator-v2](https://huggingface.co/ruaccent/accentuator-v2)).

- `book.bin` — место ударения для 3,4 миллиона форм слов;
- `forks.txt.gz` — слова, где ударение зависит от смысла;
- `mind.bin.gz` — маленькая модель tiny2, которая выбирает по смыслу.

## Лицензия MIT

Copyright 2026 Denis Petrov

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated
documentation files (the “Software”), to deal in the Software without restriction, including without limitation the
rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit
persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the
Software.

THE SOFTWARE IS PROVIDED “AS IS”, WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE
WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR
OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
