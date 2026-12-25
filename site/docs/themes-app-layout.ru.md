## Что такое раскладка приложения

[Макет чата](#info/themes-layouts) перестраивает страницу чата HTML-шаблонами.
Раскладка приложения отвечает за всё вокруг чата: панель вкладок, подписи
разделов, нижние панели, карточки ошибок, смену экранов и целые экраны. Эти
экраны написаны на Flutter, а не на HTML, поэтому тема работает с ними на трёх
уровнях:

- **Переключатели** выбирают, как выглядят собственные части Glaze: парящая
  или сплошная панель вкладок, подписи заглавными или как написаны и так
  далее.
- **Элементы** перерисовывают отдельные части, например строку настроек или
  кнопку, сразу везде.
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
| `appBar` | `glass`, `flat` | Шапка экранов Glaze: парящая стеклянная полоса со скруглёнными углами или простая полоса на фоне со стрелкой назад, крупным заголовком и действиями справа. |
| `groups` | `cards`, `quiet` | Группы настроек везде: каждая карточкой или тихими строками на фоне с бледной линией между ними, значками в акцентном цвете и более лёгкими заголовками. |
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

## Перерисовать отдельные элементы

`elements` заменяет части интерфейса Glaze вашими виджетами везде, где они
встречаются. Нарисуйте строку один раз, и она появится на всех экранах
настроек и во всех панелях: сами экраны перерисовывать не нужно. Виджеты
пишутся на языке из раздела «Виджеты темы» ниже.

```json
"layout": { "app": {
  "widgets": "layout/widgets.rfwtxt",
  "elements": { "group": "Group", "row": "Row1" },
  "screens": { "/menu/settings": { "elements": { "row": "glaze" } } }
} }
```

| Элемент | Что это | `data.element` | Части | События |
|---|---|---|---|---|
| `appBar` | Шапка любого экрана | `title`, `back` | `leading`, `title`, `actions` (список) | `back`, `title` |
| `group` | Группа настроек | `header`, `description`, `caption`, `nested`, `framed` | `icon`, `help`, `trailing`, `items` (список) | — |
| `subheader` | Подзаголовок внутри группы | `label` | — | — |
| `row` | Строка группы настроек | `label`, `subtitle`, `value` | `icon`, `badge`, `trailing` | `tap` |
| `switchRow` | Строка с переключателем | `label`, `description`, `value`, `enabled` | `include`, `help`, `switch` | `change` |
| `switch` | Сам переключатель | `value`, `enabled` | — | `change` |
| `listItem` | Строка списка пресетов, API или памяти | `title`, `subtitle`, `selected`, `framed` | `leading`, `content`, `badge`, `trailing` | `tap`, `longPress` |
| `button` | Кнопка | `label`, `tone` (`primary`, `neutral`, `destructive`), `busy`, `expand`, `enabled` | `icon` | `tap` |
| `tabs` | Полоска вкладок внутри экрана | `style` (`pill`, `underline`), `current`, `tabs` (`index`, `label`, `active`) | `icons` (список) | `select {index}` |
| `error` | Карточка ошибки | `label`, `message` | — | `copy` |

```
widget Row1 = Tap(
  onTap: event "tap" {},
  child: Padding(padding: [16.0, 12.0], child: Row(children: [
    Part(name: "icon", size: 20.0, color: data.theme.accent),
    SizedBox(width: 12.0),
    Expanded(child: Text(text: data.element.label)),
    Text(text: data.element.value),
    Part(name: "trailing"),
  ])),
);

widget Group = Column(crossAxisAlignment: "stretch", children: [
  Text(text: data.element.header),
  ...for i in data.element.items:
    Container(
      margin: [0.0, 4.0],
      color: data.theme.surfaceHigh,
      child: Part(name: "items", index: i.index),
    ),
]);
```

- `Part` ставит часть, которую Glaze передал элементу: иконку, переключатель,
  строки группы. Список без `index` выводится столбцом; чтобы расставить части
  по одной, пройдите по `data.element.<список>` (`index`, `first`, `last`).
  `size` и `color` меняют вид иконки. `data.element.has.<часть>` истинно для
  тех частей, которые есть.
- `nested` — группа внутри другой карточки, `framed` — внутри окна или боковой
  панели на компьютере: свой фон там не нужен. `caption` — мелкий заголовок
  цветом акцента.
- Кроме событий из таблицы, элемент может отправить любое событие из раздела
  «События» ниже.
- Элемент читает `theme`, `strings`, `vars` и `screen`, но не списки
  библиотеки.
- `Original` рисует обычный вид Glaze, так что элемент можно обернуть, а не
  рисовать заново.
- `appBar` высотой 56 занимает всю строку от края до края. Задайте ему фон:
  содержимое прокручивается под ним.
- `screens[маршрут].elements` меняет элементы на одном экране; `"glaze"`
  возвращает вид Glaze.

Незнакомый элемент отбрасывается, а элемент с виджетом, которого нет в
исходнике, сохраняет вид Glaze.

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
- `elements` перерисовывает на нём элементы (см. выше).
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
| `widgets` | Исходник виджетов: одна строка, список строк или, в архиве темы, путь к файлу `.rfwtxt` (или список таких файлов). Не больше 512 КБ. |
| `screens[маршрут].widget` | Рисует этот виджет вместо экрана по маршруту. |
| `pages` | Собственные страницы темы по именам: `{"setup": "SetupPage"}` открывается по адресу `/t/setup`. |
| `slots` | Части Glaze, которые тема рисует сама: `navBar` (панель вкладок на телефоне) и `characterPage` (страница персонажа). |
| `strings` | Строки темы по языкам (`en`, `ru`…). Виджеты получают их как `data.strings` на языке читателя, иначе на английском. |
| `tabs` | Вкладки панели, по порядку (см. ниже). |
| `state` | Собственные значения темы и их начальные варианты (см. «Состояние темы» ниже). |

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
| `Tr` | `key`, `args`, `count`, `style`, `textAlign`, `maxLines` | Строка Glaze на языке читателя. С `count` — в нужной форме множественного числа. |
| `GlazeScaffold` | `title`, `titleWidget`, `body`, `showBack`, `onBack`, `actions`, `hideHeader`, `header`, `flush` | Экран Glaze с шапкой и фоном. `flush` убирает отступы тела. `header: false` не рисует шапку и не оставляет под неё места: тело начинается от верхнего края, поэтому своя шапка оборачивается в `SafeArea`. |
| `GlassSurface` | `child`, `radius`, `padding`, `onTap`, `onLongPress` | Стеклянная карточка в стиле темы. |
| `MenuGroup` | `header`, `description`, `items` | Группа настроек. |
| `ListItem` | `title`, `subtitle`, `leading`, `trailing`, `selected`, `onTap` | Строка списка. |
| `CharacterAvatar` | `id`, `size`, `radius` | Картинка персонажа. |
| `PersonaAvatar` | `id`, `size`, `radius` | Картинка персоны. |
| `TextField` | `id`, `hint`, `label`, `value`, `lines`, `bare`, `autofocus`, `style`, `onChanged`, `onSubmitted` | Поле ввода. Текст хранится под `id` (см. ниже). `bare` рисует его без рамки. |
| `SearchField` | `id`, `hint`, `onSubmitted` | Поле поиска, хранится под `id`, как `TextField`. |
| `GlazeIcon` | `name`, `size`, `color`, `shadow` | Значок по имени: `add`, `back`, `search`, `settings`, `chat`, `chats`, `person`, `people`, `book`, `star`, `heart`, `edit`, `delete`, `image`, `palette`, `api`, `cloud`, `info`, `help`, `home`, `grid`, `list`, `tools`, `magic`, `memory`, `send`, `more`, `menu`, `close`, `check`, `chevron_right`, `filter`, `sort`, `folder`, `casino`, `select_all`, `variations`, `history`, `pin`, `tag`, `play` и другие. |
| `TabIcon` | `index`, `size`, `color` | Значок вкладки Glaze с номером `index`. |
| `Spinner` | `size`, `color` | Индикатор загрузки. |
| `CharacterQuery` | `folder`, `favOnly`, `sort`, `dir`, `search`, `builder` | Библиотека, отфильтрованная и отсортированная, как на экране персонажей (см. ниже). |
| `CharacterCover` | `id`, `width`, `full`, `fallback` | Арт персонажа во всю ячейку или плашка цвета карточки с первой буквой имени. `full` берёт сам арт, а не миниатюру; `fallback: false` без арта не рисует ничего. |
| `FittedText` | `text`, `style`, `maxLines`, `minSize`, `growSize` | Текст, который уменьшается, чтобы влезть в строки, как имена на карточках. |
| `Marquee` | `text`, `style`, `inset`, `lines`, `reducedMotionLines` | Текст стоит на месте, пока влезает в `lines` строк (по умолчанию 1), иначе бежит. При ограничении анимаций переносится. |
| `Fmt` | `text`, `args`, `style`, `maxLines`, `textAlign` | Текст с подставленными `{0}`, `{1}`… (из списка) или `{name}` (из словаря). |
| `Pager` | `children`, `ids` и `current` (или `index`), `swipe`, `onChanged` | Страницы рядом. Свайп сообщает страницу, на которой остановился, как `value`; новый `current` прокручивает туда. |
| `Tap` | `child`, `onTap`, `onLongPress`, `radius` или `borderRadius` | Нажатие с волной, которое сохраняет стиль текста вокруг. Правый клик считается долгим нажатием. |
| `IconButton` | `icon`, `size`, `color`, `tooltip`, `onPressed` | Круглая кнопка-значок. |
| `Fab` | `label`, `icon`, `onTap` | Плавающая кнопка добавления. |
| `ActionButton` | `icon`, `label`, `tone` (`primary`, `neutral`), `expand`, `onTap` | Кнопка в стиле Glaze. |
| `SelectionBar` | `count`, `allSelected`, `onCancel`, `onSelectAll`, `onMore` | Панель, пока выбраны персонажи. |
| `MenuItem` | `label`, `icon`, `subtitle`, `value`, `trailing`, `onTap` | Строка `MenuGroup`. |
| `MenuSwitch` | `label`, `description`, `value`, `onChanged` | Строка с переключателем; `onChanged` получает новое `value`. |
| `Find` | `list`, `key`, `value`, `fields`, `builder` | Первый элемент `list`, у которого `key` (по умолчанию `id`) равен `value`. Builder получает `found`, `index` и `item` с перечисленными `fields`. |
| `IfEqual` | `a`, `b`, `then`, `otherwise` | `then`, если `a` равно `b`, иначе `otherwise`. |
| `IfEmpty` | `value`, `then`, `otherwise` | `then`, если `value` нет, это пустой текст или пустой список, иначе `otherwise`. |
| `CharacterBio` | `text`, `panel`, `style` | Заметки автора как markdown; HTML переводится. `panel` рисует под ними тёмную плашку JanitorAI. |
| `Collapsible` | `child`, `maxHeight`, `color` | Держит содержимое в `maxHeight` с затуханием, стрелка под ним раскрывает. Если всё влезает, раскрывать нечего. |
| `AnimatedSize` | `child`, `duration` | Плавно меняет размер под содержимое. |
| `FadeMask` | `child`, `colors`, `stops`, `begin`, `end` | Растворяет содержимое по прозрачности цветов градиента. |
| `SelectableText` | `text`, `style` | Текст, который можно выделить и скопировать. |
| `ScrollWithBar` | `child`, `bar`, `from`, `to` | Прокручиваемая колонка с полосой поверх. Builder полосы получает `progress`: 0, пока прокрутка не дошла до `from`, 1 начиная с `to`. |
| `GalleryQuery` | `id`, `builder` | Картинки персонажа: builder получает `loaded`, `count` и `images` (`index`, `label`). |
| `GalleryTile` | `id`, `index` | Одна картинка галереи. Нажатие открывает просмотр, долгое — её действия. |
| `ChatList` | `search`, `padding`, `row`, `notice` | Чаты, новые сверху; строятся по мере прокрутки (см. ниже). |
| `ChatCover` | `sessionId`, `group` | Арт персонажа чата на всю рамку или плашка с первой буквой имени. `group` показывает оригинал группы, а не вариацию чата. |
| `TypingDots` | `color`, `size` | Три точки, мигающие по очереди: ответ пишется. |
| `MessagePreview` | `text`, `style`, `maxLines` | Сообщение с применёнными жирным, курсивом и цветными метками. |
| `DateText` | `time`, `style` | Время для сегодняшнего дня, месяц и число для этого года, иначе дата. Полная дата — во всплывающей подсказке. |
| `VariationChip` | `name`, `maxWidth` | Имя вариации маленькой плашкой. |
| `Disclosure` | `header`, `child`, `open`, `onLongPress` | Нажатие на заголовок показывает `child` под ним или прячет. Билдер заголовка получает `open`. |
| `BackGuard` | `active`, `onBack`, `child` | Пока `active` (true или непустой текст, например `data.inputs.<id>` поля поиска), системное «назад» вызывает `onBack`, а не уходит с экрана. |
| `AppScreen` | `name`, `title`, `below` | Один из экранов Glaze внутри вашего (см. ниже). |
| `MoreGroup` | `header`, `ids`, `details` | Группа настроек из пунктов «Ещё» Glaze в вашем порядке (см. ниже). |
| `MoreSearch` | `query`, `padding`, `child` | Поиск по пунктам «Ещё» и всем настройкам; пока `query` пуст — `child`. |
| `Catalog` | `query`, `top`, `bottom` | Каталог персонажей Glaze с выбором источника, фильтрами и сортировкой — для своей вкладки «Обзор». `query` ищется через 400 мс после того, как перестал меняться. |

### Данные

| `data.` | Что внутри |
|---------|------------|
| `characters` | Библиотека: `id`, `name`, `creator`, `tags`, `fav`, `groupFav`, `variations`, `hasArt`, `color`, `createdAt`, `updatedAt`. |
| `chats` | Чаты, новые сверху: `sessionId`, `characterId`, `characterName`, `name`, `preview`, `time`, `messages`, `index`. |
| `presets` | Пресеты: `id`, `name`, `author`, `active`. |
| `personas` | Персоны: `id`, `name`, `active` (глобальная персона). |
| `folders` | Папки читателя: `id`, `name`, `count`. |
| `selection` | Выбранные персонажи: `active`, `ids`, `count`. |
| `chatSelection` | Выбранные чаты: `active`, `ids`, `count`. |
| `vars` | Собственное состояние темы (см. ниже). |
| `inputs` | Текст каждого поля по его `id`. |
| `matches` | Для каждого поля: `characters`, `chats`, `presets` и `personas`, отфильтрованные по его тексту. |
| `theme` | Цвета темы: `accent`, `onAccent`, `background`, `surface`, `surfaceHigh`, `text`, `textMuted`, `border`, `error`, `surfaceContainer`, `surfaceHighest`, `accentDeep`, `accentSoft` (акцент на 16%, для выделенной строки), `outline` и `dark`. |
| `route` | Где виджет: `path`, `location`, `params`, `query`. |
| `screen` | `width`, `height`, `wide` (планшет или окно на компьютере), `navHeight` (высота панели вкладок, чтобы оставить под неё место), `fabClearance` (место под панель вкладок и плавающую кнопку), `size` (`compact` до 600, `medium` до 840, `expanded`), `top` и `bottom` (системные панели или ручка листа, от которых надо отступить). |
| `strings` | Строки темы. |
| `tabs`, `currentTab` | В слоте `navBar`: у каждой вкладки `index`, `label` и `active`. |

### События

Виджет действует через `event "имя" { ... }`:

| Событие | Аргументы | Что делает |
|---------|-----------|------------|
| `go` | `to`, `params`, `query` | Открывает маршрут приложения на месте: `/characters`, `/t/setup`. Части `:name` в `to` берутся из `params`. |
| `push` | `to`, `params`, `query` | Открывает маршрут поверх, с возвратом назад. |
| `back` | — | Закрывает текущую страницу. |
| `openChat` | `characterId`, `session` (необязательно) | Открывает чат с персонажем. |
| `selectPreset` | `id` | Делает пресет активным (и выключает Студию). |
| `selectPersona` | `id` | Делает персону глобальной; без `id` снимает её. |
| `clearInput` | `id` | Очищает поле. |
| `selectTab` | `index` | В слоте `navBar`: переключает вкладку. |
| `set` | `key` и `value` или `values` | Меняет состояние темы. Без значения возвращает начальное. |
| `toggle` | `key`, `values` (необязательно) | Переключает да/нет или ставит следующее из `values`. |
| `do` | `events`: список `{event, args}` | Выполняет несколько событий по порядку. `value`, добавленное виджетом, передаётся каждому. |
| `menu` | `title`, `items`: список `{label, icon, danger, event, args}` | Открывает меню снизу; строка выполняет своё событие. |
| `sheet` | `widget`, `title` | Открывает виджет темы в нижней панели. |
| `toast` | `text` | Показывает короткое сообщение. |
| `openCharacter` | `id` | Открывает карточку персонажа (или его вариации). |
| `openRandom` | `ids` | Открывает случайного из `ids`. |
| `editCharacter`, `characterVariations`, `updateFromFile` | `id` | Редактирует персонажа, показывает его вариации, обновляет из файла. |
| `addCharacter`, `createCharacter`, `importCharacter`, `importUrl` | — | Меню добавления Glaze или один из его пунктов. |
| `createFolder` | — | Спрашивает имя и создаёт папку. |
| `renameFolder`, `deleteFolder` | `id` | Переименовывает или удаляет папку (с подтверждением). |
| `toggleFavorite`, `addToFolder`, `exportCharacters`, `hideCharacters`, `deleteCharacters`, `characterActions` | `ids` | Действует на этих персонажей, переспрашивая там же, где Glaze. `characterActions` открывает меню Glaze для них. |
| `removeFromFolder` | `ids`, `folder` | Убирает их из папки. |
| `viewCharacterArt` | `id` | Показывает арт на весь экран. |
| `setGroupFavorite` | `id`, `value` | Добавляет персонажа с вариациями в избранное или убирает. |
| `openGallery`, `addImage` | `id` | Открывает все картинки персонажа или добавляет новую. |
| `viewImage` | `id`, `index` | Открывает картинку на весь экран. |
| `sessionActions` | `characterId`, `sessionId` | Экспорт, переименование или удаление чата. |
| `selectChat` | `id` | Добавляет чат в выбор или убирает из него. Первый начинает выбор, последний его заканчивает. |
| `clearChatSelection` | — | Заканчивает выбор чатов. |
| `chatActions` | `ids` | Экспорт, переименование или удаление этих чатов. |
| `groupActions` | `sessionId` | Меню персонажа чата: новый чат или редактирование. |
| `refreshChats` | — | Заново загружает список чатов (после ошибки). |
| `select`, `selectOnly`, `clearSelection` | `ids` | Добавляет к выбору (переключая), заменяет выбор или снимает его. |

Маршруты — только пути внутри приложения. Виджет не может открывать
веб-страницы, читать файлы или менять настройки: он показывает то, что дал
Glaze, и просит Glaze что-то сделать. Id проверяются: событие про
несуществующего персонажа или папку ничего не делает.

### Состояние темы

Сам виджет не может хранить значения между экранами. Тема перечисляет свои
значения и их начальные варианты в `state`, читает их как `data.vars` и
меняет событиями `set` и `toggle`:

```json
"state": { "libTab": "", "libSort": "date", "libSearch": false }
```

```
IconButton(icon: "search", onPressed: event "toggle" { key: "libSearch" }),
Pager(
  ids: ["", "__favorites__", ...for f in data.folders: f.id],
  current: data.vars.libTab,
  onChanged: event "set" { key: "libTab" },
  children: [...],
),
```

Значения — текст (до 200 символов), числа или да/нет, не больше 64.
Они живут до закрытия приложения и сбрасываются, когда читатель выбирает
другую тему.

### Библиотека персонажей

`CharacterQuery` отдаёт своему `builder` библиотеку так, как её показывает
экран персонажей Glaze: одна карточка на группу вариаций, с фильтром и
сортировкой.

| Аргумент | Значения |
|----------|----------|
| `folder` | `id` папки, `"__favorites__"` или пусто для всех. |
| `favOnly` | Только избранные. |
| `sort` | `name`, `date`, `lastChat`. |
| `dir` | `asc`, `desc`. |
| `search` | Текст для поиска. |

Builder получает `items` (как `data.characters`, плюс `selected`), `ids`,
`count`, `empty` и `allSelected`:

```
CharacterQuery(
  folder: "",
  sort: data.vars.libSort,
  builder: (q) => GridView(
    gridDelegate: { type: "maxCrossAxisExtent", maxCrossAxisExtent: 200.0, childAspectRatio: 0.6667 },
    children: [
      ...for c in q.items:
        Tap(
          onTap: event "openCharacter" { id: c.id },
          onLongPress: event "select" { ids: [c.id] },
          child: CharacterCover(id: c.id),
        ),
    ],
  ),
),
```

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

### Страница персонажа

```json
"slots": { "characterPage": "CharacterPage" }
```

Лист, который библиотека открывает для персонажа, рисует `CharacterPage`
вместо страницы Glaze, в том же листе. Превью из каталога остаются
собственными. Виджет получает `data.character`: то же, что
`data.characters` даёт для этого персонажа, и

| Поле | Что внутри |
|------|------------|
| `bio` | Заметки автора, для `CharacterBio`. |
| `nameLong` | Имя длиннее 40 символов. |
| `variationLabel` | Имя этой вариации, если есть другие, иначе пусто. |
| `hidden`, `tagCount` | Скрыт ли из библиотеки; сколько тегов. |
| `historyReady` | Чаты загрузились. До этого «нет чатов» было бы догадкой. |
| `chatCount`, `sessions`, `moreSessions` | Последние пять чатов: `sessionId`, `index`, `title`, `preview`, `time`, `timeAgo`, `messages`, `generating`, `unread`; и есть ли ещё. |
| `prompts` | Каждое заполненное поле промпта: `key`, `label` (строка Glaze для `Tr`), `text`. |
| `firstMessages`, `firstMessageCount` | Приветствия с номерами, как в редакторе (`number`, `text`). |
| `hasPrompts` | Есть хоть один промпт или приветствие. |

События страницы:

| Событие | Аргументы | Что делает |
|---------|-----------|------------|
| `resumeChat` | — | Открывает последний чат или начинает первый. |
| `newChat` | — | Начинает ещё один чат. |
| `openSession` | `index` | Открывает этот чат. |
| `allChats` | — | Показывает все чаты на выбор. |
| `importChat` | — | Импортирует файл чата. |
| `characterMenu` | — | Меню Glaze для персонажа: экспорт, обновление, скрытие, удаление… |
| `editCharacter` | — | Открывает редактор поверх страницы. |

Что раскрывается и сворачивается, виджеты держат в своём маленьком
состоянии, как позволяет rfw: `widget Section { open: false } = ...` и
`onTap: set state.open = switch state.open { true: false, default: true }`.

### Список чатов

`ChatList` отдаёт билдеру `row` по одной записи `entry`: чаты персонажа,
собранные вместе, если читатель группирует чаты по персонажам (это
настройка), иначе один чат. У записи есть `id`, `single`, `count`,
`variations`, `generating`, `unread`, `first` (самый новый её чат) и
`sessions`. У чата — `sessionId`, `characterId`, `characterName`,
`fullName`, `variant`, `title` (его имя или «Чат N»), `preview`, `time`,
`messages`, `index`, `generating`, `unread` и `selected`. Пока показывать
нечего, вместо списка рисуется `notice` с `loading`, `error` и `searching`.

```
ChatList(
  search: data.inputs.chats,
  row: (r) => switch r.entry.single {
    true: ChatRow(chat: r.entry.first),
    default: Disclosure(
      header: (d) => GroupHeader(group: r.entry, open: d.open),
      child: Column(children: [...for s in r.entry.sessions: ChatRow(chat: s)]),
    ),
  },
  notice: (n) => Empty(searching: n.searching),
)
```

Значение билдера читается только по полям (`r.entry`, не `r`), а
собственный `state` rfw нельзя менять из строки, которую сделал билдер:
открытую группу держит `Disclosure`.

### Экраны Glaze внутри ваших

`AppScreen` рисует один из экранов Glaze как часть вашего: `api`,
`presets`, `personas`, `lorebooks`, `regex` или `embeddings`. Пока читатель
не зашёл вглубь (в папку, в редактор), он показывает ваш `title` без кнопки
«назад», а `below` встаёт под его заголовок — для ваших вкладок:

```
switch data.vars.setupTab {
  "api": AppScreen(name: "api", title: data.strings.setup, below: SetupTabs()),
  default: AppScreen(name: "presets", title: data.strings.setup, below: SetupTabs()),
}
```

### Своя вкладка «Ещё»

`MoreGroup` рисует группу настроек из мест, куда ведёт вкладка «Ещё» Glaze:
по id и в том порядке, в каком вы их перечислили: `personas`, `presets`, `api`, `embeddings`, `lorebooks`, `regex`, `stats`, `image-gen`, `ext-blocks`, `plugins`, `appearance`, `settings`, `features`, `providers`, `backups`, `sync`, `guides`, `glossary`, `onboarding`, `logs`, `about`, `community`. Строка открывает
то же, что строка самой Glaze. Пункт выключенной функции пропускается, а
опустевшая группа ничего не рисует. `details` выбирает строку под
названием: `summary` (по умолчанию) — активная персона, пресет или тема, где
она есть, `hint` — для чего пункт, `none` — ничего.

`MoreSearch` ищет `query` по этим пунктам и всем настройкам, лучшие
совпадения сверху, отдельным списком; пока `query` пуст, показывает `child`.
Положите туда свои группы — и результаты встанут на их место, когда читатель
начнёт печатать:

```
MoreSearch(
  query: data.inputs.more,
  child: ListView(children: [
    MoreGroup(header: "Ролевая игра", ids: ["personas", "presets", "lorebooks"]),
    MoreGroup(header: "Справка", ids: ["glossary", "about"]),
  ]),
)
```

Зарегистрируйте экран для `/menu`, и он заменит вкладку «Ещё».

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
