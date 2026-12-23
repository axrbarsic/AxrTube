# «Импульс» в браузере

Стенд для настройки эффекта без установки приложения: https://axrbarsic.github.io/AxrTube/

Частицы слушают микрофон. Нужен WebGPU: iOS 26 и новее, свежий Chrome или Safari. Звук не покидает устройство. `?demo` в адресе заменяет микрофон искусственной речью.

| Здесь | В приложении (`AxrTube/Sources/AxrTube/Views/Swarm`) |
|---|---|
| `gpu/shapes.js`, `gpu/space.js` | `SwarmShapes.swift`, `SwarmSolids.swift`, `SwarmSpace.swift` |
| `gpu/pulse.js`, `gpu/renderer.js` | `PulseShader.swift`, `SwarmShader.swift`, `SwarmRenderer.swift` |
| `js/figure.js`, `js/director.js` | `SwarmFigure.swift`, `SwarmTemper.swift`, `SwarmDirector.swift` |
| `js/ear.js` | `FogState.swift`, `WavesState.swift` |

Выложить: `git push origin $(git subtree split --prefix=web/pulse):refs/heads/gh-pages`
