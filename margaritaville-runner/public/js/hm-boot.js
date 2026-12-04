// Houseman loader inside the shared Runner PWA (from Margaritaville PWA build 24, js/boot.js).
// Screen height and the chosen language first, then the app, so module labels are translated
// at import time. The archive's own Runner is not loaded: Runner mode is the host app.
import { loadLanguage, preferredLanguage } from "./i18n/i18n.js";
import { fitViewport } from "./infra/viewport.js";
import { installNativeInteractions } from "./infra/native-interactions.js";

const SETTINGS_KEY = "margaritaville.settings.v1";
// First visit: start Houseman in the language already chosen in Runner.
try {
  const saved = JSON.parse(localStorage.getItem(SETTINGS_KEY) ?? "{}") ?? {};
  const runnerLang = window.Runner?.shared?.().lang;
  if (!saved.language && runnerLang) localStorage.setItem(SETTINGS_KEY, JSON.stringify({ ...saved, language: runnerLang }));
} catch { /* private mode: language falls back to the phone */ }

installNativeInteractions();
fitViewport();
await loadLanguage(preferredLanguage());
await import("./hm-app.js");
