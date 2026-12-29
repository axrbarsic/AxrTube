#ifndef AXR_TORRENTS_H
#define AXR_TORRENTS_H

#include <stdint.h>

/// Поднимает движок или перезапускает его, если он уже был: после сна iPhone старые соединения мертвы.
/// Отвечает только этому телефону, на 127.0.0.1:port, и только с паролем `axr:pass`.
/// net — единственный интерфейс, которым движок ходит в сеть; any — любой, none — сети нет. Возвращает 0 или код,
/// её текст даёт axr_torrents_problem. Ждёт до нескольких секунд: звать не из главного потока.
int32_t axr_torrents_start(const char *films, const char *state, uint16_t port, const char *pass, uint32_t upload, const char *net);

/// Останавливает движок. Скачанное остаётся.
void axr_torrents_stop(void);

/// Фильм читают, и всё, что просят, уже на телефоне. Отвечает сразу: 1 — да, 0 — нет.
int32_t axr_torrents_enough(void);

/// Последняя ошибка. Строку вернуть через axr_torrents_free.
char *axr_torrents_problem(void);
void axr_torrents_free(char *text);

#endif
