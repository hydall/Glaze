## Что такое раскладка приложения

[Макет чата](#info/themes-layouts) перестраивает страницу чата HTML-шаблонами.
Раскладка приложения отвечает за всё вокруг чата: панель вкладок, подписи
разделов, нижние панели, карточки ошибок, смену экранов и целые экраны. Эти
экраны написаны на Flutter, а не на HTML, поэтому тема работает с ними на двух
уровнях:

- **Переключатели** выбирают, как выглядят собственные части Glaze: парящая
  или сплошная панель вкладок, подписи заглавными или как написаны и так
  далее.
- **Виджеты темы** — собственные экраны темы. Тема описывает их на небольшом
  языке виджетов, а Glaze рисует их нативно, с персонажами и чатами
  читателя.

Кроме своей, встроенных раскладок у Glaze нет. Как выглядит тема, решает её
файл, так что любой автор может сделать приложение, совсем не похожее на
Glaze, и поделиться им одним файлом темы.

Тема, которая ничего не говорит о раскладке, остаётся в классическом виде
Glaze.

## Объект `app`

В файле темы раскладка приложения лежит в `layout.app`:

```json
{
  "name": "Amber night",
  "accentColor": "#FFB347",
  "layout": {
    "app": {
      "navBar": "bar",
      "transitions": "fade"
    }
  }
}
```

| Ключ | Значения (первое — по умолчанию) | Что меняет |
|------|----------|------------|
| `navBar` | `floating`, `bar` | Панель вкладок на телефоне: парящая стеклянная капсула или сплошная полоса по нижнему краю с активной вкладкой в капсуле. Боковая панель телефона, повёрнутого набок, следует за ней. |
| `headers` | `upper`, `sentence` | Подписи разделов в группах настроек и панелях: заглавными или как написаны, в акцентном цвете. |
| `sheetEdge` | `hairline`, `accent` | Линия вдоль верхнего края нижней панели. |
| `errors` | `strip`, `calm` | Карточки ошибок и окно ошибки: красные с полосой `ERROR` или в цвете ошибки темы, со значком и обычным заголовком. |
| `transitions` | `platform`, `fade` | Как появляется открытый экран. На iOS `fade` не действует: там остаётся переход со свайпом назад. |

Неизвестные ключи и значения при импорте отбрасываются, так что тема,
написанная для более новой версии, всё равно загрузится: то, чего эта версия
не знает, останется классическим.

Экспорт пишет тот же объект как `appLayout` на верхнем уровне пресета, рядом
с остальными полями. Импортируются оба варианта.

В редакторе **Общие → Акцентный цвет → Панель вкладок** переключает
`navBar`. Остальные ключи задаются в файле темы.

## Стиль отдельных экранов

`screens` меняет вид отдельных экранов отдельно от остального приложения.
Ключ — маршрут экрана, значение — что на нём меняется:

```json
"layout": {
  "app": {
    "screens": {
      "/characters": {
        "preset": { "accentColor": "#7FB3FF", "elementOpacity": 1 },
        "app": { "headers": "sentence" }
      },
      "/menu/settings": {
        "preset": { "bgColor": "#000000", "elementBlur": 0 }
      }
    }
  }
}
```

- `preset` принимает значения темы, записанные так же, как на верхнем уровне
  файла темы. Допустимы: `themeMode`, `accentColor`, `uiColor`, `bgColor`,
  `uiTextColor`, `uiTextGrayColor`, `borderColor`, `bgBlur`,
  `elementOpacity`, `elementBlur`, `uiFontWeight`, `uiLetterSpacing`,
  `borderWidth`, `borderOpacity`, `cornerScale`, `noiseOpacity`,
  `noiseIntensity`, `bgNoiseOpacity`, `bgNoiseIntensity`, `bgDim`.
- `app` принимает переключатели из таблицы выше.
- `widget` рисует вместо экрана один из виджетов темы (см. ниже).

Шрифты, фоновая картинка и шаблоны чата общие для всего приложения, поэтому
экран не может их поменять. Экран без записи выглядит как остальное
приложение. Стили не складываются: экран считается от самой темы, а не от
экрана, из которого его открыли.

### Имена экранов

Имя экрана — шаблон его маршрута. Вложенный экран (панель, открытый
редактор) берёт стиль экрана, к которому относится.

| Маршрут | Экран |
|---------|-------|
| `/` | Список чатов |
| `/chat/:charId` | Чат |
| `/characters` | Библиотека персонажей |
| `/character/:charId` | Страница персонажа |
| `/character/:charId/edit` | Редактор персонажа |
| `/tools` | Вкладка «Инструменты» |
| `/tools/api` | Подключения API |
| `/tools/presets` | Пресеты |
| `/tools/lorebooks` | Лорбуки |
| `/tools/personas` | Персоны |
| `/tools/regex` | Регулярные выражения |
| `/menu` | Вкладка «Ещё» |
| `/menu/settings` | Настройки приложения |
| `/menu/themes` | Темы |
| `/menu/about` | О приложении |
| `/t/:page` | Собственные страницы темы (см. ниже) |

## Виджеты темы

Тема может рисовать собственные экраны. Программного кода она нести не
может, поэтому описывает свои виджеты в текстовом формате
[Remote Flutter Widgets](https://pub.dev/packages/rfw) (rfw) — языке
Flutter для деревьев виджетов, которые загружаются во время работы. Glaze
рисует их как обычные виджеты, передаёт им данные читателя и выполняет то,
о чём просят их кнопки.

```json
"layout": {
  "app": {
    "widgets": [
      "import core.widgets;",
      "import glaze;",
      "",
      "widget Chats = GlazeScaffold(",
      "  title: data.strings.title,",
      "  showBack: false,",
      "  body: ListView(children: [",
      "    ...for chat in data.chats:",
      "      ListItem(",
      "        title: chat.characterName,",
      "        subtitle: chat.preview,",
      "        leading: CharacterAvatar(id: chat.characterId, size: 40.0),",
      "        onTap: event \"openChat\" { characterId: chat.characterId, session: chat.index },",
      "      ),",
      "  ]),",
      ");"
    ],
    "screens": { "/": { "widget": "Chats" } },
    "strings": {
      "en": { "title": "Recent" },
      "ru": { "title": "Недавние" }
    }
  }
}
```

| Ключ | Что делает |
|------|------------|
| `widgets` | Исходник виджетов: одна строка или список строк. Не больше 512 КБ. |
| `screens[маршрут].widget` | Рисует этот виджет вместо экрана по маршруту. |
| `pages` | Собственные страницы темы по именам: `{"setup": "SetupPage"}` открывается по адресу `/t/setup`. |
| `slots` | Части оформления Glaze, которые тема рисует сама. Сейчас: `navBar`, панель вкладок на телефоне. |
| `strings` | Строки темы по языкам (`en`, `ru`…). Виджеты получают их как `data.strings` на языке читателя, иначе на английском. |
| `tabs` | Вкладки панели, по порядку (см. ниже). |

Исходник с ошибкой игнорируется целиком: Glaze рисует свои экраны и пишет
ошибку в **Ещё → Журналы и сбои**. Числа-размеры пишутся с точкой (`40.0`), как того
требует rfw.

### Что доступно виджету

Виджет импортирует библиотеки:

- `core.widgets`: раскладка и текст (`Column`, `Row`, `Stack`, `ListView`,
  `GridView`, `Padding`, `Container`, `Text`, `GestureDetector`, `Image`…).
  `Image` показывает картинку, которую тема несёт как `data:` URI; из
  интернета и с диска читателя она ничего не загружает.
- `core.material`: виджеты Material (`Scaffold`, `AppBar`,
  `ElevatedButton`, `Divider`…).
- `glaze`: детали самого Glaze.

| Виджет `glaze` | Аргументы | Что это |
|----------------|-----------|---------|
| `Original` | — | Собственный экран Glaze (или панель вкладок), который заменяет виджет: тема может обернуть его, а не перерисовывать. |
| `Tr` | `key`, `args`, `style`, `textAlign`, `maxLines` | Строка Glaze на языке читателя. |
| `GlazeScaffold` | `title`, `body`, `showBack`, `actions`, `hideHeader` | Экран Glaze с шапкой и фоном. |
| `GlassSurface` | `child`, `radius`, `padding`, `onTap`, `onLongPress` | Стеклянная карточка в стиле темы. |
| `MenuGroup` | `header`, `description`, `items` | Группа настроек. |
| `ListItem` | `title`, `subtitle`, `leading`, `trailing`, `selected`, `onTap` | Строка списка. |
| `CharacterAvatar` | `id`, `size`, `radius` | Картинка персонажа. |
| `PersonaAvatar` | `id`, `size`, `radius` | Картинка персоны. |
| `TextField` | `id`, `hint`, `label`, `value`, `lines`, `onChanged`, `onSubmitted` | Поле ввода. Текст хранится под `id` (см. ниже). |
| `SearchField` | `id`, `hint`, `onSubmitted` | Поле поиска, хранится под `id`, как `TextField`. |
| `GlazeIcon` | `name`, `size`, `color` | Значок по имени: `add`, `back`, `search`, `settings`, `chat`, `chats`, `person`, `people`, `book`, `star`, `heart`, `edit`, `delete`, `image`, `palette`, `api`, `cloud`, `info`, `help`, `home`, `grid`, `list`, `tools`, `magic`, `memory`, `send`, `more`, `menu`, `close`, `check`, `chevron_right` и другие. |
| `TabIcon` | `index`, `size`, `color` | Значок вкладки Glaze с номером `index`. |
| `Spinner` | `size`, `color` | Индикатор загрузки. |

### Данные

| `data.` | Что внутри |
|---------|------------|
| `characters` | Библиотека: `id`, `name`, `creator`, `tags`, `fav`, `updatedAt`. |
| `chats` | Чаты, новые сверху: `sessionId`, `characterId`, `characterName`, `name`, `preview`, `time`, `messages`, `index`. |
| `presets` | Пресеты: `id`, `name`, `author`, `active`. |
| `personas` | Персоны: `id`, `name`, `active` (глобальная персона). |
| `inputs` | Текст каждого поля по его `id`. |
| `matches` | Для каждого поля: `characters`, `chats`, `presets` и `personas`, отфильтрованные по его тексту. |
| `theme` | Цвета темы: `accent`, `onAccent`, `background`, `surface`, `surfaceHigh`, `text`, `textMuted`, `border`, `error` и `dark`. |
| `route` | Где виджет: `path`, `location`, `params`, `query`. |
| `screen` | `width`, `height`, `wide` (планшет или окно на компьютере), `navHeight` (высота панели вкладок, чтобы оставить под неё место). |
| `strings` | Строки темы. |
| `tabs`, `currentTab` | В слоте `navBar`: у каждой вкладки `index`, `label` и `active`. |

### События

Виджет действует через `event "имя" { ... }`:

| Событие | Аргументы | Что делает |
|---------|-----------|------------|
| `go` | `to` | Открывает маршрут приложения на месте: `/characters`, `/t/setup`. |
| `push` | `to` | Открывает маршрут поверх, с возвратом назад. |
| `back` | — | Закрывает текущую страницу. |
| `openChat` | `characterId`, `session` (необязательно) | Открывает чат с персонажем. |
| `selectPreset` | `id` | Делает пресет активным (и выключает Студию). |
| `selectPersona` | `id` | Делает персону глобальной; без `id` снимает её. |
| `clearInput` | `id` | Очищает поле. |
| `selectTab` | `index` | В слоте `navBar`: переключает вкладку. |

Маршруты — только пути внутри приложения. Виджет не может открывать
веб-страницы, читать файлы или менять настройки: он показывает то, что дал
Glaze, и просит Glaze перейти куда-то.

### Поля и поиск

Поле хранит текст под своим `id`. Glaze отдаёт его обратно как
`data.inputs.<id>`, а списки, отфильтрованные по нему, — как
`data.matches.<id>`: поиск идёт по именам, тегам, авторам и последним
сообщениям без учёта регистра. Пустое поле подходит под всё.

```
widget Library = Column(children: [
  SearchField(id: "q", hint: "Поиск"),
  Expanded(child: ListView(children: [
    ...for c in data.matches.q.characters:
      ListItem(
        title: c.name,
        leading: CharacterAvatar(id: c.id, size: 40.0),
        onTap: event "openChat" { characterId: c.id },
      ),
  ])),
]);
```

Пресеты и персоны выбираются так же:

```
...for p in data.personas:
  ListItem(
    title: p.name,
    leading: PersonaAvatar(id: p.id, size: 32.0),
    selected: p.active,
    onTap: event "selectPersona" { id: p.id },
  ),
```

### Свои вкладки

`tabs` заменяет вкладки панели. Каждая — вкладка Glaze (`chats`,
`characters`, `tools`, `menu`) или одна из `pages` темы, с необязательными
`label` (строка темы или просто текст) и `icon` (имя для `GlazeIcon`).
Тема перечисляет от 2 до 6 вкладок, страниц среди них не больше 4;
вкладки Glaze, которых нет в списке, с панели скрываются.

```json
"pages": { "setup": "SetupPage" },
"tabs": [
  { "glaze": "chats" },
  { "page": "setup", "label": "setup", "icon": "tools" },
  { "glaze": "menu", "label": "Ещё" }
]
```

На компьютере боковая панель остаётся навигацией Glaze.

### Панель вкладок

```json
"slots": { "navBar": "Tabs" }
```

```
widget Tabs = Row(children: [
  ...for tab in data.tabs:
    Expanded(child: GestureDetector(
      onTap: event "selectTab" { index: tab.index },
      child: Column(mainAxisSize: "min", children: [
        TabIcon(index: tab.index),
        Text(text: tab.label),
      ]),
    )),
]);
```

## Цвета — отдельно

Раскладка решает формы и расположение, а не цвет. Для сплошного плоского
вида сочетайте `navBar: "bar"` с этими полями пресета
(см. [Файл темы](#info/themes-json)):

| Поле | Значение | Зачем |
|------|----------|-------|
| `elementOpacity` | `1` | Сплошные карточки и панели вместо стекла. |
| `elementBlur` | `0` | Без размытия под ними. |
| `noiseOpacity`, `bgNoiseOpacity` | `0` | Без зерна. |
| `uiFontMode` | `geist` | Geist — встроенный открытый шрифт с кириллицей. |

## Скрытые функции

Какие части приложения вообще видны, тема не решает. Это выбор читателя в
**Ещё → Функции** или на шаге настройки в онбординге.
