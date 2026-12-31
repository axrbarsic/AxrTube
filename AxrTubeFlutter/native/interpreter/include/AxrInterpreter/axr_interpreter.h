// Переводчик и распознавание речи. Строки в UTF-8.
#pragma once

#include <stddef.h>
#include <stdint.h>

/// Открывает перевод с language на target, модели лежат в папке. NULL — не вышло.
void *axr_interpreter_open(const char *folder, const char *language, const char *target);
/// Перевод; NULL — не вышло. Ответ вернуть через axr_interpreter_forget.
char *axr_interpreter_say(const void *engine, const char *text);
void axr_interpreter_forget(char *text);
void axr_interpreter_close(void *engine);

/// На каком языке говорят в моно-звуке; NULL — речи не слышно. Ответы axr_ear_* возвращать через axr_interpreter_forget.
char *axr_ear_language(const char *folder, const float *pcm, size_t count, uint32_t rate);
/// Открывает модель распознавания для одного языка. NULL — не вышло.
void *axr_ear_open(const char *folder, const char *model, const char *language);
/// Слова, понятные после этого куска, по одному в строке: «начало, конец, 1 — слитно с прошлым, слово» через табуляцию,
/// время в миллисекундах. Пустой кусок — звук кончился. NULL — сбой.
char *axr_ear_hear(void *ear, const float *pcm, size_t count, uint32_t rate);
void axr_ear_close(void *ear);
