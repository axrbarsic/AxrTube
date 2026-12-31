// Переводчик на русский. Строки в UTF-8.
#pragma once

/// Открывает язык из папки с моделями. NULL — не вышло.
void *axr_interpreter_open(const char *folder, const char *language);
/// Перевод; NULL — не вышло. Ответ вернуть через axr_interpreter_forget.
char *axr_interpreter_say(const void *engine, const char *text);
void axr_interpreter_forget(char *text);
void axr_interpreter_close(void *engine);
