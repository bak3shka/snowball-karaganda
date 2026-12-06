# SnowBall («Шар»)

Рождественская 3D-игра по мотивам «Щелкунчика и Мышиного короля». В миниатюрной Караганде заводной Щелкунчик сам несёт звезду на ёлку. Игрок помогает ему, наклоняя и встряхивая снежный шар.

**Твист хакатона — снег как механика.** Снег течёт при наклоне, заполняет ямы и засыпает врагов. Его можно заморозить для переправы или разметать встряской.

Игра поддерживает **русский (ru), английский (en) и қазақша (kk)**. Язык выбирается в главном меню.

## Онлайн

- [Vercel — плейсхолдер](https://your-snowball-project.vercel.app/)
- [GitHub Pages — запасной адрес, плейсхолдер](https://ali-bit-bot-ux.github.io/SnowBall/)

Замени ссылки адресами, которые выдадут платформы после деплоя.

## Как играть

1. **Карагандинский двор.** Сдвинь снег вправо с горки, чтобы засыпать яму.
2. **Центральный парк.** Потяни вправо, отпусти и заморозь снег между голубыми метками. Для обхода потяни вверх и засыпь разрыв у золотых столбиков.
3. **Шахтёрская слава.** Засыпь Мышиного короля три раза. После победы над королём Щелкунчик должен донести звезду до ёлки.

| Действие | Мышь и клавиатура | Сенсорный экран |
|---|---|---|
| Наклон | Тяни с зажатой левой кнопкой | Перетаскивай пальцем |
| Встряска | Пробел | Кнопка «Встряска» |
| Ледок | Правая кнопка по снегу | Короткое касание снега |
| Повтор | R или «Заново» на экране результата | «Заново» на экране результата |

**F3** показывает FPS. В Web кнопка жестов показывает «Скоро». Код распознавания сохранён в исходниках. Публичный экспорт работает без запроса камеры, загрузки модели и MediaPipe. Лучший результат сохраняется в браузере отдельно для каждого района.

## Локальный запуск

**Требования.** Браузер с WebGL 2, например актуальный Chrome, Edge или Firefox с включённым WebGL 2. Для готовой Web-сборки Godot устанавливать не нужно.

1. Открой `web/` из проекта или распакуй Web ZIP и открой папку, где лежит `index.html`.
2. На Windows введи `cmd` в адресной строке Проводника и выполни команду ниже. Если launcher `py` отсутствует, используй `python`. На Linux и macOS обычно используется `python3`.

   ```bat
   py -m http.server 8001 --bind 127.0.0.1
   ```

3. Оставь терминал открытым и перейди на [http://127.0.0.1:8001/](http://127.0.0.1:8001/).

Для запуска из исходников импортируй `project.godot` в Godot **4.7.2 Standard** (Compatibility) и нажми F5.

## Как обновить сборку

Установи шаблоны экспорта Godot **4.7.2** через **Editor → Manage Export Templates**. В корне проекта запусти команду в Bash. На Windows можно открыть **Git Bash** прямо в папке проекта.

```bash
bash scripts/build_web.sh
```

Если Godot не добавлен в PATH, укажи путь к исполняемому файлу. Пример для Git Bash на Windows:

```bash
GODOT_BIN="/c/Tools/Godot_v4.7.2-stable_win64_console.exe" bash scripts/build_web.sh
```

Скрипт импортирует проект, экспортирует однопоточную Web-сборку, проверяет её файлы и размер, затем заменяет содержимое `web/`, сохраняя `vercel.json`. После локального запуска закоммить обновлённую `web/` и отправь её в основную ветку. Подключённый к Git Vercel обработает новый коммит автоматически.

## Первый деплой на Vercel

1. Отправь проект с готовой папкой `web/` в GitHub. В Vercel открой **Add New… → Project → Import** и выбери этот репозиторий.
2. Выбери **Root Directory → web**, **Framework Preset → Other** и **Output Directory → .**. Для **Build Command** оставь пустое значение. Vercel раздаёт уже готовые файлы.
3. Нажми **Deploy**. Открой выданный адрес, нажми «Играть» и замени ссылку в разделе «Онлайн».
4. Для проверки кэша открой **DevTools → Network**, обнови страницу и проверь `Cache-Control` и `Content-Type` у документа, WASM и PCK.

`web/vercel.json` задаёт чистые URL и правила для кэша и MIME-типов. Для игры открывай корень домена. При прямом вводе адреса с расширением `.html` Vercel применяет стандартное перенаправление cleanUrls на чистый URL. [Документация Vercel](https://vercel.com/docs/project-configuration/vercel-json)

## Запасная публикация на GitHub Pages

1. Скачай ZIP **с исходниками**, распакуй. В репозитории GitHub на вкладке **Code** открой **Add file → Upload files** и загрузи **содержимое** папки `SnowBall` в корень репозитория. `project.godot` должен лежать в корне. Убедись, что включена скрытая папка `.github` с `.github/workflows/pages.yml`. Если браузер пропустил её, добавь workflow в корне GitHub через **Add file → Create new file** с именем `.github/workflows/pages.yml` и содержимым файла из архива. Большую загрузку можно выполнить через GitHub Desktop.
2. Сохрани файлы в ветке по умолчанию (обычно `main`). Если работаешь через pull request, сначала объедини его.
3. Открой **Settings → Pages → Build and deployment → Source** и выбери **GitHub Actions**.
4. Открой **Actions → Publish SnowBall to GitHub Pages → Run workflow**, выбери ветку по умолчанию и нажми зелёную кнопку **Run workflow**. Workflow собирает игру и публикует архив Pages. Для следующего релиза повтори этот шаг после обновления файлов.
5. Дождись зелёного статуса задания **deploy** и открой ссылку из **Settings → Pages → Visit site**. Если адрес отличается от указанного выше, обнови ссылку в README.

Сборка однопоточная, работает из подпапки `/SnowBall/` и использует относительные пути к WASM и PCK. Специальные заголовки COOP/COEP не нужны. [Инструкция GitHub](https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site)

## Структура и тесты

- `main/`, `contracts/` — загрузка районов, камера, события.
- `game/`, `snow/`, `enemies/` — Щелкунчик, снег и противники.
- `art/`, `levels/`, `ui/`, `translations/`, `audio/` — сцены, оформление, языки и звук.
- `input/` — управление и исходники жестов, `web/` — готовый Web-релиз, `scripts/build_web.sh` — пересборка.
- `tests/`, `.github/workflows/`, `docs/` — тесты, публикация и геоданные.

Из корня проекта выполни:

```sh
godot --headless --path . --import
godot --headless --fixed-fps 60 --path . res://tests/smoke_test.tscn
godot --headless --fixed-fps 60 --path . res://tests/snow_sim_test.tscn
godot --headless --fixed-fps 60 --path . res://tests/enemies_test.tscn
```

Командные документы находятся в [PLAN.md](PLAN.md), [CONTRIBUTING.md](CONTRIBUTING.md) и [dev_docs/STATUS.md](dev_docs/STATUS.md).

## Источники и лицензии

| Ассет | Источник | Лицензия или статус |
|---|---|---|
| Noto Sans Regular и Noto Serif Bold | Google и участники Noto · [Noto Fonts](https://github.com/notofonts) | SIL Open Font License 1.1 · [текст лицензии](ui/fonts/LICENSE.txt) |
| Геоданные двора, парка и общего плана · [двор](docs/karaganda-footprints.geojson), [парк и площадь](docs/karaganda-park.geojson), [общий план](docs/karaganda-overview.geojson) | © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright) | [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/) |
| [Карта проекта](art/karaganda_route.png) и версии [ru](art/karaganda_route_ru.png), [en](art/karaganda_route_en.png), [kk](art/karaganda_route_kk.png) | Картография SnowBall на основе OpenStreetMap | Геоданные ODbL 1.0. Авторское оформление CC BY 4.0 |
| [Фон комнаты](art/room_background.gdshader), снег, частицы, стекло, дерево и тень | Процедурное оформление SnowBall. Фон рисует тёплую комнату, синее окно с городом и снегом, гирлянду и деревянный стол | Код шейдеров MIT. Оригинальная графика CC BY 4.0 |
| Оригинальная геометрия районов, модели персонажей, шар, [эскиз](docs/screen.svg) и оформление карт | SnowBall contributors | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Геоданные OpenStreetMap распространяются по ODbL |
| Код SnowBall | SnowBall contributors | [MIT](LICENSE) |
| Движок Godot | [Godot Engine](https://godotengine.org/license/) | MIT и уведомления о компонентах движка |
| MediaPipe Tasks Vision 0.10.18 | [Google MediaPipe](https://github.com/google-ai-edge/mediapipe/tree/v0.10.18), интеграция сохранена в исходниках | [Apache 2.0 для SDK](https://github.com/google-ai-edge/mediapipe/blob/v0.10.18/LICENSE). Модель исключена из Web-релиза |

При использовании авторской графики укажи «SnowBall contributors, SnowBall» и [ссылку на CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Укажи изменения, если они есть. Для SFX, геоданных, шрифтов и сторонних записей действуют условия, указанные отдельно.

### Нужно уточнить

- Прямые ссылки на три конкретные записи Musopen и подтверждение, что присланные MP3 соответствуют записям из каталога. Для каждой записи оставлена отдельная строка.
- Лицензию весов Hand Landmarker перед включением жестов. В текущем Web-релизе кнопка показывает «Скоро».

## Audio

### Музыка из «Щелкунчика»

Композитор — Пётр Ильич Чайковский. Записи указаны в каталоге под именем «Европейский архив» (European Archive). В игру включены обработанные версии предоставленных MP3. Для всех трёх записей обрезана тишина по краям, сделана петля с перекрытием в 1 с, выровнена громкость и выполнена конвертация в OGG Vorbis.

Присланные MP3 без тегов об исполнителе и правовом статусе. Общий источник для сверки — [Musopen, The Nutcracker (suite), Op. 71a](https://musopen.org/music/2204-the-nutcracker-suite-op-71a/). Прямые ссылки и статус именно этих файлов ещё нужно подтвердить.

| Запись | Раздел игры и файл | Исполнитель в каталоге, источник | Статус записи |
|---|---|---|---|
| Dance of the Sugar Plum Fairy (№ 3) | Меню и двор · [sugar_plum.ogg](audio/music/sugar_plum.ogg) | Европейский архив · `ЗАМЕНИТЬ_ПРЯМОЙ_ССЫЛКОЙ_MUSOPEN_ФЕЯ_ДРАЖЕ` | Заявлен [Public Domain Mark 1.0](https://creativecommons.org/publicdomain/mark/1.0/) |
| Waltz of the Flowers (№ 8) | Парк · [flowers.ogg](audio/music/flowers.ogg) | Европейский архив · `ЗАМЕНИТЬ_ПРЯМОЙ_ССЫЛКОЙ_MUSOPEN_ВАЛЬС_ЦВЕТОВ` | Заявлен [Public Domain Mark 1.0](https://creativecommons.org/publicdomain/mark/1.0/) |
| Russian Dance (Trepak, № 4) | Шахта · [russian_dance.ogg](audio/music/russian_dance.ogg) | Европейский архив · `ЗАМЕНИТЬ_ПРЯМОЙ_ССЫЛКОЙ_MUSOPEN_РУССКИЙ_ТАНЕЦ` | Заявлен [Public Domain Mark 1.0](https://creativecommons.org/publicdomain/mark/1.0/) |

### Эффекты и резервная музыка

Оригинальные синтезированные эффекты и резервная композиция `winter_music.ogg` созданы для SnowBall.

| Файл и источник | Автор | Лицензия |
|---|---|---|
| [button.ogg](audio/button.ogg) | OpenAI Codex для SnowBall | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
| [defeat.ogg](audio/defeat.ogg) | OpenAI Codex для SnowBall | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
| [hero_buried.ogg](audio/hero_buried.ogg) | OpenAI Codex для SnowBall | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
| [hero_caught.ogg](audio/hero_caught.ogg) | OpenAI Codex для SnowBall | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
| [hero_fall.ogg](audio/hero_fall.ogg) | OpenAI Codex для SnowBall | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
| [king_buried.ogg](audio/king_buried.ogg) | OpenAI Codex для SnowBall | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
| [pit_filled.ogg](audio/pit_filled.ogg) | OpenAI Codex для SnowBall | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
| [shake.ogg](audio/shake.ogg) | OpenAI Codex для SnowBall | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
| [snow_flow.ogg](audio/snow_flow.ogg) | OpenAI Codex для SnowBall | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
| [star_win.ogg](audio/star_win.ogg) | OpenAI Codex для SnowBall | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
| [winter_music.ogg](audio/winter_music.ogg) | OpenAI Codex для SnowBall | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
