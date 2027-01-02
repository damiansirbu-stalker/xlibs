Версия: 1.10.2-snapshot (demonized latest)
Changelog: https://github.com/damiansirbu-stalker/xlibs/blob/main/doc/changelog
Health: https://damiansirbu-stalker.github.io/xlibs/health/
JitProfiler: https://damiansirbu-stalker.github.io/xlibs/jitprofiler/
Bugs: https://github.com/damiansirbu-stalker/xlibs/issues
English / По-английски: https://github.com/damiansirbu-stalker/xlibs/blob/main/doc/readme.txt

---
Моды Alife:
  AlifePlus: https://www.moddb.com/mods/stalker-anomaly/addons/alifeplus-v1-0-01
  AlifeTactics: https://www.moddb.com/mods/stalker-anomaly/addons/alifetactics
  AlifeBalance: https://www.moddb.com/mods/stalker-anomaly/addons/alifebalance
  AlifeGuard: https://www.moddb.com/mods/stalker-anomaly/addons/alifeguard-1001
Моды Diegetic:
  DiegeticControl: https://www.moddb.com/mods/stalker-anomaly/addons/diegeticcontrol
  DiegeticAmbience
  DiegeticDread
Инструменты:
  JitProfiler: https://www.moddb.com/mods/stalker-anomaly/addons/jitprofiler
Библиотеки:
  xlibs: https://www.moddb.com/mods/stalker-anomaly/addons/xlibs-1001
Движки:
  X-Ray Monolith: https://github.com/themrdemonized/xray-monolith/pulls?q=is%3Apr+author%3Adamiansirbu+is%3Amerged
  OpenXRay: https://github.com/OpenXRay/xray-16/pulls?q=is%3Apr+author%3Adamiansirbu+is%3Amerged
  IX-Ray: https://github.com/ixray-team/ixray-1.6-stcop/commits/develop?author=damiansirbu
Зависимые моды:
  COMPASS: https://github.com/Crimento/COMPASS
  Nemesis Spawn System: https://github.com/SirEndet/Nemesis-Spawn-System
  Word of Mouth: https://www.moddb.com/mods/stalker-anomaly/addons/word-of-mouth
Интеграции:
  Warfare (erepb): https://www.moddb.com/mods/stalker-anomaly/addons/warfare-alife-overhaul-new
  Homestead: https://www.moddb.com/mods/stalker-anomaly/addons/homestead-stalker-settlement-builder
  Stealth Overhaul: https://github.com/Alex-leon1594/Stealth_Overhaul_Reworked
  TALKER: https://www.moddb.com/mods/stalker-anomaly/addons/talker-ai-powered-npc-dialogue-beta
  Factions of the Zone: https://github.com/devinhorowitz/factionsofthezone
  Anomaly Radios Extended: https://www.moddb.com/mods/stalker-anomaly/addons/anomaly-radios-extended-full-remaster-152
Сотрудничество:
  xAGNA: https://www.moddb.com/mods/stalker-anomaly/addons/xagna

[ Hero image: xlibs-hero.gif - мод работает с xlibs и без него ]

Мои работы бесплатны и открыты, входят в большинство модпаков и интегрируются с известными проектами.
Организованная группа копирует мои работы, клевещет на меня, выдаёт себя за меня и устраивает ревью-бомбинг на всех площадках.
Помочь можно отзывом, оценкой, грамотным баг-репортом или кофе на Ko-fi: https://ko-fi.com/damiansirbu

xlibs - это набор инструментов моддера для того, что обычно нужно модам Anomaly.
Он покрывает запросы к сущностям, операции над отрядами, логику смартов, работу с тайниками, логирование, профилирование, системы событий и структуры данных.

Дизайн API вырос из обратной разработки движка X-Ray и внутренностей Anomaly, сверенный с приёмами лучших моддеров как европейской, так и русской традиций моддинга STALKER.
Каждая функция оборачивает причуды движка, защищает от nil и обрабатывает крайние случаи, которые иначе каждому моду пришлось бы решать в одиночку.

Чистый Lua, где возможно. Никакой зависимости от движка без необходимости. Никакого центрального загрузчика. Движок сам подгружает скрипты при первом обращении. Вызовите xlog.get_logger() или xsquad.find_squads(), и оно работает.

Возможности:

A-Life:
  xsquad       Поиск отрядов, скриптовое управление, освобождение, преследование, итерация
  xsmart       Запросы к смартам, определение фракций, вместимость, прибытие, захват, раздача работ
  xstash       Обнаружение тайников, обыск, наполнение, фильтрация предметов
  xlevel       Запросы по уровню и карте, игровое время, названия локаций, проверка вершин
  xdata        Нескриптуемые таблицы NPC и отрядов (торговцы, механики, сюжетные персонажи)

Бой:
  xcombat      Примитивы боевого ИИ: захват GOAP, движковые бинды прицела/зрения/огня на NPC, чтения укрытий и линии видимости

Сущности и предметы:
  xcreature    Опознание существ, проверки типов, переведённые имена, денежные примитивы
  xobject      Разрешение серверного объекта и онлайнового игрового объекта из любого ввода
  xactor       Порции инфо об акторе, собеседник и торговый партнёр, запросы состояния
  xinventory   Категоризация предметов (уровень патронов и совместимость обвесов на NPC), семантика слотов, конфиг патронов, жизненный цикл предметов, проверка совместимости и установка обвесов, примитивы политики LTX (загрузка + классификация + итерация излишков)

Утилиты:
  xtable       Подсчёт, перемешивание, сортировка, объединение и вычитание множеств
  xttltable    Хранилище ключ-значение с TTL, скользящий оконный счётчик, token bucket, FIFO-кэш
  xmath        Случайная выборка и частичное перемешивание
  xslice       Итерация по массиву с нарезкой по кадрам
  xstring      Интерполяция строк с плейсхолдерами {key}
  xtime        Аккумулятор игровых секунд (обёртка над движковым game_time())
  xconst       Сентинел-константы движка X-Ray (недопустимый ID сущности, недопустимый ID вершины уровня)

Диагностика:
  xlog         Буферизованное файловое логирование с управлением сессиями и ограничением размера
  xprofiler    Микросекундное профилирование кода через движковый profile_timer
  xtrace       Генерация trace ID для отслеживания запросов между модулями
  xinspect     Глубокая инспекция таблиц и userdata, определение движковых типов

Эффекты:
  xpp          Обёртка постпроцесс-эффекторов (аллокатор слотов, сглаженный движком фактор, API дескрипторов, 35 проверенно-безопасных путей .ppe)
  xsound       Обёртка звука (одиночные звуки, зацикленные дескрипторы, лерп громкости) плюс движковые швы трассировки/вето для эмбиент-подложки и музыки уровня (движковый PR #644)

Фреймворк:
  xbus         Шина событий pub/sub (прямая доставка, ошибки остаются видимыми)
  xevent       Перехват функций в рантайме для синтетических колбэков
  xpda         Сообщения КПК и метки на карте (отряд и сущность)
  xmcm         Комплект конфига MCM (предзаполненная таблица, геттер, загрузчик)
  xcui         Блоки игрового интерфейса: окно, собранное по своей разметке, цвета, списки строк и точная форма рамки на любом экране
  xchange      Реестр миграций сохранений в стиле Liquibase, каждый changeset выполняется один раз на сохранение
  xnet         HTTP(S)-запросы из Lua через winhttp.dll, который есть в Windows и Wine, без своего exe и dll

Требования:
Anomaly 1.5.3
Modded exes: themrdemonized 20250908 или новее, либо AOEngine v0.5.2 или новее. Полный набор возможностей требует последней сборки demonized. Возможность, которой нужна более новая сборка, неактивна или работает в урезанном виде на старых exe.

Настройка:
Настройка не нужна. При первой загрузке сохранения в каждом запуске игры каждый мой мод во время экрана загрузки спрашивает у GitHub, вышла ли новая версия.
Новая версия показывается внизу страницы MCM этого мода. «Проверять обновления при запуске» во вкладке «Разработка» мода выключает его проверку, а кнопка «Проверить обновление» спрашивает сразу.
GitHub видит ваш IP-адрес и названия проверяемых модов. Каждый запрос несёт только название мода и слово xlibs, без данных сохранения, настроек и имени игрока.

Совместимость:
Сосуществует со всем. Чистая библиотека без собственного геймплея.
На старте игры работают только xlog (колбэки сброса при сохранении и смене уровня плюс периодический таймер сброса) и проверка обновлений, всё остальное спит, пока мод его не вызовет.

Как это сделано:

Хотя всё началось с работ Demonized, Alundaio и Tronex, текущий код и подходы оригинальны, наработаны обратной разработкой X-Ray и почерпнуты из известнейших библиотек Lua и системных библиотек.
Дизайн - строгая инверсия управления. Каждый модуль - это состояние плюс обработчики, а вызывающая сторона связывает их в своей точке композиции.
Он работает на правильных структурах данных: ограничитель частоты на token bucket, кэш на кольцевом буфере, скользящий оконный счётчик, TTL-карты и кооперативный планировщик.
Рейкастинг и математика дистанций написаны вручную и проверены вживую, а сентинелы движка взяты прямо из C++-заголовков X-Ray.
Боевые примитивы работают на моих собственных изменениях движка: прицел, зрение, огонь и гейты выбора цели на каждого NPC, вписанные в xray-monolith и влитые в exe от demonized.
Он использует движок и никогда не переписывает его. Обёртка стоит ровно того bridge-вызова, который она оборачивает, и ни одно решение не принимается каждый кадр.
Он содержит механизмы движка, общие для модов, реализованные один раз, здесь: та же защита, дистанции, чтения фракций и боевые чтения для всех, а свою политику каждый мод держит сам.
Профилируется постоянно с помощью JitProfiler, нативного для движка профилировщика. Ручные тесты идут на неоптимизированных, однопоточных exe.
Каждый коммит прогоняет весь конвейер локально и в CI: luacheck, сборку Selene, скомпилированную для STALKER с флагами, которых нет в публичной сборке, и тест загрузки, гоняющий каждый скрипт против заглушек движка.
Слои правил затем проверяют защиту от вылетов, стоимость горячих путей, корректность движка, сложность, архитектурные контракты, безопасность и документацию.
Он лежит прямо на X-Ray и не зависит ни от одного мода. Каждый другой мод зависит от него.
Конвейер проверяет каждый мод, построенный на xlibs, включая моды других авторов, против реального экспортируемого API.
Потребитель, который всё ещё вызывает удалённый символ, валит сборку раньше, чем поломка попадёт в какой-либо релиз.

Этот конвейер работает на каждом коммите и публикует то, что находит. Заголовок ссылается на живую страницу здоровья и захват JitProfiler реальной стоимости CPU и памяти этого мода.

Благодарности:
Altogolik помог поддержкой, идеями и исходными материалами.
Иконки: Tabler Icons (https://tabler.io/icons), по лицензии MIT:
  MIT License

  Copyright (c) 2020-2026 Paweł Kuna

  Permission is hereby granted, free of charge, to any person obtaining a copy
  of this software and associated documentation files (the "Software"), to deal
  in the Software without restriction, including without limitation the rights
  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
  copies of the Software, and to permit persons to whom the Software is
  furnished to do so, subject to the following conditions:

  The above copyright notice and this permission notice shall be included in all
  copies or substantial portions of the Software.

  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
  SOFTWARE.

Использование и лицензия:
  Вызов функций xlibs из вашего мода: предполагаемое использование, без ограничений.
  Модпаки: разрешено и приветствуется. Сохраняйте файлы readme и лицензии.
  Аддоны, патчи, интеграции: разрешено. Указывайте "xlibs by Damian Sirbu" заметно на странице вашего мода.
  Воспроизведение реализации в другом ПО: не разрешено, даже с указанием авторства.
  Полная лицензия в файле LICENSE и на GitHub.

Диагностика и отчёты:
Каждый релиз проходит тщательную разработку и тестирование, но баги всё равно могут проскользнуть.
Чтобы сообщить о баге, воспроизведите с включённым отладочным логированием и приложите лог мира, где у мода он есть.
Сначала исключите этот мод: воспроизведите с ним выключенным, затем включённым.
Самый чистый тест - этот мод один на ванильной Anomaly с xlibs.
Отправьте трассировки в мою ветку в Discord Anomaly: https://discord.com/channels/456765861953536020/1512539453791670402
Сначала вступите на сервер по приглашению в Discord Anomaly: https://discord.gg/c4RuJNs
Или заведите дефект на GitHub с той же информацией: https://github.com/damiansirbu-stalker/xlibs/issues
Приложите xray.log, лог мода, сборку движка, модлист и порядок загрузки.
Для глубоких технических деталей и механизмов смотрите документацию по архитектуре на GitHub.

Tags: engine-native, performance, save-safe, reverse-engineering, lua-library, systems-library, xray-bridge, modder-api, data-structures, design-patterns, best-practices, logging, profiling, tracing, event-bus
