// Переводчик и распознавание речи. Строки в UTF-8.
#pragma once

#include <stdbool.h>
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

/// Живой разговор. languages — пары «код=модель» через пробел, patience — тишина в конце фразы, миллисекунды,
/// people — модель, различающая людей, или пустая строка. NULL — не открылось.
void *axr_talk_open(const char *folder, const char *languages, uint32_t patience, const char *people);
/// Различает ли людей: эта модель могла не открыться.
bool axr_talk_people(const void *talk);
/// Что изменилось после этого куска, 16 кГц. Пустой кусок — звук кончился. NULL — сбой. Вернуть через axr_interpreter_forget.
char *axr_talk_hear(void *talk, const float *pcm, size_t count);
void axr_talk_close(void *talk);

/// Кто говорит в ролике. NULL — модель не открылась.
void *axr_crowd_open(const char *model);
/// Кто когда говорит. Пустой кусок — звук кончился. NULL — сбой. Вернуть через axr_interpreter_forget.
char *axr_crowd_hear(void *crowd, const float *pcm, size_t count, uint32_t rate);
void axr_crowd_close(void *crowd);
