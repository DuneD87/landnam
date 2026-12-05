# Créditos del audio de los monstruos

Los sonidos de `audio/monsters/` (Cthulhu y la cordura baja) los monta
`tools/audio/build_cthulhu_sounds.py` sin descargar nada; los de los espectros de las cuevas,
`tools/audio/build_wraith_sounds.py`. Parte de clips que ya están en el repo, todos
de grabaciones de [Freesound](https://freesound.org) con licencia
[CC0](https://creativecommons.org/publicdomain/zero/1.0/), y sintetiza el resto. El detalle clip a
clip está en `audio/monsters/credits.json`.

| Sonido | De dónde sale |
| --- | --- |
| Rugido (`cthulhu/roar_*`) | Rugidos de león ([405211](https://freesound.org/s/405211/) felix.blume, [869002](https://freesound.org/s/869002/) y [869003](https://freesound.org/s/869003/) Filmscore, [69572](https://freesound.org/s/69572/) Bidone), de oso ([479825](https://freesound.org/s/479825/) craigsmith), gruñidos de caimán ([437933](https://freesound.org/s/437933/) craigsmith, [527844](https://freesound.org/s/527844/) D.jones) y trompeta de elefante ([819668](https://freesound.org/s/819668/) ikbenraar, [527845](https://freesound.org/s/527845/) D.jones, [437977](https://freesound.org/s/437977/) craigsmith), bajados de tono, con un sub sintetizado y reverberación |
| Pisada (`cthulhu/step_*`) | Golpe sub y ruido sintetizados, con olas de [WindDrivenWavesLakeNov2012.wav](https://freesound.org/s/169883/) (kvgarlic) a media velocidad |
| Agua que chorrea (`cthulhu/cascade_loop`) | Ruido rosa y chorros sintetizados, con el mismo lago |
| Retumbar (`cthulhu/rumble_loop`) | Sintetizado |
| Burbujas (`cthulhu/bubbles_*`) | Sintetizadas (resonancia de Minnaert) |
| Susurros (`sanity/whisper_*`) | Voces de agonía y quejidos ([325548](https://freesound.org/s/325548/) Archeos, [556976](https://freesound.org/s/556976/) marc3122, [173944](https://freesound.org/s/173944/) JohnsonBrandEditing, [764370](https://freesound.org/s/764370/) H_Botha, [671355](https://freesound.org/s/671355/) BrivaMagda, [573096](https://freesound.org/s/573096/) pseudonymian, [845164](https://freesound.org/s/845164/) DanJFilms, [320740](https://freesound.org/s/320740/) AderuMoro, y MrFossy, Voice – Male Pain Grunts), al revés y pasadas por un vocoder de ruido |
| Espectros: estertor, chillido, quejido y muerte (`wraith/rattle_*`, `shriek_*`, `hurt_*`, `death_*`) | Pulso glotal sintetizado (con fritura vocal) por formantes de vocal, con trozos de las voces de dolor del jugador ([player_gurgle, player_agony, player_hurt](../audio/combat/credits.json)) bajados de tono y reverberación de cueva |
| Espectros: bufido y chasquidos al trepar (`wraith/hiss_*`, `crawl_*`) | Sintetizados |
