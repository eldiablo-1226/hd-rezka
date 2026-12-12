## 1. Платформенный слой без изменения поведения на iOS

- [x] 1.1 Создать `app/HDrezka/Platform/Platform.swift`: `Platform.idiom` (`.phone`, `.pad`, `.mac`), `Platform.usesCompactLayout`, `PlatformImage` с получением JPEG, `Platform.copy(_:)`, `Platform.isVoiceOverRunning`, `Platform.isReduceMotionEnabled`, `Platform.announce(_:)`, цвета `Color.platformGroupedBackground` и соседние
- [x] 1.2 Создать `app/HDrezka/Platform/PlatformViewModifiers.swift`: `inlineNavigationTitle()`, `noAutocapitalization()`, обёртки над `keyboardType`, `ToolbarItemPlacement.trailingAction`, `playerCover(item:onDismiss:content:)`. На iOS каждая зовёт тот же модификатор, что стоит в коде сейчас
- [x] 1.3 Создать `app/HDrezka/Platform/Notice.swift` с `presentSuccess(_:)` и `presentFailure(_:)` (на iOS — прежние вызовы AlertKit с теми же значком, стилем и откликом). Перенести туда `announce` и `presentFailure` из `Views/Common/Extensions.swift`. Заменить пять прямых вызовов `AlertKitAPI.present` в `HomeView.swift`, `DownloadParamsSheet.swift`, `CollectionsListViewComponent.swift`, `CollectionsListViewComponentIpad.swift`
- [x] 1.4 Заменить шесть проверок `UIDevice.current.userInterfaceIdiom` (`ContentView`, `MovieListView`, `CatalogListingView`, `DetailsCatalogSections`, `SearchResultsView`, `BookmarkListGridComponent`) на `Platform`
- [x] 1.5 Заменить прямые обращения к `UIAccessibility`, `UIPasteboard`, `UIColor`/`Color(uiColor:)`, `UIImage` в экранах и плеере на слой. Убрать `import UIKit` из файлов, где он больше не нужен
- [x] 1.6 Заменить в экранах `navigationBarTitleDisplayMode`, `textInputAutocapitalization`, `keyboardType`, `.topBarTrailing`, `fullScreenCover` на обёртки из 1.2
- [x] 1.7 Добавить `DownloadDestination.available` (на iOS — все три назначения) и перевести на него выбор в `BehaviorSettingsView.swift`
- [x] 1.8 Тесты: создать `app/HDrezkaTests/PlatformSupportTests.swift` (тип устройства на симуляторе, `DownloadDestination.available` на iOS, чтение записи `downloads.json` с каждым назначением). Запустить `./regen.sh` и команду из `## Checks`: все тесты проходят, сборка iOS без новых предупреждений об устаревших API

## 2. Таргет HDrezkaMac собирается и запускается

- [x] 2.1 В `app/project.yml` добавить таргеты `HDrezkaMac` (`platform: macOS`, macOS 14.0, `PRODUCT_NAME: HDrezka`, bundle ID `me.keet.HDRezka` в Release и `me.keet.HDRezka.dev` в Debug, без AlertKit, ad-hoc подпись) и `HDrezkaMacTests`, схему `HDrezkaMac` (язык `ru`, регион `RU`), Info.plist в `app/HDrezkaMac/Info.plist` (схема `hdr://`, `NSAppTransportSecurity`, категория, минимальная версия). Исключить `HDrezka/Info.plist` из источников Mac. Блоки таргета и схемы `HDrezka` не менять
- [x] 2.2 В `app/build.sh` добавить `PLATFORM=mac`: схема `HDrezkaMac`, `-destination 'platform=macOS'`, свой каталог DerivedData. Без переменной поведение прежнее. Обновить комментарий в шапке скрипта
- [x] 2.3 Добавить размеры значка для Mac в `Assets.xcassets/AppIcon.appiconset` так, чтобы значок iOS не изменился
- [x] 2.4 Дописать ветки macOS в слой `Platform/` (AppKit: `NSPasteboard`, `NSImage`, `NSWorkspace.accessibilityDisplayShouldReduceMotion`, `NSAccessibility`, `NSColor`). Обёртки модификаторов на Mac — пустая операция или аналог, `playerCover` — лист с минимальным размером
- [x] 2.5 Закрыть `App/AppDelegate.swift` и расширение `UINavigationController` в `Extensions.swift` условием `#if os(iOS)`. Создать `App/AppDelegateMac.swift` (`NSApplicationDelegate`), вынести общую настройку запуска в одну функцию, выбрать адаптер делегата в `HDRezkaApp.swift` по платформе
- [x] 2.6 Разделить плеер: общий `Coordinator` работает через протокол-хозяина, iOS-представление остаётся в `PlayerViewComponent.swift`, новое `Player/PlayerViewComponentMac.swift` — `NSViewRepresentable` над `AVPlayerView`. `AVAudioSession` и наблюдатели `UIApplication` — только iOS
- [x] 2.7 В `DownloadManager.swift` закрыть Photos и обработчик фоновой сессии условием `#if os(iOS)`, на Mac `session` всегда обычная
- [x] 2.8 Добавить `macOS 15.0` и `macOS 26.0` во все проверки `#available(iOS 18.0, *)` и `#available(iOS 26.0, *)`. На Mac корень окна — `ContentViewIpad`
- [x] 2.9 Запустить `PLATFORM=mac ./build.sh mac` и устранить оставшиеся ошибки компиляции (стили списков, `EditButton`, `persistentSystemOverlays` и другое, что покажет компилятор) через слой `Platform/`, не меняя ветку iOS
- [x] 2.10 Тесты: создать `app/HDrezkaTests/TestHosting.swift` (общий способ положить представление в окно), закрыть тесты раскладки iPhone и iPad условием `#if os(iOS)` в восьми файлах с `UIHostingController`. `PLATFORM=mac ./build.sh mac test` собирается и проходит, команда из `## Checks` проходит на iOS

## 3. Поведение на Mac: плеер, загрузки, уведомления

- [x] 3.1 Тосты на Mac: `NoticeCenter` (`@MainActor`) и модификатор `noticeOverlay()` на корне окна в `HDRezkaApp.swift`. Строка со значком на `.regularMaterial` исчезает сама, новый тост заменяет прежний, VoiceOver получает объявление
- [x] 3.2 Загрузки на Mac: `DownloadDestination.available` без `.gallery`. Сохранённая настройка `downloadDestination = gallery` и запись `.gallery` в `downloads.json` обрабатываются как `.app`. `.files` перемещает файл в папку «Загрузки» пользователя под именем `suggestedFileName`. При ошибке перемещения файл остаётся в загрузках приложения с назначением `.app`
- [x] 3.3 Скрыть на Mac переключатель фоновой сессии в `BehaviorSettingsView.swift` и подпись про Photos, не меняя экран на iOS
- [x] 3.4 Плеер на Mac: позиция сохраняется при закрытии представления и по `NSApplication.willTerminateNotification`, автопереход к следующей серии и «Сейчас играет» работают через общий `Coordinator`. Лист плеера в `DetailsViewComponent.swift` и `DownloadsView.swift` закрывается кнопкой и клавишей Esc
- [x] 3.5 Ссылка `hdr://` на Mac открывает фильм в текущей вкладке через существующий `onOpenURL` в `ContentView`. Проверить, что схема зарегистрирована в `app/HDrezkaMac/Info.plist`
- [x] 3.6 Новые строки интерфейса, если появились, добавить в `Resources/ru.lproj`, `uk.lproj`, `en.lproj`
- [x] 3.7 Тесты в `PlatformSupportTests.swift`: список назначений на Mac, запись `.gallery` на Mac читается и не теряется, `.files` кладёт файл в подставную папку «Загрузки», отказ перемещения оставляет файл в приложении, второй тост заменяет первый. Ожидания ограничены по времени. Прогнать `PLATFORM=mac ./build.sh mac test` и команду из `## Checks`

## 4. Ручная проверка и документация

- [ ] 4.1 Запустить Mac-сборку и пройти сценарий: главная, каталог, поиск, страница фильма, воспроизведение с перемоткой и закрытием, повторное открытие с той же позиции, трейлер, загрузка в приложение и в «Загрузки», вход и выход из аккаунта. Найденные падения исправить
- [x] 4.2 Убедиться, что после прогона тестов Mac-таргета cookie и настройки под `me.keet.HDRezka` не изменились
- [x] 4.3 Обновить `README.md`: в разделе сборки описать `PLATFORM=mac ./build.sh` и минимальную macOS 14. Комментарии в `project.yml` — про повтор списка пакетов и про AlertKit только для iOS
- [x] 4.4 Тесты: полный прогон `HDrezkaTests` на симуляторе iPhone командой тестов проекта и `PLATFORM=mac ./build.sh mac test`. Оба проходят, `./build-ipa.sh` собирает IPA как раньше
