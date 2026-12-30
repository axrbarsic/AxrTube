#pragma once
#include <stdbool.h>

typedef struct AxrShield AxrShield;

int axr_shield_build(const char *folder, int most);
AxrShield *axr_shield_open(const char *folder);
void axr_shield_close(AxrShield *shield);
bool axr_shield_blocks(const AxrShield *shield, const char *url, const char *page, const char *kind);
char *axr_shield_page(const AxrShield *shield, const char *url);
char *axr_shield_names(const AxrShield *shield, const char *about);
void axr_shield_free(char *text);
