// Content of the site. Everything user-facing lives here, in both languages,
// so adding a release or a feature never means touching the markup.
//
// Release items are grouped the way the app groups its settings: a short
// caps sub-header and the rows under it.

window.GLAZE = {
  repo: 'hydall/Glaze',

  // Shown until the GitHub API answers (or when it is rate-limited).
  fallbackRelease: {
    tag: 'v26.12.12',
    date: '2026-12-29',
    assets: [
      { name: 'v26.12.12-arm64-v8a.apk', size: 51124155 },
      { name: 'v26.12.12-armeabi-v7a.apk', size: 50578481 },
      { name: 'v26.12.12-linux.pkg.tar.zst', size: 26484868 },
      { name: 'v26.12.12-linux.tar.zst', size: 25367237 },
      { name: 'v26.12.12-windows-setup.exe', size: 42452383 },
      { name: 'v26.12.12-windows.zip', size: 30054313 },
      { name: 'v26.12.12.apk', size: 93470660 },
      { name: 'v26.12.12.ipa', size: 26666360 },
    ],
  },

  devVersion: '26.12.12',

  // Where the Download page's Nightly channel looks for builds.
  nightly: { workflow: 'build-branch.yml', branch: 'nightly' },

  links: {
    github: 'https://github.com/hydall/Glaze',
    // The nightly channel publishes a rolling `nightly` pre-release, which
    // would head the plain list; the filter keeps it to stable releases.
    releases: 'https://github.com/hydall/Glaze/releases?q=prerelease%3Afalse&expanded=true',
    issues: 'https://github.com/hydall/Glaze/issues',
    discord: 'https://discord.gg/jnGhd7p6Ht',
    telegram: 'https://t.me/glazeapp',
    boosty: 'https://boosty.to/hydall',
    bmc: 'https://buymeacoffee.com/hydall',
    altstore: 'https://altstore.io/',
    license: 'https://www.gnu.org/licenses/agpl-3.0.html',
  },

  ui: {
    ru: {
      features_title: 'Что умеет Glaze',
      download_title: 'Скачать Glaze',
      download_lead: 'Бесплатно и без аккаунта: понадобится только ключ API вашего провайдера.',
      roadmap_title: 'Как развивался Glaze',
      about_title: 'Кто делает Glaze',
      hero_platforms: 'Android · iOS · Windows · Linux',
      hero_license: 'Открытый код, AGPL-3.0',
      dl_latest: 'Последний релиз',
      status_latest: 'Последний',
      nav_overview: 'Обзор',
      nav_articles: 'Статьи',
      nav_info: 'Информация',
      nav_roadmap: 'Роадмап',
      nav_download: 'Скачать',
      nav_resources: 'Ресурсы',

      articles_title: 'Статьи',
      articles_lead: 'Новости проекта и подробные заметки к релизам.',
      article_latest: 'Последняя статья',
      article_read: 'Читать',
      article_all: 'Все статьи',
      article_back: 'Все статьи',
      article_loading: 'Загружаем статью…',
      article_failed: 'Не удалось загрузить статью.',
      article_not_found: 'Такой статьи нет.',
      article_only_ru: 'Статья доступна только на русском.',
      article_share: 'Скопировать ссылку',
      article_copied: 'Ссылка скопирована',
      kind_changelog: 'Чейнджлог',
      kind_news: 'Новости',

      info_title: 'Информация',
      info_lead: 'Что умеет Glaze, как он выглядит и как писать для него плагины и темы.',
      info_back: 'Вся информация',
      info_loading: 'Загружаем страницу…',
      info_failed: 'Не удалось загрузить страницу.',
      info_not_found: 'Такой страницы нет.',
      info_prev: 'Назад',
      info_next: 'Дальше',
      menu_open: 'Открыть меню',
      menu_close: 'Закрыть меню',

      screenshots_title: 'Как выглядит Glaze',
      screenshots_lead: 'Экраны приложения на телефоне и на ПК. Нажмите на скриншот, чтобы открыть его целиком.',
      shots_phone: 'Телефон',
      shots_desktop: 'ПК',
      shots_platform: 'Устройство',
      shots_close: 'Закрыть',
      shots_prev: 'Предыдущий',
      shots_next: 'Следующий',

      meta_title: 'Glaze: клиент для ИИ ролевых чатов',
      meta_description: 'Glaze это локальный клиент для ИИ ролевых чатов с открытым исходным кодом. Android, iOS, Windows, Linux. Любой OpenAI-совместимый API, совместимость с SillyTavern.',
      tagline: 'Клиент для ИИ ролевых чатов.\nЛокальный, дружественный новичкам, с открытым исходным кодом.',
      btn_download: 'Скачать',
      btn_github: 'GitHub',
      beta: 'BETA',

      glance: [
        ['lock', 'Полностью локально', 'Glaze не использует серверы для хранения и сбора ваших данных. Всё хранится на телефоне. Исключение только одно: облачная синхронизация, если вы сами включите Dropbox или Google Drive.'],
        ['devices', 'Нативно и кроссплатформенно', 'Благодаря Flutter приложение работает и на десктопе, и на мобильных, с адаптивной вёрсткой. Например, десктопный интерфейс можно включить на Android с внешним монитором или на планшете.'],
        ['swap_horiz', 'Совместим с SillyTavern', 'Glaze полностью совместим с отраслевыми стандартами: JSON-пресеты, карточки и персоны. Можно импортировать бэкап SillyTavern и продолжить ролевую игру в Glaze.'],
        ['person_search', 'Библиотека персонажей', 'Ищите и импортируйте персонажей с любимых площадок (Janitor, Chub, DataCat) прямо в Glaze, без сторонних скраперов и ручного скачивания файлов. Закрытых персонажей тоже можно импортировать, а приватные лорбуки из Janitor можно вытаскивать прямо на устройстве.'],
        ['palette', 'Настраиваемый интерфейс', 'Скройте ненужные функции, поменяйте цвета и шрифты, настройте Glaze под себя. А потом поделитесь темами с друзьями одним файлом.'],
      ],
      overview_features_header: 'Возможности',
      overview_features_link: '…и многое другое',

      notice_header: 'Честно о статусе',
      notice_text: 'Glaze в активной разработке: приложение пока нестабильно и может содержать ошибки. Код во многом написан с помощью ИИ-моделей («навайбкожен»). Умерьте ожидания. Баг-репорты приветствуются.',
      notice_report: 'Сообщить об ошибке',

      features_lead: 'Всё, что есть в приложении сейчас.',

      channel_label: 'Канал сборок',
      channel_stable: 'Стабильная',
      channel_nightly: 'Nightly',
      nightly_latest: 'Последний nightly',
      nightly_build: 'Сборка',
      nightly_commits: 'Коммиты',
      nightly_run: 'Запуск в Actions',
      nightly_failed: 'Не удалось получить данные о сборке из GitHub.',
      nightly_failed_short: 'Недоступно',
      dl_loading_short: 'Загрузка…',
      nightly_header: 'Ночные сборки',
      nightly_text: 'Nightly — ветка, на которой ведётся основная разработка: новые функции появляются здесь первыми, но непроверенными. Собираются автоматически со всем, что в работе, поэтому что-то может сломаться — перед установкой сделайте бэкап. Nightly ставится отдельным приложением рядом со стабильной версией и не делит с ней данные. Файлы скачиваются ZIP-архивом. Распакуйте его.',
      dl_how_nightly: {
        android: 'В архиве APK. Распакуйте и откройте его. Приложение появится как «Glaze Nightly».',
        ios: 'В архиве IPA. Поставьте его через AltStore или похожий инструмент, рядом с обычным Glaze.',
        windows: 'В архиве ещё один ZIP с приложением: распакуйте его в отдельную папку и запустите Glaze.exe.',
        linux: 'Внутри пакет выбранного формата. Установите его как обычно.',
      },
      dl_all: 'Все релизы',
      dl_loading: 'Загружаем данные релиза…',
      dl_api_failed: 'Не удалось связаться с GitHub. Показаны ссылки на v26.12.12.',
      dl_missing: 'В этом релизе нет',
      dl_how: {
        android: 'Скачайте APK и откройте его. Разрешите установку из этого источника, если система спросит. Есть универсальная сборка, а также отдельные под arm64 и arm32.',
        ios: 'В App Store приложения нет. Поставьте IPA через AltStore или похожий инструмент для сайдлоада.',
        windows: 'Распакуйте архив в любую папку и запустите Glaze.exe. Установщик не нужен.',
        linux: 'Пакет pacman для Arch или переносимый архив .tar.zst: распакуйте его куда угодно и запустите Glaze. В 0.7 был только .deb.',
      },

      plat_android: 'Android',
      plat_ios: 'iOS',
      plat_windows: 'Windows',
      plat_linux: 'Linux',
      plat_android_sub: 'APK · arm64 · arm32',
      plat_ios_sub: 'IPA · сайдлоад',
      plat_windows_sub: 'ZIP · x64',
      plat_linux_sub: 'pacman · tar.zst',
      asset_universal: 'APK',
      asset_arm64: 'arm64',
      asset_arm32: 'arm32',

      roadmap_lead: '',
      status_planned: 'Планы',
      status_dev: 'В разработке',
      status_alpha: 'alpha',
      status_beta: 'beta',
      release_notes: 'Заметки к релизу',

      about_header: 'О Glaze',
      about_text: [
        'Glaze это клиент для ролевых чатов с языковыми моделями. Подключаете своего провайдера, импортируете персонажа и пишете историю. Сервера Glaze между вами и моделью нет: запросы уходят напрямую провайдеру, а всё остальное хранится на устройстве.',
        'Проект начинался в начале 2026 года как мобильное приложение на Vue и Capacitor. Летом его полностью переписали на Flutter, чтобы телефон и ПК стали полноценными приложениями с общим кодом.',
      ],
      authors_header: 'Разработчики',
      creators_header: 'Создатели',
      credits_header: 'Благодарности',
      credits_presets: 'Пресеты',
      credits_by: 'Автор',
      resources_header: 'Наши ресурсы',
      role_hydall: 'Руководитель проекта, UX/UI дизайнер, программист',
      role_danvitv: 'Бэкенд-архитектор, программист',
      danvitv_until: 'до 0.8.0',
      role_pusyagirrrl: 'Помощь с регексами, плагинами и рендером CSS',
      testers_header: 'Тестеры',
      community_header: 'Сообщество',
      community_join: 'Предлагайте функции, получайте помощь и общайтесь',
      community_support: 'Поддержать проект',
      community_source: 'Исходный код и баг-трекер',
      credit_ref: 'Основано на',
      credit_insp: 'Вдохновлено',
      credit_port: 'Портировано из',
      license_header: 'Лицензия',
      license_text: 'Вы можете свободно использовать, изменять и распространять Glaze на условиях AGPL-3.0. Любые модификации также должны быть доступны под той же лицензией.',


      noscript: 'Для этой страницы нужен JavaScript. Сборки и описание проекта есть на GitHub:',
    },

    en: {
      features_title: 'What Glaze does',
      download_title: 'Get Glaze',
      download_lead: 'Free, no account needed: just an API key from your provider.',
      roadmap_title: 'How Glaze got here',
      about_title: 'Who makes Glaze',
      hero_platforms: 'Android · iOS · Windows · Linux',
      hero_license: 'Open source, AGPL-3.0',
      dl_latest: 'Latest release',
      status_latest: 'Latest',
      nav_overview: 'Overview',
      nav_articles: 'Posts',
      nav_info: 'Info',
      nav_roadmap: 'Roadmap',
      nav_download: 'Download',
      nav_resources: 'Resources',

      articles_title: 'Posts',
      articles_lead: 'Project news and detailed release notes.',
      article_latest: 'Latest post',
      article_read: 'Read',
      article_all: 'All posts',
      article_back: 'All posts',
      article_loading: 'Loading the post…',
      article_failed: 'Could not load the post.',
      article_not_found: 'There is no such post.',
      article_only_ru: 'This post is only available in Russian.',
      article_share: 'Copy link',
      article_copied: 'Link copied',
      kind_changelog: 'Changelog',
      kind_news: 'News',

      info_title: 'Info',
      info_lead: 'What Glaze can do, what it looks like, and how to build plugins and themes for it.',
      info_back: 'All info',
      info_loading: 'Loading the page…',
      info_failed: 'Could not load the page.',
      info_not_found: 'There is no such page.',
      info_prev: 'Previous',
      info_next: 'Next',
      menu_open: 'Open the menu',
      menu_close: 'Close the menu',

      screenshots_title: 'What Glaze looks like',
      screenshots_lead: 'The app on a phone and on a PC. Click a screenshot to see it in full.',
      shots_phone: 'Phone',
      shots_desktop: 'Desktop',
      shots_platform: 'Device',
      shots_close: 'Close',
      shots_prev: 'Previous',
      shots_next: 'Next',

      meta_title: 'Glaze: AI roleplay chat client',
      meta_description: 'Glaze is a local, open-source client for AI roleplay chats. Android, iOS, Windows, Linux. Any OpenAI-compatible API, SillyTavern-compatible.',
      tagline: 'AI roleplay chat client.\nLocal, novice-friendly, open-source.',
      btn_download: 'Download',
      btn_github: 'GitHub',
      beta: 'BETA',

      glance: [
        ['lock', 'Fully local', 'Glaze uses no servers to store or collect your data. Everything is stored on your phone. The only exception is cloud sync, if you decide to sync your data with Dropbox or Google Drive.'],
        ['devices', 'Native and cross-platform', 'Thanks to Flutter, the app runs on both desktop and mobile, responsively. For example, you can use the desktop layout on Android with an external monitor, or on a tablet.'],
        ['swap_horiz', 'SillyTavern-compatible', 'Glaze is fully compatible with industry standards: JSON presets, characters and personas. You can also import your SillyTavern backup and continue your roleplay in Glaze.'],
        ['person_search', 'Character Library', 'Browse and import characters from your favorite platforms (Janitor, Chub, DataCat) straight into Glaze, with no need for scrapers or manual downloads. You can also import private characters and scrape private lorebooks from Janitor right on the device.'],
        ['palette', 'Customizable Interface', 'Hide any feature you do not need, change the colors and fonts, and style Glaze to your liking. Then share your themes with friends in a single file.'],
      ],
      overview_features_header: 'Features',
      overview_features_link: '...and more',

      notice_header: 'Where it stands',
      notice_text: 'Glaze is under heavy development: it is not stable yet and may contain bugs. Much of it was vibecoded with a plethora of AI models. Curb your expectations. Bug reports are welcome.',
      notice_report: 'Report a bug',

      features_lead: 'What the app does today.',

      channel_label: 'Build channel',
      channel_stable: 'Stable',
      channel_nightly: 'Nightly',
      nightly_latest: 'Latest nightly',
      nightly_build: 'Build',
      nightly_commits: 'Commits',
      nightly_run: 'Actions run',
      nightly_failed: 'Could not get build data from GitHub.',
      nightly_failed_short: 'Unavailable',
      dl_loading_short: 'Loading…',
      nightly_header: 'Nightly builds',
      nightly_text: 'Nightly is the branch where main development happens: new features land here first, but untested. Builds are automatic and include everything in progress, so things may break — make a backup first. Nightly installs as a separate app next to the stable one and does not share its data. Files download as a ZIP. Unpack it.',
      dl_how_nightly: {
        android: 'The archive holds an APK. Unpack and open it. The app shows up as "Glaze Nightly".',
        ios: 'The archive holds an IPA. Sideload it with AltStore or a similar tool, next to regular Glaze.',
        windows: 'The archive holds another ZIP with the app: unpack it into its own folder and run Glaze.exe.',
        linux: 'Inside is the package in the chosen format. Install it as usual.',
      },
      dl_all: 'All releases',
      dl_loading: 'Loading release data…',
      dl_api_failed: 'Could not reach GitHub. Showing links for v26.12.12.',
      dl_missing: 'Not in this release',
      dl_how: {
        android: 'Download the APK and open it. Allow installs from this source if the system asks. There is a universal build, plus separate arm64 and arm32 ones.',
        ios: 'Glaze is not on the App Store. Sideload the IPA with AltStore or a similar tool.',
        windows: 'Unpack the archive anywhere and run Glaze.exe. No installer needed.',
        linux: 'A pacman package for Arch, or a portable .tar.zst archive: unpack it anywhere and run Glaze. 0.7 shipped a .deb only.',
      },

      plat_android: 'Android',
      plat_ios: 'iOS',
      plat_windows: 'Windows',
      plat_linux: 'Linux',
      plat_android_sub: 'APK · arm64 · arm32',
      plat_ios_sub: 'IPA · sideload',
      plat_windows_sub: 'ZIP · x64',
      plat_linux_sub: 'pacman · tar.zst',
      asset_universal: 'APK',
      asset_arm64: 'arm64',
      asset_arm32: 'arm32',

      roadmap_lead: '',
      status_planned: 'Planned',
      status_dev: 'In development',
      status_alpha: 'alpha',
      status_beta: 'beta',
      release_notes: 'Release notes',

      about_header: 'About Glaze',
      about_text: [
        'Glaze is a client for roleplay chats with language models. Connect your provider, import a character and write a story. There is no Glaze server between you and the model: requests go straight to your provider, and everything else stays on your device.',
        'It started in early 2026 as a mobile app built on Vue and Capacitor. Over the summer it was rewritten from scratch in Flutter, so that phone and PC are both first-class apps sharing one codebase.',
      ],
      authors_header: 'Developers',
      creators_header: 'Creators',
      credits_header: 'Credits',
      credits_presets: 'Presets',
      credits_by: 'By',
      resources_header: 'Our Resources',
      role_hydall: 'Project Lead, UX/UI Designer, Programmer',
      role_danvitv: 'Backend Architect, Programmer',
      danvitv_until: 'until 0.8.0',
      role_pusyagirrrl: 'Help with regexes, plugins and CSS rendering',
      testers_header: 'Testers',
      community_header: 'Community',
      community_join: 'Suggest features, get help and hang out',
      community_support: 'Support the project',
      community_source: 'Source code & issues',
      credit_ref: 'Based on',
      credit_insp: 'Inspired by',
      credit_port: 'Ported from',
      license_header: 'License',
      license_text: 'You are free to use, modify, and distribute Glaze under the terms of the AGPL-3.0 license. Any modifications must also be made available under the same license.',


      noscript: 'This page needs JavaScript. Builds and the project description are on GitHub:',
    },
  },

  // Projects credited under the features they helped shape.
  credits: {
    sillyimages: ['SillyImages', 'https://github.com/0xl0cal/sillyimages'],
    characterlibrary: ['SillyTavern-CharacterLibrary', 'https://github.com/Sillyanonymous/SillyTavern-CharacterLibrary'],
    marinara: ['Marinara Engine', 'https://github.com/Pasta-Devs/Marinara-Engine'],
    lumiverse: ['Lumiverse', 'https://github.com/prolix-oc/Lumiverse'],
    extblocks: ['Monblant/ExtBlocks', 'https://gitgud.io/Monblant/extblocks'],
  },

  // What each credited project lent Glaze, for the Credits block in Resources.
  creditNotes: {
    sillyimages: {
      ru: 'Основа для генерации картинок прямо в чате',
      en: 'Reference for inline image generation',
    },
    characterlibrary: {
      ru: 'Основа для извлечения карточек с JanitorAI через браузер',
      en: 'Reference for JanitorAI extraction through a browser',
    },
    marinara: {
      ru: 'Вдохновение для агентского пайплайна',
      en: 'Inspiration for the agentic pipeline',
    },
    lumiverse: {
      ru: 'Вдохновение для агентского пайплайна',
      en: 'Inspiration for the agentic pipeline',
    },
    extblocks: {
      ru: 'Формат блоков и песочница расширений',
      en: 'The block format and the extension sandbox',
    },
  },

  // Authors of the presets Glaze ships with (see featured_presets.dart).
  presetCredits: [
    { name: 'Shino', author: 'Shino', url: 'https://t.me/ah_ah_shino4ka' },
    { name: 'Fawnie v3', author: 'fawn1e', url: 'https://t.me/dearfawwn' },
    {
      name: 'MicroCot Talks Mini',
      author: 'MicroCoT',
      url: 'https://t.me/sillytavern1',
    },
    { name: 'Renri', author: 'nimda trashcan', url: 'https://t.me/nimdatrashcan' },
    { name: 'NoriMyn', author: 'moran', url: 'https://t.me/MoriNori_hi' },
  ],

  testers: ['nightsyr', 'Саша Белый', 'múrx', 'lina', 'ShikiN', 'N K', 'Сатаник1155'],

  // ── Features ───────────────────────────────────────────────────────────────
  features: [
    {
      icon: 'chat_bubble',
      title: { ru: 'Чат', en: 'Chat' },
      items: [
        { icon: 'swipe', ru: ['Свайпы, правки и ветки', 'Свайп вправо перегенерирует ответ, варианты сохраняются. Любое сообщение можно отредактировать, а с любого места начать новую ветку чата.'], en: ['Swipes, edits and branches', 'Swipe right to regenerate and keep every variant. Edit any message, or branch the chat into a new session from any point.'] },
        { icon: 'record_voice_over', ru: ['Имперсонация и направленная генерация', 'Модель может написать реплику за вас или ответить по вашей инструкции, в том числе для свайпа.'], en: ['Impersonation and guided generation', 'Let the model write your line for you, or steer its reply or swipe with an instruction.'] },
        { icon: 'notifications_active', ru: ['Фоновая генерация', 'Ответ пишется, пока приложение свёрнуто; по готовности приходит уведомление. В списке чатов видно, где идёт генерация и что не прочитано.'], en: ['Background generation', 'Replies keep generating while the app is in the background and notify you when ready. The chat list shows live generation and unread replies.'] },
      ],
    },
    {
      icon: 'cable',
      title: { ru: 'Модели и промпт', en: 'Models and prompt' },
      items: [
        { icon: 'cloud', ru: ['Любой провайдер', 'OpenAI, Anthropic, Gemini, OpenRouter и любые OpenAI-совместимые эндпоинты, включая Responses API. Запросы идут напрямую, без серверов Glaze.'], en: ['Any provider', 'OpenAI, Anthropic, Gemini, OpenRouter and any OpenAI-compatible endpoint, Responses API included. Requests go straight to the provider, no Glaze server in between.'] },
        { icon: 'settings_ethernet', ru: ['Тонкая настройка эндпоинтов', 'Постобработка промпта как в SillyTavern (merge, semi, strict, single) и полный контроль над отправляемыми параметрами.'], en: ['Endpoint fine-tuning', 'SillyTavern-style prompt post-processing (merge, semi, strict, single) and full control over sent parameters.'] },
        { icon: 'psychology', ru: ['Нативные рассуждения', 'Reasoning моделей разбирается в отдельный блок и не уходит обратно в модель. Собственные теги пресета тоже понимаются.'], en: ['Native reasoning', 'A model\'s reasoning is parsed into its own block and never sent back. A preset\'s own reasoning tags are understood too.'] },
        { icon: 'calculate', ru: ['Точный подсчёт токенов', 'Токенайзер своей модели: Claude, Gemini, Llama, Qwen, DeepSeek, Mistral и другие. Подбирается сам по названию модели.'], en: ['Accurate token counts', 'Each model family\'s own tokenizer: Claude, Gemini, Llama, Qwen, DeepSeek, Mistral and more, picked automatically from the model name.'] },
        { icon: 'manage_search', ru: ['Инспектор промпта', 'Что именно ушло модели: таймлайн запросов, разбивка по токенам, покрытие лорбуков, сырой запрос. Карточка контекста под шапкой чата показывает, что попадёт в следующий.'], en: ['Prompt Inspector', 'Exactly what went to the model: a request timeline, token breakdown, lorebook coverage, the raw request. A context card under the chat header shows what makes the next one.'] },
      ],
    },
    {
      icon: 'tune',
      title: { ru: 'Пресеты и ExtBlocks', en: 'Presets and ExtBlocks' },
      items: [
        { icon: 'tune', ru: ['Пресеты SillyTavern', 'JSON-пресеты работают как есть, несколько популярных уже встроены. Блоки можно раскладывать по папкам и включать папками.'], en: ['SillyTavern presets', 'JSON presets work as they are; several popular ones come preinstalled. Blocks can be grouped into folders and toggled a folder at a time.'] },
        { icon: 'extension', ru: ['ExtBlocks', 'Инфоблоки, трекеры, картинки и HTML-панели считает отдельная дешёвая модель параллельно с основной. JS работает в песочнице, где по умолчанию всё запрещено. Блоки из оригинального расширения импортируются.'], en: ['ExtBlocks', 'Info blocks, trackers, images and HTML panels run on a separate, cheap model alongside the main one. JS is sandboxed, deny by default. Blocks from the original extension import as they are.'], credit: { kind: 'port', names: ['extblocks'] } },
        { icon: 'data_object', ru: ['Макросы', 'setvar/getvar, случайный выбор, броски кубиков, подстановка данных персонажа и пользователя.'], en: ['Macros', 'setvar/getvar, random choices, dice rolls, character and user substitution.'] },
        { icon: 'code', ru: ['Regex-скрипты', 'Глобальные и встроенные в пресеты, с учётом глубины; отдельно для отображения и для промпта.'], en: ['Regex scripts', 'Global and preset-embedded, with depth limits respected; display-only and prompt-only.'] },
      ],
    },
    {
      icon: 'auto_stories',
      title: { ru: 'Память и лор', en: 'Memory and lore' },
      items: [
        { icon: 'menu_book', ru: ['Лорбуки (World Info)', 'Поиск записей по ключевым словам и по смыслу: векторный поиск с эмбеддингами, отдельные пресеты для них.'], en: ['Lorebooks (World Info)', 'Entries found by keyword and by meaning: vector search over embeddings, with presets of their own.'] },
        { icon: 'history_edu', ru: ['Книги памяти', 'Автоматические сводки длинных чатов, которые подмешиваются в контекст. Черновики можно проверить и поправить перед одобрением.'], en: ['Memory books', 'Automatic summaries of long chats, injected back into the context. Review and edit drafts before approving them.'] },
        { icon: 'badge', ru: ['Персоны и заметки автора', 'Несколько персон с привязкой к персонажу или чату, Author\'s Note.'], en: ['Personas and Author\'s Note', 'Multiple personas bound per character or per chat, plus Author\'s Note.'] },
      ],
    },
    {
      icon: 'travel_explore',
      title: { ru: 'Персонажи', en: 'Characters' },
      items: [
        { icon: 'search', ru: ['Каталог', 'JanitorAI, Chub, DataCat, JannyAI и другие прямо в приложении: поиск, фильтры, теги, аккаунт Chub и лента Timeline. NSFW-картинки можно размыть.'], en: ['Catalog', 'JanitorAI, Chub, DataCat, JannyAI and more, right in the app: search, filters, tags, a Chub account and its Timeline feed. NSFW images can be blurred.'], credit: { kind: 'insp', names: ['characterlibrary'] } },
        { icon: 'lock_open', ru: ['Janitor Extractor (ранее JAR)', 'Извлечение карточек и лорбуков с JanitorAI, в том числе закрытых, прямо на устройстве. Полностью встроен в Glaze.'], en: ['Janitor Extractor (previously JAR)', 'Extracts JanitorAI cards and lorebooks, private ones included, right on the device. Fully built into Glaze.'], link: 'https://github.com/hydall/JAR' },
        { icon: 'link', ru: ['Импорт по ссылке', 'Chub, JannyAI, Pygmalion, RisuAI, Perchance, AICharacterCards: вставьте ссылку, персонаж в библиотеке.'], en: ['Import by URL', 'Chub, JannyAI, Pygmalion, RisuAI, Perchance, AICharacterCards: paste a link, get the character.'] },
        { icon: 'collections_bookmark', ru: ['Библиотека', 'Папки, вариации персонажа и скрытие персонажей.'], en: ['Library', 'Folders, character variations and hidden characters.'] },
        { icon: 'contact_page', ru: ['Карточки персонажей', 'Импорт и экспорт V2 в JSON и PNG, CharX и ZIP с галереей.'], en: ['Character cards', 'V2 import and export as JSON and PNG, CharX and ZIP with the gallery.'] },
      ],
    },
    {
      icon: 'image',
      title: { ru: 'Картинки', en: 'Images' },
      items: [
        { icon: 'image', ru: ['Картинки в сообщениях', 'До четырёх изображений в одном сообщении, в том числе прямо из буфера обмена.'], en: ['Images in messages', 'Up to four images per message, pasted straight from the clipboard if you like.'] },
        { icon: 'imagesmode', ru: ['Прямо в ролевой игре', 'Модель вставляет тег, Glaze рисует картинку на месте и сохраняет её как свайп.'], en: ['Inside the roleplay', 'The model emits a tag and Glaze draws the image in place, keeping it as a swipe.'], credit: { kind: 'ref', names: ['sillyimages'] } },
        { icon: 'cloud', ru: ['Провайдеры', 'OpenAI-совместимые эндпоинты, rout.my, Naistera.'], en: ['Providers', 'OpenAI-compatible endpoints, rout.my, Naistera.'] },
        { icon: 'account_tree', ru: ['NovelAI, ComfyUI и другие', 'Нативный NovelAI с референсами, ComfyUI с библиотекой воркфлоу, xAI Imagine, OpenRouter, Electron Hub, A1111, библиотека стилей, свои размеры.'], en: ['NovelAI, ComfyUI and more', 'Native NovelAI with references, ComfyUI with a workflow library, xAI Imagine, OpenRouter, Electron Hub, A1111, a style library, custom sizes.'] },
      ],
    },
    {
      icon: 'brush',
      title: { ru: 'Интерфейс', en: 'Interface' },
      items: [
        { icon: 'desktop_windows', ru: ['Настоящий ПК-интерфейс', 'Три колонки, плавающие окна, которые можно двигать, растягивать и переключать по Ctrl+Tab, горячие клавиши. Работает и на планшетах.'], en: ['A real desktop layout', 'Three columns, floating windows you can move, resize and switch with Ctrl+Tab, keyboard shortcuts. Works on tablets too.'] },
        { icon: 'dashboard_customize', ru: ['Панель ввода и инструменты под себя', 'Кнопки под полем ввода настраиваются: инструменты, быстрые ответы и действия закрепляются в одну строку. Есть кнопки быстрой вставки *звёздочек* и «кавычек». Сетку инструментов можно переставлять, а ненужные функции скрыть.'], en: ['Your own composer and tools', 'The button row under the composer is yours to arrange: pin tools, quick replies and actions to it. Quick-insert buttons for *asterisks* and "quotes" included. The tools grid can be rearranged, and features you do not need hidden.'] },
        { icon: 'format_paint', ru: ['Темы', 'Цвета, шрифты, фон, прозрачность и размытие элементов. Тему можно выгрузить в JSON и поделиться.'], en: ['Themes', 'Colours, fonts, background, element opacity and blur. Export a theme as JSON and share it.'] },
        { icon: 'school', ru: ['Глоссарий для новичков', 'Встроенный справочник терминов ИИ и ролевых игр. Подсказки в настройках ведут прямо к нужной статье.'], en: ['A glossary for newcomers', 'A built-in reference of AI and roleplay terms. Hints across the settings link straight to the right entry.'] },
      ],
    },
    {
      icon: 'cloud_sync',
      title: { ru: 'Данные', en: 'Your data' },
      items: [
        { icon: 'sync', ru: ['Облачная синхронизация', 'Dropbox или Google Drive.'], en: ['Cloud sync', 'Dropbox or Google Drive.'] },
        { icon: 'unarchive', ru: ['Бэкапы и переезд', 'Свой формат .glz, а ещё полный бэкап SillyTavern (.zip) и Tavo (.tbk) переносятся в Glaze вместе с чатами.'], en: ['Backups and moving in', 'Glaze\'s own .glz, plus full SillyTavern (.zip) and Tavo (.tbk) backups move into Glaze, chats included.'] },
      ],
    },
  ],

  // Who writes the articles: the name shown, an avatar in img/ and a link.
  authors: {
    hydall: { name: 'hydall', img: 'hydall.jpg', url: 'https://github.com/hydall' },
    // Release articles written by .github/workflows/release-article.yml.
    ai: { name: 'AI Generated', img: 'glaze.svg', url: 'https://github.com/hydall/Glaze/blob/main/.github/workflows/release-article.yml' },
  },

  // ── Info ───────────────────────────────────────────────────────────────────
  // Groups of pages, in reading order. A page with a `kind` is drawn from the
  // data above (features, screenshots); any other is Markdown in
  // site/docs/<slug>.<lang>.md, one file per language.
  info: [
    {
      id: 'app',
      icon: 'info',
      title: { ru: 'О приложении', en: 'The app' },
      pages: [
        {
          slug: 'features',
          kind: 'features',
          icon: 'widgets',
          title: { ru: 'Возможности', en: 'Features' },
          lead: { ru: 'Всё, что сейчас есть в приложении.', en: 'Everything the app does today.' },
        },
        {
          slug: 'screenshots',
          kind: 'screenshots',
          icon: 'photo_library',
          title: { ru: 'Скриншоты', en: 'Screenshots' },
          lead: { ru: 'Как выглядит приложение на телефоне и на ПК.', en: 'What the app looks like on a phone and on a PC.' },
        },
      ],
    },
    {
      id: 'plugins',
      icon: 'extension',
      title: { ru: 'Плагины', en: 'Plugins' },
      // Shown over the group in the grid and over each of its pages.
      note: {
        ru: 'Плагины сейчас тестируются на Nightly. Всё может измениться.',
        en: 'Plugins are currently being tested on Nightly. Everything is subject to change.',
      },
      lead: {
        ru: 'Как написать плагин для Glaze: пакет, манифест, разрешения и API glaze.*.',
        en: 'How to write a Glaze plugin: the package, the manifest, permissions and the glaze.* API.',
      },
      pages: [
        {
          slug: 'plugins',
          icon: 'rocket_launch',
          title: { ru: 'Начало работы', en: 'Getting started' },
          lead: { ru: 'Что такое плагин, из чего состоит пакет и первый плагин.', en: 'What a plugin is, what goes in a package, and a first plugin.' },
        },
        {
          slug: 'plugins-manifest',
          icon: 'description',
          title: { ru: 'Манифест plugin.json', en: 'The plugin.json manifest' },
          lead: { ru: 'Все поля манифеста: действия, панели, обработчики файлов, настройки и переводы.', en: 'Every manifest field: actions, panels, file handlers, settings and translations.' },
        },
        {
          slug: 'plugins-permissions',
          icon: 'shield',
          title: { ru: 'Разрешения и сеть', en: 'Permissions and network' },
          lead: { ru: 'Что плагин может просить, как пользователь это разрешает и как работает доступ в интернет.', en: 'What a plugin can ask for, how the user grants it, and how internet access works.' },
        },
        {
          slug: 'plugins-runtime',
          icon: 'bolt',
          title: { ru: 'Хуки, действия и панели', en: 'Hooks, actions and panels' },
          lead: { ru: 'Где выполняется код плагина, как он встраивается в отправку и генерацию и как рисует интерфейс.', en: 'Where plugin code runs, how it hooks into sending and generation, and how it draws its interface.' },
        },
        {
          slug: 'plugins-api',
          icon: 'code',
          title: { ru: 'Справочник API', en: 'API reference' },
          lead: { ru: 'Все методы glaze.*: сообщения, переменные, файлы, генерация, сеть, библиотека и интерфейс.', en: 'Every glaze.* method: messages, variables, files, generation, network, the library and the interface.' },
        },
      ],
    },
    {
      id: 'themes',
      icon: 'palette',
      title: { ru: 'Темы', en: 'Themes' },
      note: {
        ru: 'Новый редактор тем и свои макеты сейчас тестируются на Nightly. Всё может измениться.',
        en: 'The new theme editor and custom layouts are being tested on Nightly. Everything is subject to change.',
      },
      lead: {
        ru: 'Как устроены темы Glaze: цвета, свои макеты чата, CSS и импорт тем Tavo.',
        en: 'How Glaze themes work: colours, custom chat layouts, CSS and Tavo themes.',
      },
      pages: [
        {
          slug: 'themes',
          icon: 'brush',
          title: { ru: 'Начало работы', en: 'Getting started' },
          lead: { ru: 'Создать тему в редакторе, импортировать чужую и понять, что может нести файл темы.', en: 'Make a theme in the editor, import one, and know what a theme file can carry.' },
        },
        {
          slug: 'themes-json',
          icon: 'data_object',
          title: { ru: 'Файл темы', en: 'The theme file' },
          lead: { ru: 'Поля пресета: палитра, шрифты, пузыри, фон и эффекты.', en: 'Preset fields: palette, fonts, bubbles, background and effects.' },
        },
        {
          slug: 'themes-layouts',
          icon: 'dashboard_customize',
          title: { ru: 'Макет чата', en: 'Chat layout' },
          lead: { ru: 'Шаблоны сообщений, шапки и поля ввода, стили и собственные настройки темы.', en: 'Message, header and composer templates, styles, and the theme\'s own settings.' },
        },
        {
          slug: 'themes-tavo',
          icon: 'swap_horiz',
          title: { ru: 'Темы Tavo', en: 'Tavo themes' },
          lead: { ru: 'Что Glaze берёт из .thm, как переводится custom CSS и что остаётся за бортом.', en: 'What Glaze takes from a .thm, how custom CSS is translated, and what is left out.' },
        },
      ],
    },
  ],

  // ── Articles, newest first ─────────────────────────────────────────────────
  // Body: Markdown in site/articles/<slug>.<lang>.md. `langs` lists the
  // languages it is written in; any other shows the first one with a notice.
  articles: [
    {
      slug: '26.12.12',
      kind: 'changelog',
      date: '2026-12-29',
      author: 'ai',
      langs: ['ru', 'en'],
      download: 'v26.12.12',
      title: { ru: 'Glaze 26.12.12', en: 'Glaze 26.12.12' },
      lead: {
        ru: 'Генерация картинок получила выбор провайдера, именованные пресеты и отдельные ссылки для персонажей и персон, в API появился выбор провайдера вместо протокола, а лорбуки и эмбеддинги стали понятнее; в чате можно отключить цвет реплик персонажей.',
        en: 'Image generation now has a provider picker, named presets and separate references for characters and personas, the API screen chooses a provider instead of a protocol, and lorebooks and embeddings are clearer; the chat also gets a switch for character dialogue coloring.',
      },
    },
    {
      slug: '26.12.11',
      kind: 'changelog',
      date: '2026-12-23',
      author: 'ai',
      langs: ['ru', 'en'],
      download: 'v26.12.11',
      title: { ru: 'Glaze 26.12.11', en: 'Glaze 26.12.11' },
      lead: {
        ru: 'Tavo-плагины теперь делят глобальные переменные с чатом и ExtBlocks, их плавающие кнопки собраны под одной кнопкой, нажатие на уведомление больше не перезагружает открытый чат, а запросы к модели проходят через прокси с ответом 307/308.',
        en: 'Tavo plugins now share global variables with the chat and ExtBlocks, their floating buttons are gathered under one button, tapping a notification no longer reloads the open chat, and completion requests go through proxies that answer 307/308.',
      },
    },
    {
      slug: '26.12.9',
      kind: 'changelog',
      date: '2026-12-15',
      author: 'ai',
      langs: ['ru', 'en'],
      download: 'v26.12.9',
      title: { ru: 'Glaze 26.12.9', en: 'Glaze 26.12.9' },
      lead: {
        ru: 'Отправка пустых блоков теперь задаётся на уровне пресета, блоки в редакторе удобнее перетаскивать, а чат больше не дёргается, когда клавиатуру открывает панель поверх него или когда перетаскивают курсор в редактируемом сообщении.',
        en: 'Empty blocks are now a per-preset setting, prompt blocks are easier to drag, and the chat no longer jumps when a sheet over it opens the keyboard or when an edit caret is dragged.',
      },
    },
    {
      slug: '26.12.8',
      kind: 'changelog',
      date: '2026-12-14',
      author: 'ai',
      langs: ['ru', 'en'],
      download: 'v26.12.8',
      title: { ru: 'Glaze 26.12.8', en: 'Glaze 26.12.8' },
      lead: {
        ru: 'Лорбуки JanitorAI теперь читаются ещё и из сообщения пользователя, правка сообщения сохраняется сразу, а имена персонажей подгоняются под карточку и бегут строкой; заодно починили полноэкранные панели плагинов.',
        en: 'JanitorAI lorebooks are now read from the user turn too, message edits save instantly, and character names fit their cards and run as a ticker; full-screen plugin panels are fixed as well.',
      },
    },
    {
      slug: '26.12.7',
      kind: 'changelog',
      date: '2026-12-12',
      author: 'ai',
      langs: ['ru', 'en'],
      download: 'v26.12.7',
      title: { ru: 'Glaze 26.12.7', en: 'Glaze 26.12.7' },
      lead: {
        ru: 'В выпуске — короткая запись переменных в макросах и десятки новых макросов, сетевые разрешения и контексты для плагинов, а ещё исправленное копирование сообщений и поддержка флага `u` в регулярных выражениях.',
        en: 'This release adds shorthand variables and a batch of new macros, network permissions and contexts for plugins, plus fixed message copying and the `u` flag in regexes.',
      },
    },
    {
      slug: '26.12.6',
      kind: 'changelog',
      date: '2026-12-11',
      author: 'ai',
      langs: ['ru', 'en'],
      download: 'v26.12.6',
      title: { ru: 'Glaze 26.12.6', en: 'Glaze 26.12.6' },
      lead: {
        ru: 'В этом выпуске — папки, фильтры, поиск и мультивыбор в темах, отдельные настройки лорбука с действиями с векторами, статистика по устройствам и понятное объяснение вместо ошибки 403 от Chub.',
        en: 'This release brings folders, filters, search and multi-select to themes, a settings level for lorebooks with vector actions, per-device statistics and a clear explanation instead of a 403 from Chub.',
      },
    },
    {
      slug: '26.12.5',
      kind: 'changelog',
      date: '2026-12-10',
      author: 'ai',
      langs: ['ru', 'en'],
      download: 'v26.12.5',
      title: { ru: 'Glaze 26.12.5', en: 'Glaze 26.12.5' },
      lead: {
        ru: 'Обновления на Android теперь устанавливаются прямо из приложения, плагин, импортированный из файла, может сразу подключиться к обновлениям Tavo Hub, а экран в чате больше не прыгает при перемещении курсора в поле редактирования.',
        en: 'Android updates can now be installed right inside the app, a plugin imported from a file can start following Tavo Hub updates, and the chat screen no longer jumps when you move the caret in the message editor.',
      },
    },
    {
      slug: '26.12.4',
      kind: 'changelog',
      date: '2026-12-09',
      author: 'ai',
      langs: ['ru', 'en'],
      download: 'v26.12.4',
      title: { ru: 'Glaze 26.12.4', en: 'Glaze 26.12.4' },
      lead: {
        ru: 'Список лорбуков перестроен, персонажей и лорбуки теперь можно обновлять из файла, у аватаров появились размер и баннерный стиль, а рядом с числом токенов видно скорость генерации.',
        en: 'The lorebook list is rebuilt, characters and lorebooks can now be updated from a file, avatars get a size slider and a banner style, and generation speed is shown next to the token count.',
      },
    },
    {
      slug: '26.12.3',
      kind: 'changelog',
      date: '2026-12-07',
      author: 'ai',
      langs: ['ru', 'en'],
      download: 'v26.12.3',
      title: { ru: 'Glaze 26.12.3', en: 'Glaze 26.12.3' },
      lead: {
        ru: 'Обновление карточки персонажа из файла без потери чатов и памяти и авто-одобрение черновиков памяти, включая уже созданные.',
        en: 'Updating an existing character card from a file without losing chats or memory, and auto-approving memory drafts, including ones already generated.',
      },
    },
    {
      slug: '26.12.2',
      kind: 'changelog',
      date: '2026-12-02',
      author: 'ai',
      langs: ['ru', 'en'],
      download: 'v26.12.2',
      title: { ru: 'Glaze 26.12.2', en: 'Glaze 26.12.2' },
      lead: {
        ru: 'Запросы картинок из чата теперь видны в инспекторе промптов вместе с ошибками, подключение к OpenAI и Gemini работает без ключа и с `x-goog-api-key`, а память больше не зависает после восстановления старого бэкапа.',
        en: 'Image requests from chat now show up in the prompt inspector along with their failures, OpenAI and Gemini image connections work without a key and with `x-goog-api-key`, and memory recall no longer freezes after restoring an old backup.',
      },
    },
    {
      slug: '26.12.1',
      kind: 'changelog',
      date: '2026-12-02',
      author: 'ai',
      langs: ['ru', 'en'],
      download: 'v26.12.1',
      title: { ru: 'Glaze 26.12.1', en: 'Glaze 26.12.1' },
      lead: {
        ru: 'Все настройки референсов теперь собраны в одну группу с одним выбором источника внешности, повторная генерация картинки больше не молчит при неудаче, а виджеты карточек рендерятся так же, как в SillyTavern и Tavo.',
        en: 'All reference settings now live in one group with a single character source picker, redrawing an image no longer fails silently, and card widgets render the way SillyTavern and Tavo do.',
      },
    },
    {
      slug: '26.11.2',
      kind: 'changelog',
      date: '2026-11-26',
      author: 'ai',
      langs: ['ru', 'en'],
      download: 'v26.11.2',
      title: { ru: 'Glaze 26.11.2', en: 'Glaze 26.11.2' },
      lead: {
        ru: 'На экране эмбеддингов можно пересобрать индекс только для выбранных источников, в генерации картинок NovelAI появились настройки Precise Reference для V4.5 и V5, а перетаскивание по редактируемому сообщению снова плавно прокручивает чат.',
        en: 'On the embeddings screen you can rebuild the index for selected sources only, NovelAI image generation gets Precise Reference settings for V4.5 and V5, and dragging over the message being edited scrolls the chat smoothly again.',
      },
    },
    {
      slug: '26.11.1',
      kind: 'changelog',
      date: '2026-11-25',
      author: 'ai',
      langs: ['ru', 'en'],
      download: 'v26.11.1',
      title: { ru: 'Glaze 26.11.1', en: 'Glaze 26.11.1' },
      lead: {
        ru: 'У сжатия истории появились понятные настройки и спокойная заметка вместо ошибки, поле ввода больше не блокируется во время правки сообщения, счётчик вариаций открывает список, а Regex, лорбуки и персоны переехали на экран списка пресетов.',
        en: 'History compaction gets clear grouped settings and a calm note instead of an error, the composer stays usable while you edit a message, the variation counter opens a list, and Regex, lorebooks and personas move to the presets list screen.',
      },
    },
    {
      slug: '0.10.0',
      kind: 'changelog',
      date: '2026-11-13',
      author: 'hydall',
      langs: ['ru', 'en'],
      download: 'v0.10.0',
      title: { ru: 'Glaze beta 0.10.0', en: 'Glaze beta 0.10.0' },
      lead: {
        ru: 'Сжатие истории в саммари в стабильной версии, разметка чата в темах, альбомная ориентация на телефоне и свой установщик для Windows.',
        en: 'History compaction on stable, chat layouts in themes, a phone landscape layout and a Windows setup of our own.',
      },
    },
    {
      slug: '0.9.0',
      kind: 'changelog',
      date: '2026-10-18',
      author: 'hydall',
      langs: ['ru', 'en'],
      download: 'v0.9.0',
      title: { ru: 'Glaze beta 0.9.0', en: 'Glaze beta 0.9.0' },
      lead: {
        ru: 'Плагины в стабильной версии, ExtBlocks как в оригинальном расширении, NoAssistant снова в пресете и бэкапы без API-ключей.',
        en: 'Plugins on stable, ExtBlocks on par with the original extension, NoAssistant back on the preset and backups without API keys.',
      },
    },
    {
      slug: 'plugins',
      kind: 'news',
      date: '2026-10-14',
      author: 'hydall',
      langs: ['ru', 'en'],
      title: { ru: 'Расширения', en: 'Extensions' },
      lead: {
        ru: 'Плагины в Glaze: импорт расширений Tavo, матрица разрешений, свои интерфейсы поверх чата без доступа к нему и glaze.net.fetch для разработчиков. Уже на Nightly.',
        en: 'Plugins in Glaze: Tavo extension import, a permission matrix, plugin interfaces over the chat without access to it, and glaze.net.fetch for developers. Already on Nightly.',
      },
    },
    {
      slug: '0.8.2',
      kind: 'changelog',
      date: '2026-10-12',
      author: 'hydall',
      langs: ['ru', 'en'],
      download: 'v0.8.2',
      title: { ru: 'Glaze beta 0.8.2', en: 'Glaze beta 0.8.2' },
      lead: {
        ru: 'Перевод сообщений, гиды по экранам, предупреждение о лимите токенов, поле «Внешность» для картинок, страницы авторов, автоиндексация лорбуков, импорт из Tavo и журналы сбоев.',
        en: 'Message translation, screen guides, a token-cap warning, an Appearance field for images, creator pages, lorebook auto-indexing, Tavo import and crash logs.',
      },
    },
    {
      slug: '0.8.1',
      kind: 'changelog',
      date: '2026-10-07',
      author: 'hydall',
      langs: ['ru', 'en'],
      download: 'v0.8.1',
      title: { ru: 'Glaze beta 0.8.1', en: 'Glaze beta 0.8.1' },
      lead: {
        ru: 'Хотфикс: обновление с 0.7 больше не падает, снова работают направленная имперсонизация и JannyAI, экспорт из карточки персонажа и сборка на свежем Arch.',
        en: 'A hotfix: upgrading from 0.7 no longer crashes, guided impersonation and JannyAI work again, export from the character sheet and a build for an up-to-date Arch.',
      },
    },
    {
      slug: '0.8.0',
      kind: 'changelog',
      date: '2026-10-04',
      author: 'hydall',
      langs: ['ru', 'en'],
      download: 'v0.8.0',
      title: { ru: 'Glaze beta 0.8.0', en: 'Glaze beta 0.8.0' },
      lead: {
        ru: 'Вернулся ПК-интерфейс, JAR встроен в Glaze целиком, NovelAI и ComfyUI для картинок, настраиваемая панель ввода и очень много исправлений.',
        en: 'The desktop layout is back, JAR is fully built in, NovelAI and ComfyUI for images, a customizable composer and a great many fixes.',
      },
    },
  ],

  // ── Screenshots ────────────────────────────────────────────────────────────
  // Files: img/screens/web/<platform>_<id>_<lang>.webp, made from the PNGs
  // next to them. `phoneOnly` items have no desktop shot worth showing.
  screenshots: [
    {
      icon: 'chat_bubble',
      title: { ru: 'Чат', en: 'Chat' },
      items: [
        { id: 'chat', ru: ['Чат', 'Разметка реплик и настраиваемая панель ввода.'], en: ['Chat', 'Styled dialogue and a configurable composer.'] },
        { id: 'chat_drawer', ru: ['Инструменты и действия', 'Все инструменты чата в одной панели.'], en: ['Tools and actions', 'Every chat tool in one drawer.'] },
        { id: 'chat_inspector', ru: ['Инспектор промпта', 'Что занимает контекст.'], en: ['Prompt Inspector', 'What fills the context.'] },
        { id: 'chat_sessions', ru: ['Сессии', 'Несколько историй с одним персонажем.'], en: ['Sessions', 'Several stories with one character.'] },
        { id: 'chat_history', phoneOnly: true, ru: ['Список чатов', 'Чаты, сгруппированные по персонажу.'], en: ['Chat list', 'Chats grouped by character.'] },
      ],
    },
    {
      icon: 'group',
      title: { ru: 'Персонажи', en: 'Characters' },
      items: [
        { id: 'characters', ru: ['Библиотека', 'Ваши персонажи, избранное и папки.'], en: ['Library', 'Your characters, favourites and folders.'] },
        { id: 'character_detail_info', ru: ['Карточка персонажа', 'Описание, теги и кнопка чата.'], en: ['Character page', 'Description, tags and a chat button.'] },
        { id: 'character_editor', ru: ['Редактор персонажа', 'Все поля карточки.'], en: ['Character editor', 'Every card field.'] },
        { id: 'character_filter', ru: ['Фильтры', 'Избранное, токены и теги.'], en: ['Filters', 'Favourites, tokens and tags.'] },
        { id: 'third_party_providers', ru: ['Провайдеры контента', 'Источники каталога включаются по одному.'], en: ['Content providers', 'Catalog sources, switched on one by one.'] },
      ],
    },
    {
      icon: 'construction',
      title: { ru: 'Инструменты', en: 'Tools' },
      items: [
        { id: 'tools', phoneOnly: true, ru: ['Инструменты', 'Плитки, которые можно переставлять.'], en: ['Tools', 'Tiles you can rearrange.'] },
        { id: 'tools_presets', ru: ['Пресеты', 'Встроенные и свои пресеты.'], en: ['Presets', 'Built-in and your own presets.'] },
        { id: 'tools_api', ru: ['Подключение API', 'Провайдер, модель и ключ.'], en: ['API connection', 'Provider, model and key.'] },
        { id: 'tools_embeddings', ru: ['Эмбеддинги', 'Подключение для векторного поиска.'], en: ['Embeddings', 'The connection for vector search.'] },
        { id: 'lorebook_editor', ru: ['Лорбук', 'Записи с поиском.'], en: ['Lorebook', 'Entries, with search.'] },
        { id: 'lorebook_connections', ru: ['Привязки лорбука', 'Глобально, для персонажа или для чата.'], en: ['Lorebook bindings', 'Global, per character or per chat.'] },
        { id: 'tools_regex', ru: ['Regex-скрипты', 'Скрипты пресета и глобальные.'], en: ['Regex scripts', 'Preset and global scripts.'] },
        { id: 'persona_editor', ru: ['Персона', 'За кого вы играете.'], en: ['Persona', 'Who you play as.'] },
      ],
    },
    {
      icon: 'brush',
      title: { ru: 'Оформление и настройки', en: 'Look and settings' },
      items: [
        { id: 'theme_editor', ru: ['Редактор темы', 'Цвета, шрифт и эффекты.'], en: ['Theme editor', 'Colours, font and effects.'] },
        { id: 'menu_settings', ru: ['Настройки', 'Все настройки с поиском.'], en: ['Settings', 'Every setting, with search.'] },
        { id: 'menu_glossary', ru: ['Глоссарий', 'Термины ИИ и ролевых игр.'], en: ['Glossary', 'AI and roleplay terms.'] },
      ],
    },
  ],

  // ── Releases, newest first ─────────────────────────────────────────────────
  releases: [
    {
      version: null,
      status: 'planned',
      title: { ru: 'Дальше', en: 'Next' },
      groups: [
        {
          items: {
            ru: ['???'],
            en: ['???'],
          },
        },
      ],
    },
    {
      version: '26.12.12',
      date: '2026-12-29',
      status: 'latest',
      tag: 'v26.12.12',
      article: '26.12.12',
      title: { ru: 'Провайдеры, картинки и плагины', en: 'Providers, images and plugins' },
      groups: [
        {
          title: { ru: 'Новое', en: 'New' },
          items: {
            ru: [
              'Выбор провайдера в API и генерации картинок',
              'Именованные пресеты генерации картинок',
              'Ссылки и описания для персонажа и персоны',
              'Настройки NovelAI, Naistera и AniworldAI',
              'Общая кнопка плагинов и текст плагина для ExtBlocks',
              'Упрощённый экран эмбеддингов и глубина семантического поиска',
              'Бейджи векторизации лорбуков',
              'Переключатель цвета реплик персонажей',
            ],
            en: [
              'Provider choice in the API and image generation',
              'Named image generation presets',
              'References and descriptions per character and persona',
              'NovelAI, Naistera and AniworldAI settings',
              'Shared plugin button and plugin text for ExtBlocks',
              'Simplified Embeddings screen and semantic search depth',
              'Lorebook vectorization badges',
              'Character dialogue coloring switch',
            ],
          },
        },
        {
          title: { ru: 'Исправления', en: 'Fixes' },
          items: {
            ru: [
              'Большие резервные копии и восстановление',
              'Клавиатура, листы и выделение на iOS',
              'Regex-виджеты: отрисовка, нажатия и ссылки',
              'Негативы и промпты для сервисов генерации картинок',
              'NovelAI больше не рисует служебный текст',
              'Шрифт чата как в интерфейсе',
            ],
            en: [
              'Large backups and restores',
              'Keyboard, sheets and selection on iOS',
              'Regex widgets: rendering, taps and links',
              'Negative prompts and prompts for image services',
              'NovelAI no longer draws service text as letters',
              'Chat font that follows the interface',
            ],
          },
        },
      ],
    },
    {
      version: '26.12.11',
      date: '2026-12-23',
      status: 'released',
      tag: 'v26.12.11',
      article: '26.12.11',
      title: { ru: 'Переменные плагинов, чат и запросы', en: 'Plugin variables, chat and requests' },
      groups: [
        {
          title: { ru: 'Новое', en: 'New' },
          items: {
            ru: [
              '**глобальные переменные Tavo-плагинов теперь общие с чатом и ExtBlocks**',
              '**плавающие кнопки плагинов собраны под одной кнопкой** с окном-сеткой и названиями плагинов',
              '`glaze.chats` для плагинов перечисляет все лорбуки, которые применяются к чату',
              'в предпросмотре промпта и просмотре запросов видны дополнительные параметры запроса',
              'длинный негативный промпт для Naistera укладывается в лимит, а причина отказа показывается в ошибке',
              'публичные лорбуки персонажа показываются обычной группой, когда закрытых нет',
            ],
            en: [
              '**Tavo plugin global variables are now shared with the chat and ExtBlocks**',
              '**plugins\' floating buttons are gathered under one button** with a grid window and plugin names',
              '`glaze.chats` for plugins lists every lorebook that applies to the chat',
              'prompt preview and the requests view show extra request parameters',
              'a long negative prompt for Naistera fits the limit, and a refused request now says why',
              'a character\'s public lorebooks show as a plain group when there are no closed ones',
            ],
          },
        },
        {
          title: { ru: 'Исправления', en: 'Fixes' },
          items: {
            ru: [
              'нажатие на уведомление об уже открытом чате больше не перезагружает его, а прокручивает к сообщению',
              'нажатия у края кнопки отправки и круглых кнопок чата больше не теряются',
              'переменные Tavo-плагина, не влезшие в общий лимит, остаются в его собственном файле',
              'запросы через прокси с ответом 307/308 теперь доходят, но только на тот же хост',
              'жест «назад» при выделенных сообщениях снимает выделение',
              'счётчик регулярных выражений в пресете считает только включённые скрипты, а иконки пресетов появляются сразу',
            ],
            en: [
              'tapping a notification for the chat already on screen no longer reloads it and scrolls to the message',
              'taps near the edge of the send button and the round chat buttons are no longer lost',
              'Tavo plugin variables that do not fit the shared limit stay in the plugin\'s own file',
              'requests through a proxy that answers 307/308 now go through, but only to the same host',
              'the back gesture drops a message selection',
              'the regex counter in a preset counts only enabled scripts, and preset icons show up at once',
            ],
          },
        },
      ],
    },
    {
      version: '26.12.9',
      date: '2026-12-15',
      status: 'released',
      tag: 'v26.12.9',
      article: '26.12.9',
      title: { ru: 'Пресеты и поведение чата', en: 'Presets and chat behavior' },
      groups: [
        {
          title: { ru: 'Новое', en: 'New' },
          items: {
            ru: [
              'Отправка пустых блоков теперь настраивается для всего пресета',
              'Блоки в редакторе пресета удобнее перетаскивать: есть тактильная отдача и автопрокрутка',
              'Долгое нажатие на название блока открывает вставку блока выше или ниже',
              'Клавиатура, открытая панелью или диалогом поверх чата, больше не сдвигает чат',
            ],
            en: [
              'Empty-block sending is now a per-preset setting',
              'Prompt blocks are easier to drag, with haptic feedback and auto-scroll',
              'Long-pressing a block name opens insert above or below',
              'A keyboard opened by a sheet or dialog over the chat no longer moves the chat',
            ],
          },
        },
        {
          title: { ru: 'Исправления', en: 'Fixes' },
          items: {
            ru: [
              'Счётчик на кнопках действий пресета больше не обрезается',
              'Чат больше не убегает от перетаскиваемого курсора или маркера выделения',
            ],
            en: [
              'The count badge on preset utility buttons is no longer clipped',
              'The chat no longer runs away from a dragged edit caret or selection handle',
            ],
          },
        },
      ],
    },
    {
      version: '26.12.8',
      date: '2026-12-14',
      status: 'released',
      tag: 'v26.12.8',
      article: '26.12.8',
      title: { ru: 'Janitor, правки и имена', en: 'Janitor, edits and names' },
      groups: [
        {
          title: { ru: 'Новое', en: 'New' },
          items: {
            ru: [
              'Длинные имена на карточках персонажей уменьшаются до двух строк, короткие — растут до одной',
              'В карточке персонажа длинное имя бежит бегущей строкой',
              'Правка сообщения закрывается сразу, а запись уходит в фон',
            ],
            en: [
              'Long names on character cards shrink to two lines, short ones grow to one',
              'In the character sheet a long name runs as a ticker tape',
              'A message edit closes at once while the write runs in the background',
            ],
          },
        },
        {
          title: { ru: 'Исправления', en: 'Fixes' },
          items: {
            ru: [
              'Лор JanitorAI читается из последнего сообщения пользователя, а не только из системного',
              'Полноэкранные панели плагинов больше не сжимаются на дробной ширине экрана',
              'События, которые плагин Tavo отправляет сам, доходят до обработчика как есть — спасибо [@pusyagirrrl](https://github.com/pusyagirrrl)',
            ],
            en: [
              'JanitorAI lore is read from the latest user turn, not only from the system message',
              'Full-screen plugin panels are no longer squeezed on fractional screen widths',
              'Events a Tavo plugin emits itself reach its handler as sent — thanks to [@pusyagirrrl](https://github.com/pusyagirrrl)',
            ],
          },
        },
      ],
    },
    {
      version: '26.12.7',
      date: '2026-12-12',
      status: 'released',
      tag: 'v26.12.7',
      article: '26.12.7',
      title: { ru: 'Макросы, плагины и копирование', en: 'Macros, plugins and copying' },
      groups: [
        {
          title: { ru: 'Новое', en: 'New' },
          items: {
            ru: [
              'переменные в макросах: `{{.name}}` и `{{$name}}` с операторами ST',
              'макросы для переменных: `addvar`, `incvar`, `hasvar`, `deletevar`, `getvarkey` и `setvarkey`',
              'служебные макросы: `space`, `newline`, `noop`, `reverse`, `comment`, `banned`, `{{trim}}`; `roll` и `random` стали гибче',
              'макросы чата, карточки, модели и времени; `{{date}}` и `{{time}}` печатают как в ST',
              'плагины: сетевые хосты и разрешения выводятся из кода плагина',
              'плагины: `generation:prepare` добавляет контекст после истории',
              'о приложении: pusyagirrrl в авторах, danvitv с пометкой «до 0.8.0»',
            ],
            en: [
              'variables in macros: `{{.name}}` and `{{$name}}` with ST operators',
              'variable macros: `addvar`, `incvar`, `hasvar`, `deletevar`, `getvarkey` and `setvarkey`',
              'utility macros: `space`, `newline`, `noop`, `reverse`, `comment`, `banned`, `{{trim}}`; `roll` and `random` got more flexible',
              'chat, card, model and time macros; `{{date}}` and `{{time}}` print like ST',
              'plugins: network hosts and permissions are inferred from a plugin\'s code',
              'plugins: `generation:prepare` adds a context after the history',
              'about: pusyagirrrl among the authors, danvitv marked until 0.8.0',
            ],
          },
        },
        {
          title: { ru: 'Исправления', en: 'Fixes' },
          items: {
            ru: [
              'копирование сообщения берёт сохранённый текст, а не HTML после регулярки',
              'регулярные выражения и ключи лорбуков с флагом `u` работают: `\\p{L}` и эмодзи',
              'плагины: картинки из CSS (`url(files/...)`) больше не пропадают',
              'плагины: событие главного скрипта доходит до его панели',
              'плагины: плавающие окна не уходят под статус-бар на iOS',
            ],
            en: [
              'message copy takes the stored text, not the HTML after a regex',
              'regex scripts and lorebook keys with the `u` flag work: `\\p{L}` and emoji',
              'plugins: images from CSS (`url(files/...)`) no longer go blank',
              'plugins: an event from the main script reaches its own panel',
              'plugins: floating windows no longer sit under the status bar on iOS',
            ],
          },
        },
      ],
    },
    {
      version: '26.12.6',
      date: '2026-12-11',
      status: 'released',
      tag: 'v26.12.6',
      article: '26.12.6',
      title: { ru: 'Темы, лорбуки и статистика', en: 'Themes, lorebooks and stats' },
      groups: [
        {
          title: { ru: 'Новое', en: 'New' },
          items: {
            ru: [
              'Папки, фильтры, поиск и мультивыбор в списке тем',
              'Перетаскивание для ручной сортировки тем',
              'Поиск в шапке редактора лорбука и карточка «Настройки лорбука»',
              'Действия с векторами в меню лорбука, записи и мультивыборе',
              'Переключатель «Общее / по устройствам» и разбивка статистики по устройствам',
            ],
            en: [
              'Folders, filters, search and multi-select in the theme list',
              'Drag reordering for manual theme sorting',
              'Search in the lorebook editor header and a lorebook settings card',
              'Vector actions in lorebook, entry and multi-select menus',
              'An Overall / per-device picker and a per-device stats breakdown',
            ],
          },
        },
        {
          title: { ru: 'Исправления', en: 'Fixes' },
          items: {
            ru: [
              'Вход в Chub или проверка возраста вместо ошибки 403',
              'Редактируемое сообщение сохраняет полную высоту при поднятой клавиатуре',
              'Статистика использования переживает переустановку и синхронизируется',
            ],
            en: [
              'Chub sign-in or age verification instead of a 403 error',
              'The edited message keeps its full height with the keyboard up',
              'Usage statistics survive reinstalls and sync',
            ],
          },
        },
      ],
    },
    {
      version: '26.12.5',
      date: '2026-12-10',
      status: 'released',
      tag: 'v26.12.5',
      article: '26.12.5',
      title: { ru: 'Android, плагины и чат', en: 'Android, plugins and chat' },
      groups: [
        {
          title: { ru: 'Новое', en: 'New' },
          items: {
            ru: [
              '**установка обновлений на Android** прямо в приложении',
              'после импорта плагина из файла — предложение включить автообновления с Tavo Hub',
              'уведомление об обновлениях называет автора плагина в хабе',
            ],
            en: [
              '**in-app update install on Android**',
              'after importing a plugin from a file, an offer to follow its Tavo Hub updates',
              'the update notice names the plugin\'s hub author',
            ],
          },
        },
        {
          title: { ru: 'Исправления', en: 'Fixes' },
          items: {
            ru: [
              'память в промпте укладывается в окно истории, а не вытесняет её',
              'на Android поле редактирования сообщения больше не дёргает экран',
              'числовые поля генерации изображений не подменяют значение при вводе',
              'время чата считается, пока чат открыт',
            ],
            en: [
              'prompt memory fits the history window instead of crowding it out',
              'on Android the message editor no longer makes the screen jump',
              'image generation number fields keep what you type',
              'chat time is counted for as long as the chat is open',
            ],
          },
        },
      ],
    },
    {
      version: '26.12.4',
      date: '2026-12-09',
      status: 'released',
      tag: 'v26.12.4',
      article: '26.12.4',
      title: { ru: 'Лорбуки, аватары и плагины', en: 'Lorebooks, avatars and plugins' },
      groups: [
        {
          title: { ru: 'Новое', en: 'New' },
          items: {
            ru: [
              'Переработанный список лорбуков с карточкой настроек сверху',
              'Плоские строки в боковой панели на десктопе',
              'Обновление персонажа и лорбука из файла',
              'Размер аватара, баннерный стиль и кадрирование в темах',
              'Скорость генерации рядом с числом токенов',
              'Очистка данных плагина и сброс к умолчаниям',
              'Выбор всех скриптов, удаление из панели выделения и замена при импорте в регулярных выражениях',
              'Локальный кеш Google Fonts для офлайна',
            ],
            en: [
              'Reworked lorebook list with a settings card on top',
              'Flat rows in the desktop sidebar',
              'Updating a character and a lorebook from file',
              'Avatar size, banner style and cropping in themes',
              'Generation speed next to the token count',
              'Clearing plugin data and resetting to defaults',
              'Selecting all scripts, deleting from the selection bar and replacing on import in regex',
              'Local Google Fonts cache for offline use',
            ],
          },
        },
        {
          title: { ru: 'Исправления', en: 'Fixes' },
          items: {
            ru: [
              'Цвета чата в темах больше не остаются от старой темы, выбор цвета перестроен',
              'Шрифт в чате больше не подменяется при смене шрифта в теме',
              'Android: поле ввода больше не залипает на высоте клавиатуры после возврата в приложение',
            ],
            en: [
              'Chat colors in themes no longer stay from the previous theme, the color picker is rebuilt',
              'The chat font is no longer swapped when the theme font changes',
              'Android: the composer no longer stays stuck at keyboard height after returning to the app',
            ],
          },
        },
      ],
    },
    {
      version: '26.12.3',
      date: '2026-12-07',
      status: 'released',
      tag: 'v26.12.3',
      article: '26.12.3',
      title: { ru: 'Карточки из файла, авто-одобрение', en: 'Cards from file, auto-approve' },
      groups: [
        {
          title: { ru: 'Новое', en: 'New' },
          items: {
            ru: [
              'обновление существующей карточки персонажа из файла кнопкой `Update from file` рядом с экспортом',
              'подтверждение показывает несовпадение имени и что будет заменено, а чаты, саммари и книги памяти остаются на месте',
              'аватар заменяется только если в файле есть картинка, а встроенная книга персонажа — только если она есть в файле',
              'переключатель `Auto-approve drafts` в настройках книги памяти → автоматизация',
              'готовые черновики сразу становятся активными записями — и при фоновой, и при ручной или пакетной генерации',
              'при включении переключателя уже созданные черновики со статусом `pending_approval` тоже одобряются',
              'при включённом векторном поиске одобренные записи сразу индексируются',
            ],
            en: [
              'update an existing character card from a file with `Update from file` next to export',
              'the confirmation shows a name mismatch and what will be replaced, while chats, summaries and memory books stay intact',
              'the avatar is replaced only when the file contains an image, and the embedded character book only when the file contains one',
              '`Auto-approve drafts` switch under Memory Book Settings → Automation',
              'finished drafts become active entries right away — in background, manual and batch generation',
              'turning the switch on also approves already generated drafts with `pending_approval` status',
              'with vector search enabled, approved entries are indexed right away',
            ],
          },
        },
      ],
    },
    {
      version: '26.12.2',
      date: '2026-12-02',
      status: 'released',
      tag: 'v26.12.2',
      article: '26.12.2',
      title: { ru: 'Инспектор, ключи и память', en: 'Inspector, keys and memory' },
      groups: [
        {
          title: { ru: 'Новое', en: 'New' },
          items: {
            ru: [
              'запросы картинок из чата и из ExtBlock попадают в инспектор промптов: размер при успехе, код статуса и ответ провайдера при ошибке',
              'если провайдер вернул 422 со списком, в инспекторе видно, какое поле не приняли',
              'у Naistera и Routmy в инспекторе настоящий эндпоинт вместо неиспользуемого chat/custom',
              'подключение к OpenAI и Gemini для картинок работает без ключа — локальный сервер без авторизации подключается',
              'Gemini умеет отправлять ключ в `x-goog-api-key`: новый переключатель для прокси, а на `generativelanguage.googleapis.com` заголовок уходит всегда',
              'отдельного провайдера Custom больше нет — его заменили пути OpenAI и Gemini',
              'на Windows можно включить программный рендеринг, если драйверы мешают захвату',
              'поверхность чата пересоздаётся после падения WebView2 или рендерера',
            ],
            en: [
              'chat and ExtBlock image requests now land in the prompt inspector: size on success, status code and the provider\'s response on failure',
              'when the provider returns a 422 list, the inspector shows which field was refused',
              'Naistera and Routmy show their real endpoint instead of the unused chat/custom one',
              'OpenAI and Gemini image connections work without a key, so a local server without auth connects',
              'Gemini can send its key as `x-goog-api-key`: a new switch for proxies, and `generativelanguage.googleapis.com` always gets the header',
              'the separate Custom provider is gone, replaced by the OpenAI and Gemini paths',
              'on Windows a software rendering mode can be turned on when drivers break capture',
              'the chat surface is recreated after a WebView2 browser or renderer failure',
            ],
          },
        },
        {
          title: { ru: 'Исправления', en: 'Fixes' },
          items: {
            ru: [
              'память больше не зависает перед запросом к модели после восстановления старого бэкапа: векторы снова хранятся как BLOB, а старые текстовые строки чинятся при открытии базы',
              'битая строка эмбеддинга больше не приводит к огромному выделению памяти: невалидные векторы пропускаются, остальные работают',
              'список чатов и выбор сессии больше не пересканируют всю историю сообщений ради превью',
            ],
            en: [
              'memory recall no longer freezes before the model request after restoring an old backup: vectors are stored as BLOBs again and old text rows are repaired on open',
              'a malformed embedding row no longer causes a huge allocation: bad vectors are skipped while the rest keep working',
              'the chat list and session picker no longer rescan full message history to show previews',
            ],
          },
        },
      ],
    },
    {
      version: '26.12.1',
      date: '2026-12-02',
      status: 'released',
      tag: 'v26.12.1',
      article: '26.12.1',
      title: { ru: 'Референсы, перерисовка и карточки', en: 'References, redraw and cards' },
      groups: [
        {
          title: { ru: 'Новое', en: 'New' },
          items: {
            ru: [
              'все настройки референсов собраны в одну группу **References** вместо четырёх: `Character`, `Pictures` и `Text in the prompt`',
              'в `Character` теперь один выбор — `Avatar as a picture`, `Appearance as text` или `Don\'t send` — вместо пары переключателей, которую легко было понять неправильно',
              'в `Pictures` — аватар персоны, прошлые картинки, библиотека референсов и, на NovelAI, Precise Reference',
              'на NovelAI в `Text in the prompt` написано, почему ничего не отправляется, вместо переключателей, которые ничего не делают',
              'если модель не поддерживает картинки, показывается только выбор `Character` с текстовым вариантом и объяснением почему',
              'подписи и описания переписаны, чтобы было видно, что отправляет каждый переключатель',
            ],
            en: [
              'all reference settings are now one **References** group instead of four: `Character`, `Pictures`, and `Text in the prompt`',
              '`Character` is now a single picker — `Avatar as a picture`, `Appearance as text`, or `Don\'t send` — instead of a toggle and source pair that was easy to misread',
              '`Pictures` holds the persona avatar, previous images, the reference library and, on NovelAI, Precise Reference',
              'on NovelAI, `Text in the prompt` explains why nothing is sent instead of offering switches that do nothing',
              'a model without picture support shows only the `Character` picker with the text option and says why',
              'labels and descriptions rewritten to say what each switch sends',
            ],
          },
        },
        {
          title: { ru: 'Исправления', en: 'Fixes' },
          items: {
            ru: [
              'повторная генерация картинки-ошибки теперь показывает тост, если снова не удалась, а не выглядит как тап в никуда',
              '**Regenerate** больше не ждёт пост-обработку (чистильщик, ExtBlocks, память) и срабатывает сразу; картинка ExtBlock в сообщении перерисовывается сразу',
              'сброс карточки-ошибки, в промпте которой есть `]` (например, `[[masterpiece]]` у NovelAI), больше не обрезает промпт и не вываливает остаток в текст сообщения',
              'NovelAI больше не получает подписи референсов и инструкцию «скопируй внешность» — они попадали на саму картинку; внешность персонажа уходит простыми строками без заголовков',
              'виджеты карточек рендерятся так же, как в SillyTavern и Tavo',
              'подпись типа NovelAI в строке библиотеки референсов больше не вылезает за край при длинном переводе',
            ],
            en: [
              'redrawing an image that is already an error card now shows a toast when it fails again, instead of looking like a tap that did nothing',
              '**Regenerate** no longer waits for post-gen work (cleaner, ExtBlocks, memory) and starts at once; an ExtBlock picture in the message is redrawn right away',
              'resetting an error card whose prompt contains `]` (for example NovelAI `[[masterpiece]]`) no longer cuts the prompt at the first `]` and spills the rest into the message text',
              'NovelAI no longer gets reference captions or the "copy these appearances" instruction — they ended up drawn on the image; character appearance goes as bare lines without headings',
              'card widgets render the way SillyTavern and Tavo do',
              'the NovelAI type label in the reference library row no longer overflows on long translations',
            ],
          },
        },
      ],
    },
    {
      version: '26.11.2',
      date: '2026-11-26',
      status: 'released',
      tag: 'v26.11.2',
      article: '26.11.2',
      title: { ru: 'Эмбеддинги, NovelAI и прокрутка', en: 'Embeddings, NovelAI and scrolling' },
      groups: [
        {
          title: { ru: 'Новое', en: 'New' },
          items: {
            ru: [
              'на экране эмбеддингов можно пересобрать индекс **выбранных источников**',
              'в настройках картинок NovelAI для V4.5 и V5 появился раздел **Precise Reference**: тип референса, `Strength` и `Fidelity` (на V5 — `Prefer same outfit`)',
              'у каждой записи библиотеки референсов можно выбрать **свой тип**, а недоступный для модели тип откатывается к типу по умолчанию',
              'референсные картинки подгоняются под ближайший холст или размер: V4.5 — по соотношению сторон, V5 — под ближайший поддерживаемый размер',
            ],
            en: [
              'on the embeddings screen you can rebuild the index for **selected sources**',
              'NovelAI image settings for V4.5 and V5 get a **Precise Reference** section: reference type, `Strength` and `Fidelity` (on V5 — `Prefer same outfit`)',
              'each reference library entry can pick **its own type**, and a type the model does not offer falls back to the default',
              'reference images fit the closest canvas or size: V4.5 by aspect ratio, V5 to the closest supported size',
            ],
          },
        },
        {
          title: { ru: 'Исправления', en: 'Fixes' },
          items: {
            ru: [
              'перетаскивание по редактируемому сообщению больше не прокручивает чат рывками и не уводит его в другую сторону: он идёт за пальцем так же, как над остальными сообщениями',
            ],
            en: [
              'dragging over the message being edited no longer scrolls the chat jerkily or the wrong way: it follows the finger like a drag over other messages',
            ],
          },
        },
      ],
    },
    {
      version: '26.11.1',
      date: '2026-11-25',
      status: 'released',
      tag: 'v26.11.1',
      article: '26.11.1',
      title: { ru: 'Саммари, списки и векторы', en: 'Summary, lists and vectors' },
      groups: [
        {
          title: { ru: 'Новое', en: 'New' },
          items: {
            ru: [
              'сжатие истории: заметка вместо ошибки, группы настроек и раздел справки «Память»',
              'поле ввода работает во время правки сообщения и Stop сразу по нажатию',
              'список вариаций по тапу на счётчик',
              'скрытые персонажи по тройному тапу и горячей клавише',
              'списки Regex, лорбуков и персон как у пресетов; выбор привязок из обычных списков',
              'отдельный экран «Векторы» и приоритет запросов из чата',
              'настройки прокрутки: автопрокрутка при стриме и следование за полем ввода',
              'Gemini 4 и Gemini 3: уровни рассуждений по модели',
              'бэкап из более новой версии; установщик Windows с рантаймом и выбором папки',
            ],
            en: [
              'history compaction: a note instead of an error, grouped settings and a Memory glossary',
              'the composer works while a message is edited, Stop on the tap of Send',
              'variation list on tapping the counter',
              'hidden characters by triple tap and a desktop hotkey',
              'Regex, lorebooks and personas lists like presets; bindings picked from the regular lists',
              'a standalone Vectors screen and chat requests first in the queue',
              'scroll settings: auto-scroll while streaming and following the composer',
              'Gemini 4 and Gemini 3: reasoning levels per model',
              'backups from a newer version; a Windows setup with the runtime and a folder pick',
            ],
          },
        },
        {
          title: { ru: 'Исправления', en: 'Fixes' },
          items: {
            ru: [
              'ветка ручной вариации остаётся на ней',
              'скрытие выделенных сообщений срабатывает сразу и достаёт строки за пределами экрана',
              'регенерация поверх ошибки заменяет её',
              'клавиатура больше не поднимает поле ввода; кнопки прокрутки не перекрывают поле ввода',
              'уведомления на iOS и macOS больше не забирают аватары',
              'каталог JanitorAI на Windows больше не падает',
            ],
            en: [
              'a branch of a hand-made variation stays on that variation',
              'hiding a selection applies at once and reaches off-screen rows',
              'a regenerate over an error replaces it',
              'the keyboard no longer lifts the composer; scroll buttons stay out of the composer',
              'notifications on iOS and macOS no longer take avatars',
              'the JanitorAI catalog on Windows no longer crashes',
            ],
          },
        },
      ],
    },
    {
      version: '0.10.0',
      date: '2026-11-13',
      status: 'released',
      channel: 'beta',
      tag: 'v0.10.0',
      article: '0.10.0',
      title: { ru: 'Саммари, темы и Windows', en: 'Summary, themes and Windows' },
      groups: [
        {
          title: { ru: 'Новое', en: 'New' },
          items: {
            ru: [
              'Сжатие истории в блоки саммари: фоновое сжатие всего бэклога, блоки на месте сообщений, перегенерация в черновик',
              'Шапка, поле ввода и шторка чата в WebView, своя разметка чата в темах, импорт тем Tavo',
              'Альбомная ориентация на телефоне',
              'Модель чата создаёт и редактирует персонажей через инструменты',
              'Папки и множественный выбор в списке regex',
              'Лорбуки за несколько запросов, ожидание очереди JanitorAI',
              'Провайдер TensorArt',
              'Свой установщик для Windows и обновление из приложения',
              'Обновлён NoriMyn, правленая копия сохраняется как Old NoriMyn',
            ],
            en: [
              'History compaction into summary blocks: the whole backlog in the background, blocks in place of their messages, regeneration into drafts',
              'Chat header, composer and drawer in the WebView, chat layouts in themes, Tavo theme import',
              'Phone landscape layout',
              'The chat model creates and edits characters through tools',
              'Folders and multi-select in the regex list',
              'Lorebooks built in several requests, JanitorAI queue waited out',
              'TensorArt provider',
              'A Windows setup of our own, with in-app updates',
              'NoriMyn updated, an edited copy is kept as Old NoriMyn',
            ],
          },
        },
        {
          title: { ru: 'Исправления', en: 'Fixes' },
          items: {
            ru: [
              'Клавиатура не сдвигает вид чата, шторка не выходит за экран',
              'Поиск по чату за пределами загруженной истории',
              'Импорт большого бэкапа Tavo не зависает',
              'Loopback-серверы на iOS после возврата из фона',
              'Множество правок интерфейса на телефоне и ПК',
            ],
            en: [
              'The keyboard no longer pans the chat, the drawer stays on screen',
              'Chat search past the loaded history',
              'A large Tavo backup import no longer hangs',
              'Loopback servers on iOS after returning from the background',
              'Many interface fixes on phone and desktop',
            ],
          },
        },
      ],
    },
    {
      version: '0.9.0',
      date: '2026-10-18',
      status: 'released',
      channel: 'beta',
      tag: 'v0.9.0',
      article: '0.9.0',
      title: { ru: 'Плагины и ExtBlocks', en: 'Plugins and ExtBlocks' },
      groups: [
        {
          title: { ru: 'Новое', en: 'New' },
          items: {
            ru: [
              'Плагины: Tavo Hub, матрица разрешений, история запросов, панели поверх чата, свой API-пресет на функцию',
              'ExtBlocks как в оригинале: триггеры, rewrite и accumulation, блок в тексте сообщения, профили генерации, макросы, Context Builder, скрипты',
              'NoAssistant снова в пресете, макросы в стоп-строке',
              'Экспорт бэкапа без API-ключей',
              'Фильтр по типу запросов в инспекторе',
              'Обновлён Renri, правленая копия сохраняется как Old Renri',
            ],
            en: [
              'Plugins: Tavo Hub, a permission matrix, a request history, panels over the chat, an API preset per feature',
              'ExtBlocks like the original: triggers, rewrite and accumulation, blocks in the message text, generation profiles, macros, the Context Builder, scripts',
              'NoAssistant back on the preset, macros in its stop string',
              'Backup export without API keys',
              'A request type filter in the inspector',
              'Renri updated, an edited copy is kept as Old Renri',
            ],
          },
        },
        {
          title: { ru: 'Исправления', en: 'Fixes' },
          items: {
            ru: [
              'Чат не зависает на зациклившемся display-regex',
              'Персона из чата учитывает привязки к чату и персонажу',
              'Причина неудачного «Продолжить» в уведомлении',
              'Счётчик токенов после регенерации, текст в звёздочках в уведомлениях',
              'Старые запросы не пропадают из инспектора',
              'Сохранение картинок в «Фото» на iOS',
              'Множество правок интерфейса на телефоне и ПК',
            ],
            en: [
              'The chat no longer freezes on a runaway display regex',
              'The persona picked from a chat follows chat and character bindings',
              'A failed Continue says why',
              'The token count after a regen, asterisk text in notifications',
              'Old requests stay in the inspector',
              'Chat images save to Photos on iOS',
              'A great many interface fixes on phone and desktop',
            ],
          },
        },
      ],
    },
    {
      version: '0.8.2',
      date: '2026-10-12',
      status: 'released',
      channel: 'beta',
      tag: 'v0.8.2',
      article: '0.8.2',
      title: { ru: 'Перевод и гиды', en: 'Translation and guides' },
      groups: [
        {
          title: { ru: 'Новое', en: 'New' },
          items: {
            ru: [
              'Перевод сообщений и черновика: модель чата, DeepL, Google, Яндекс или LibreTranslate, автоперевод',
              'Гиды по экранам, которые можно перепройти из меню',
              'Поле «Внешность» у персонажа для генерации картинок без референсов',
              'Страницы авторов JanitorAI и Chub, новый лист фильтров',
              'Автоиндексация векторов в лорбуках',
              'Восстановлен импорт бэкапа Tavo (.tbk)',
              'Тема устройства: тип темы и отдельные темы для светлого и тёмного режима',
              'Журналы и отчёты о сбоях на устройстве',
            ],
            en: [
              'Message and draft translation: the chat model, DeepL, Google, Yandex or LibreTranslate, with auto-translation',
              'Screen guides you can replay from the menu',
              'A character Appearance field for image generation without references',
              'JanitorAI and Chub creator pages, a new filter sheet',
              'Vector auto-indexing for lorebooks',
              'Tavo backup import (.tbk) is back',
              'Device theme: a theme type and separate themes for light and dark mode',
              'On-device logs and crash reports',
            ],
          },
        },
        {
          title: { ru: 'Исправления', en: 'Fixes' },
          items: {
            ru: [
              'Предупреждение об упоре в лимит токенов ответа и проверка бюджета контекста',
              'Лимит JanitorAI в 120k токенов на лорбук обходится в свежих чатах, повторный вход при 401',
              'Синхронизация API-ключей и раскладки чата',
              'Адрес эндпоинта перестраивается при смене протокола',
              'Встроенные пресеты видны с первого запуска, вернулись бейджи SET/GET',
              'extBlocks учитывают список контекста, apply_regex и {{persona}}',
              'Множество правок интерфейса на телефоне и ПК',
            ],
            en: [
              'A warning when a reply hits the output token cap, and a context budget check',
              'JanitorAI\'s 120k-token lorebook cap worked around in fresh chats, a re-login on 401',
              'API keys and the chat layout sync',
              'The endpoint URL is rebuilt when the protocol changes',
              'Built-in presets show up from the first launch, SET/GET badges are back',
              'extBlocks honour the context list, apply_regex and {{persona}}',
              'A great many interface fixes on phone and desktop',
            ],
          },
        },
      ],
    },
    {
      version: '0.8.1',
      date: '2026-10-07',
      status: 'released',
      channel: 'beta',
      tag: 'v0.8.1',
      article: '0.8.1',
      title: { ru: 'Хотфикс', en: 'Hotfix' },
      groups: [
        {
          items: {
            ru: [
              'Обновление базы с 0.7.x больше не падает, потерянные индексы восстанавливаются',
              'Работает галочка направленной имперсонизации',
              'Экспорт из меню карточки персонажа',
              'Кнопка «наверх» стоит над кнопкой «вниз»',
              'Вкладка «Изображения» в карточке приведена в порядок',
              'JannyAI открывается через WebView в обход проверки Cloudflare',
              'Понятные ошибки загрузки моделей и проверки подключения в картинках',
              'Блок языка в Shino просит английский',
              'Сборка для Linux на WPE WebKit 2.54 без libwpe',
            ],
            en: [
              'Upgrading a 0.7.x database no longer crashes, and lost indexes are restored',
              'The guided impersonation checkmark works',
              'Export from the character sheet menu',
              'The back-to-top button sits above the scroll-down button',
              'A tidied-up Images tab in the character sheet',
              'JannyAI loads through a WebView past the Cloudflare check',
              'Readable model-fetch and connection errors for image generation',
              'The Shino language block asks for English',
              'A Linux build on WPE WebKit 2.54 without libwpe',
            ],
          },
        },
      ],
    },
    {
      version: '0.8.0',
      date: '2026-10-04',
      status: 'released',
      channel: 'beta',
      tag: 'v0.8.0',
      // Release notes link to this post instead of the GitHub release page.
      article: '0.8.0',
      title: { ru: 'Каталоги, картинки и ПК', en: 'Catalogs, images and desktop' },
      groups: [
        {
          title: { ru: 'Чат', en: 'Chat' },
          items: {
            ru: [
              'Две выдвижные панели чата объединены в одну с вкладками, панель под полем ввода стала удобнее',
              'Кнопки над полем ввода настраиваются; «Продолжить» стало отдельной кнопкой',
              'Вставка до четырёх изображений в сообщение, в том числе из буфера обмена',
              'Кнопки быстрой вставки *звёздочек* и «кавычек» — в «Действиях» и в полноэкранном редакторе',
              'Каждое сообщение помечено персоной, от которой оно отправлено',
              'Метка в чате, откуда начинается история в промпте',
              'Инспектор промпта: таймлайн запросов и разбивка по токенам',
              'Карточка контекста под шапкой чата: что попадёт в запрос, а что отрезано',
              'Кнопка «наверх» и подтверждение удаления сообщений',
            ],
            en: [
              'The two chat drawers merged into one tabbed panel, and the composer row got more convenient',
              'Configurable composer buttons; Continue became a button of its own',
              'Paste up to four images into a message, from the clipboard included',
              'Quick-insert buttons for *asterisks* and "quotes", in Actions and the fullscreen editor',
              'Every user message is stamped with the persona that sent it',
              'A marker showing where the prompt\'s history begins',
              'Prompt inspector: a request timeline and a token breakdown',
              'A context card under the chat header: what makes the request, and what got cut',
              'A back-to-top button and a confirmation before deleting messages',
            ],
          },
        },
        {
          title: { ru: 'Память и лор', en: 'Memory and lore' },
          items: {
            ru: [
              'Единое окно памяти с новым поиском и сводками',
              'Отдельные пресеты для эмбеддингов, векторизация всего лорбука одной кнопкой',
            ],
            en: [
              'A unified Memory sheet with reworked search and summaries',
              'Separate embedding presets, vectorize a whole lorebook in one go',
            ],
          },
        },
        {
          title: { ru: 'Картинки', en: 'Images' },
          items: {
            ru: [
              'Нативный NovelAI, включая референсы V4.5',
              'ComfyUI со своими воркфлоу и импортом API-workflow',
              'xAI Imagine, OpenRouter, Electron Hub, A1111 и библиотека стилей',
              'Произвольные ширина и высота, правки Naistera',
            ],
            en: [
              'Native NovelAI, V4.5 references included',
              'ComfyUI with custom workflows and API-workflow import',
              'xAI Imagine, OpenRouter, Electron Hub, A1111 and a style library',
              'Custom width and height, plus Naistera fixes',
            ],
          },
        },
        {
          title: { ru: 'Каталог', en: 'Catalog' },
          items: {
            ru: [
              'Аккаунт Chub, нативные фильтры поиска и лента Timeline',
              'DataCat на новом Client API',
              'Импорт персонажей по ссылке с большего числа сайтов',
              'Размытие NSFW/NSFL-изображений с показом по нажатию',
              'Популярные пользовательские теги JanitorAI в фильтрах',
            ],
            en: [
              'Chub account, native search filters and the Timeline feed',
              'DataCat moved onto its new Client API',
              'Import characters by URL from more sites',
              'NSFW/NSFL images blurred until revealed',
              'JanitorAI\'s popular custom tags in the filters',
            ],
          },
        },
        {
          title: { ru: 'Пресеты и API', en: 'Presets and API' },
          items: {
            ru: [
              'Новый пресет по умолчанию для свежей установки — Shino',
              'Токенайзеры под каждую модель: Claude, Gemini, Llama, Qwen, DeepSeek, Mistral и другие',
              'Обрезка истории в режиме, дружественном к кэшированию',
              'Постобработка промпта как в SillyTavern для кастомных эндпоинтов',
              'Поддержка NoAssistant, Responses API как отдельный протокол',
              'Экономные параметры генерации для новых подключений и сброс настроек API',
            ],
            en: [
              'A new default preset for a fresh install — Shino',
              'Tokenizers for every model: Claude, Gemini, Llama, Qwen, DeepSeek, Mistral and more',
              'History trimming in a cache-friendly mode',
              'SillyTavern-style prompt post-processing for custom endpoints',
              'NoAssistant support, Responses API as a protocol of its own',
              'Lean generation defaults for new connections and a reset for API settings',
            ],
          },
        },
        {
          title: { ru: 'ПК и интерфейс', en: 'Desktop and UI' },
          items: {
            ru: [
              'Три колонки, плавающие окна, горячие клавиши',
              'Нижние листы на ПК открываются окнами по центру',
              'Сетка «Инструменты» настраивается, как стартовый экран Windows Phone',
              'Папки в пресетах и других списках, сортировка и мультивыбор',
              'Единый стиль экранов, окон, шторок и переключателей',
              'Вишнёвый акцент и обновлённый логотип',
            ],
            en: [
              'Three columns, floating windows, keyboard shortcuts',
              'Bottom sheets open as centred windows on desktop',
              'A Tools grid you can rearrange like a Windows Phone start screen',
              'Folders, sorting and multi-select across presets and other lists',
              'One style for every screen, window, sheet and switch',
              'A cherry accent and a refreshed logo',
            ],
          },
        },
        {
          title: { ru: 'Персонажи и расширения', en: 'Characters and extensions' },
          items: {
            ru: [
              'JAR закончен и полностью встроен в Glaze',
              'extBlocks больше не эксперимент: импорт блоков оригинального расширения',
              'Настройки извлечения JanitorAI сведены в одну, гайд при первом открытии каталога',
            ],
            en: [
              'JAR is finished and fully built into Glaze',
              'extBlocks leave Experimental: the original extension\'s blocks import',
              'JanitorAI extraction settings merged into one, a catalog guide on first open',
            ],
          },
        },
        {
          title: { ru: 'Прочее', en: 'Other' },
          items: {
            ru: [
              'Пакет pacman и переносимый .tar.zst для Linux, APK для arm32',
              'Восстановление активной персоны из бэкапа SillyTavern',
              'Studio уходит на полный реворк',
            ],
            en: [
              'A pacman package and a portable .tar.zst for Linux, an arm32 APK',
              'The active persona is restored from a SillyTavern backup',
              'Studio goes in for a complete rework',
            ],
          },
        },
      ],
    },
    {
      version: '0.7.0-a',
      date: '2026-08-07',
      status: 'released',
      channel: 'beta',
      tag: 'v0.7.0-a',
      title: { ru: 'Исправления и Linux', en: 'Fixes and Linux' },
      groups: [
        {
          items: {
            ru: [
              'Вариации персонажа: отдельный раздел, их легко найти и безопасно менять',
              'Импорт нескольких лорбуков и пресетов за раз',
              'Песочница JS-моста расширений стала строже',
              'Инспектор промпта переведён на русский',
              'Сборка .deb для Linux',
              'Исправлены пустой чат на Windows, гонка WebView на iOS и импорт бэкапа',
            ],
            en: [
              'Character variations became their own destination, easy to find and safe to manage',
              'Import several lorebooks and presets at once',
              'A stricter sandbox for the extension JS bridge',
              'Prompt Inspector localized',
              'A .deb build for Linux',
              'Fixed the blank chat on Windows, an iOS WebView race and backup import',
            ],
          },
        },
      ],
    },
    {
      version: '0.7.0',
      date: '2026-07-28',
      status: 'released',
      channel: 'beta',
      tag: 'v0.7.0',
      title: { ru: 'Переписан на Flutter', en: 'Rewritten in Flutter' },
      groups: [
        {
          title: { ru: 'Основа', en: 'Foundation' },
          items: {
            ru: [
              'Приложение переписано с нуля на Flutter: нативные Android, iOS и Windows',
              'Данные в SQLite, бэкапы в формате .glz, восстановление после сбоев',
              'Каналы сборок: стабильная и тестовая версии ставятся рядом',
              'Проверка обновлений внутри приложения',
            ],
            en: [
              'Rewritten from scratch in Flutter: native Android, iOS and Windows',
              'Data in SQLite, .glz backups, crash recovery',
              'Build channels: stable and testing builds install side by side',
              'In-app update check',
            ],
          },
        },
        {
          title: { ru: 'Чат', en: 'Chat' },
          items: {
            ru: [
              'Новый рендер сообщений, свайп вправо для перегенерации',
              'Имперсонация и гайдед-генерация',
              'Инспектор промпта: контекст, превью и покрытие лорбуков в одном окне',
              'Список чатов показывает идущую генерацию и непрочитанные ответы',
              'Вибрация при ответе бота, выбор диапазона сообщений',
            ],
            en: [
              'A new message renderer, swipe right to regenerate',
              'Impersonation and guided generation',
              'Prompt Inspector: context, preview and lorebook coverage in one place',
              'The chat list shows live generation and unread replies',
              'Vibration on a bot reply, range-select messages',
            ],
          },
        },
        {
          title: { ru: 'Персонажи', en: 'Characters' },
          items: {
            ru: [
              'Каталог: JanitorAI с лорбуками, DataCat, Chub, JannyAI',
              'Голокарты: случайные персонажи с наклоном от гироскопа',
              'Подборка «Наш выбор» с персонажами от авторов',
              'Удаление с эффектом рассыпания',
            ],
            en: [
              'Catalog: JanitorAI with lorebooks, DataCat, Chub, JannyAI',
              'Holocards: random characters that tilt with the gyroscope',
              '"Our Picks": characters curated by the authors',
              'A dust-disintegration delete',
            ],
          },
        },
        {
          title: { ru: 'API и эксперименты', en: 'API and experiments' },
          items: {
            ru: [
              'Свои параметры запроса, переключатели параметров генерации, глубина истории рассуждений',
              'Кэширование промптов Anthropic',
              'Glaze Studio и расширения ExtBlocks за флагом «Экспериментальные функции»',
              'Зал славы тестеров с титрами в стиле «Звёздных войн»',
            ],
            en: [
              'Custom request parameters, generation-parameter toggles, reasoning history depth',
              'Anthropic prompt caching',
              'Glaze Studio and ExtBlocks extensions, behind Experimental Features',
              'A Hall of Fame for testers with a Star Wars crawl',
            ],
          },
        },
      ],
    },
    {
      version: '0.6.3-alpha',
      date: '2026-05-04',
      status: 'released',
      channel: 'alpha',
      tag: 'v0.6.3-alpha',
      title: { ru: 'Синхронизация без конфликтов', en: 'Sync without conflicts' },
      groups: [
        {
          items: {
            ru: [
              'Окно конфликтов синхронизации, синхронизация галереи в Google Drive',
              'Импорт персонажа по ссылке',
              'Импорт чатов в ПК-интерфейсе',
              'Виртуальный скролл в списке диалогов',
              'Диагностика зависаний воркера с копированием отчёта',
            ],
            en: [
              'A sync conflict screen, gallery sync for Google Drive',
              'Import a character by URL',
              'Chat import in the desktop layout',
              'Virtual scrolling in the dialog list',
              'Worker-timeout diagnostics with a copyable report',
            ],
          },
        },
      ],
    },
    {
      version: '0.6.2-alpha',
      date: '2026-05-04',
      status: 'released',
      channel: 'alpha',
      tag: 'v0.6.2-alpha',
      title: { ru: 'Бэкапы Tavo', en: 'Tavo backups' },
      groups: [
        {
          items: {
            ru: ['Парсер бэкапов Tavo переписан под настоящий формат FlatBuffer', 'Данные больше не теряются после перезапуска'],
            en: ['The Tavo backup parser rewritten for the real FlatBuffer format', 'No more data loss after a restart'],
          },
        },
      ],
    },
    {
      version: '0.6.1-alpha',
      date: '2026-05-03',
      status: 'released',
      channel: 'alpha',
      tag: 'v0.6.1-alpha',
      title: { ru: 'Хотфикс', en: 'Hotfix' },
      groups: [
        {
          items: {
            ru: ['reasoning_effort не отправляется, если выключен', 'Любой параметр генерации можно не отправлять', 'Выбор файла бэкапа снова открывается на Android'],
            en: ['reasoning_effort is not sent when disabled', 'Any generation parameter can be omitted', 'The backup file picker opens on Android again'],
          },
        },
      ],
    },
    {
      version: '0.6.0-alpha',
      date: '2026-05-03',
      status: 'released',
      channel: 'alpha',
      tag: 'v0.6.0-alpha',
      title: { ru: 'Облако и память', en: 'Cloud and memory' },
      groups: [
        {
          items: {
            ru: [
              'Облачная синхронизация через Dropbox и Google Drive, с шифрованием по желанию',
              'Книги памяти: черновики сводок и их внедрение в контекст',
              'Векторный поиск по лорбукам: несколько векторов на запись, поиск по ключам и по смыслу одновременно',
              'Токенизатор и разбивка контекста по токенам',
              'Галерея персонажа, импорт и экспорт CharX/ZIP',
              'Редактирование блока рассуждений',
              'Провайдер изображений rout.my и полные эндпоинты OpenAI',
              'Меньше расход батареи во время генерации',
            ],
            en: [
              'Cloud sync via Dropbox and Google Drive, optionally encrypted',
              'Memory books: summary drafts and their injection into context',
              'Vector lorebook retrieval: multiple vectors per entry, keyword and semantic search together',
              'A tokenizer and a token breakdown of the context',
              'Character gallery, CharX/ZIP import and export',
              'Editing the reasoning block',
              'rout.my image provider and full OpenAI image endpoints',
              'Less battery drain while generating',
            ],
          },
        },
      ],
    },
    {
      version: '0.5.1-alpha',
      date: '2026-04-12',
      status: 'released',
      channel: 'alpha',
      tag: 'v0.5.1-alpha',
      title: { ru: 'Удобство на ПК', en: 'Desktop comfort' },
      groups: [
        {
          items: {
            ru: [
              'Перетаскивание карточек персонажей в окно на ПК',
              'Размер шрифта и выбор своего шрифта',
              'Подсказка, когда чат не помещается в контекст',
              'Импорт и экспорт пресетов вместе с гайдед-промптами и regex',
              'Обновлённый онбординг, пресет Shino по умолчанию',
            ],
            en: [
              'Drag and drop character cards onto the window on PC',
              'Font size and custom font selection',
              'A hint when the chat overflows the context',
              'Preset import/export with guided prompts and regex',
              'Reworked onboarding, Shino as the default preset',
            ],
          },
        },
      ],
    },
    {
      version: '0.5.0-alpha',
      date: '2026-04-09',
      status: 'released',
      channel: 'alpha',
      tag: 'v0.5.0-alpha',
      title: { ru: 'Windows и Linux', en: 'Windows and Linux' },
      groups: [
        {
          items: {
            ru: [
              'Первые сборки для Windows и Linux (установщик, AppImage, deb, pacman)',
              'Генерация изображений прямо в чате и просмотрщик с промптом',
              'Гайдед-генерация',
              'Глоссарий терминов',
              'Горячие клавиши, Enter для отправки с физической клавиатуры',
              'Фоновая генерация на iOS',
            ],
            en: [
              'First Windows and Linux builds (installer, AppImage, deb, pacman)',
              'Inline image generation and a viewer showing the prompt',
              'Guided generation',
              'A glossary of terms',
              'Keyboard shortcuts, Enter to send on a physical keyboard',
              'Background generation on iOS',
            ],
          },
        },
      ],
    },
    {
      version: '0.4.0-alpha',
      date: '2026-03-29',
      status: 'released',
      channel: 'alpha',
      tag: 'v0.4.0-alpha',
      title: { ru: 'Первая публичная альфа', en: 'First public alpha' },
      groups: [
        {
          items: {
            ru: [
              'Android и iOS, приложение на Vue 3 и Capacitor',
              'Пресеты, карточки V2, лорбуки и regex из SillyTavern',
              'Макросы: переменные, случайный выбор, кубики',
              'Нативные рассуждения в отдельном блоке',
              'Статистика, темы, фоновая генерация с уведомлениями',
            ],
            en: [
              'Android and iOS, built on Vue 3 and Capacitor',
              'SillyTavern presets, V2 cards, lorebooks and regex',
              'Macros: variables, random choices, dice',
              'Native reasoning in its own block',
              'Statistics, theming, background generation with notifications',
            ],
          },
        },
      ],
    },
  ],
};
