# Design: нативная сборка для macOS

## Контекст

- `app/project.yml` описывает один таргет приложения `HDrezka` (`platform: iOS`, iOS 17.0) и тесты `HDrezkaTests`, которые живут внутри приложения-хоста (`TEST_HOST`). Проект генерирует XcodeGen, `HDrezka.xcodeproj` в git нет.
- UIKit импортируют 8 файлов, но символы UIKit и API только для iOS встречаются в 35 файлах:
  - `UIDevice.current.userInterfaceIdiom` — 6 мест, от него зависит выбор раскладки iPhone или iPad;
  - `UIAccessibility` — 8 мест (`announce`, проверки «уменьшить движение»);
  - AlertKit — 5 вызовов `AlertKitAPI.present` в 4 файлах плюс `presentFailure` в `Extensions.swift`;
  - `AVPlayerViewController` через `UIViewControllerRepresentable`, `AVAudioSession`, `UIImage`, уведомления `UIApplication` о фоне — `Player/PlayerViewComponent.swift`;
  - Photos (`PHPhotoLibrary`) и фоновая `URLSession` с обработчиком в `AppDelegate` — `Downloads/DownloadManager.swift`;
  - модификаторы SwiftUI, которых нет на macOS: `navigationBarTitleDisplayMode` (8), `textInputAutocapitalization` (8), `.topBarTrailing` (5), `fullScreenCover` (2), `keyboardType` (2), `EditButton` (1), `Color(uiColor:)` (4);
  - расширение `UINavigationController` в `Extensions.swift`.
- Пакеты: Alamofire, SwiftSoup, Nuke, YouTubePlayerKit, Flow поддерживают macOS. Libraries.dev (`ThinkingOrbsKit`) требует macOS 14. AlertKit объявляет только iOS и visionOS.
- В коде уже есть проверки `#available(iOS 18/26, *)` (API `Tab`, Liquid Glass). Для Mac им нужна пара `macOS 15/26`.
- 8 файлов тестов из 21 строят окна через `UIHostingController` и `UIWindow`.
- Тесты переписывают `hasPremium` и чистят `HTTPCookieStorage.shared` в приложении-хосте. На симуляторе это безвредно, на Mac хост — настоящее приложение владельца.
- Команда тестов конвейера зовёт схему `HDrezka` на симуляторе iPhone. Имена таргета и схемы менять нельзя.

## Варианты

### 1. Один мультиплатформенный таргет (`platform: [iOS, macOS]` или `supportedDestinations`)

- Плюсы: одно описание зависимостей и настроек.
- Минусы: при `platform: [iOS, macOS]` XcodeGen переименовывает таргеты в `HDrezka_iOS` и `HDrezka_macOS`, и ломаются схема, `TEST_HOST`, `build.sh`, `build-ipa.sh` и команда тестов конвейера. `supportedDestinations` оставляет одно имя, но Info.plist с ключами `UI*`, bundle ID для тестов и линковку AlertKit пришлось бы разводить условиями по SDK в одном таргете.

### 2. Отдельные таргеты `HDrezkaMac` и `HDrezkaMacTests` на тех же папках исходников

- Плюсы: iOS-часть `project.yml` не меняется. У Mac свой Info.plist, свой список зависимостей без AlertKit и свой отладочный bundle ID.
- Минусы: список пакетов повторяется дважды. Файл только для одной платформы нужно закрывать `#if os(...)`, потому что обе цели берут всю папку.

### 3. Вынести общий код в локальный Swift-пакет, оставить два тонких приложения

- Плюсы: чистая граница между общим кодом и платформой.
- Минусы: переезд всех 114 файлов, ресурсов и локализаций, правка `@testable import` в 21 файле тестов. Риск для сборки iOS велик, а пользователю это ничего не даёт.

Отдельный вопрос — как разводить код внутри файлов:

- **a. `#if os(iOS)` в каждом месте вызова.** Быстро, но 35 файлов обрастают условиями, и новый экран снова потянет UIKit.
- **b. Платформенный слой.** Папка `Platform/` с маленькими обёртками. Экраны не знают про UIKit и AppKit, а `#if` живёт в слое и в файлах, которые различаются целиком (делегат приложения, представление плеера, сохранение в Photos).

## Решение

Вариант 2 вместе с подходом «b».

**Проект.** В `project.yml` добавляются `HDrezkaMac` (`platform: macOS`, `deploymentTarget.macOS: "14.0"`, `PRODUCT_NAME: HDrezka`) и `HDrezkaMacTests`, плюс схема `HDrezkaMac` с языком `ru` и регионом `RU`. Источники те же: `HDrezka` и `HDrezkaTests`. Из источников Mac исключается `HDrezka/Info.plist`, его Info.plist лежит в `app/HDrezkaMac/Info.plist` (схема `hdr://`, `NSAppTransportSecurity`, `LSApplicationCategoryType`, `LSMinimumSystemVersion`). AlertKit остаётся только в зависимостях `HDrezka`. Песочница не включается: сборка без подписи, cookie и файлы работают как у обычного приложения. Bundle ID Mac: `me.keet.HDRezka` в Release и `me.keet.HDRezka.dev` в Debug, чтобы тесты и отладка не трогали cookie и настройки установленного приложения.

**Платформенный слой `app/HDrezka/Platform/`.**

- `Platform.swift`:
  - `Platform.idiom` со значениями `.phone`, `.pad`, `.mac`. Раскладку выбирает `Platform.usesCompactLayout` (true только на iPhone). Mac идёт по ветке iPad: боковая панель, плеер в странице, сетки `*Ipad`;
  - `PlatformImage` (псевдоним `UIImage` или `NSImage`) и получение JPEG для обложки «Сейчас играет»;
  - `Platform.copy(_:)` для буфера обмена;
  - `Platform.isVoiceOverRunning`, `Platform.isReduceMotionEnabled`, `Platform.announce(_:)`;
  - цвета `Color.platformGroupedBackground` и соседние.
- `PlatformViewModifiers.swift`: `inlineNavigationTitle()`, `noAutocapitalization()`, `emailKeyboard()` и подобные, `ToolbarItemPlacement.trailingAction`, `playerCover(item:onDismiss:content:)`. На iOS каждая обёртка зовёт ровно тот модификатор, что стоит сейчас. На Mac это пустая операция или аналог (`playerCover` показывает лист с минимальным размером).
- `Notice.swift`: `presentSuccess(_:)` и `presentFailure(_:)`. На iOS это прежние вызовы AlertKit с теми же значком, стилем и откликом. На Mac — `@MainActor` объект `NoticeCenter` и модификатор `noticeOverlay()` на корне окна: строка со значком на `.regularMaterial`, которая исчезает сама. VoiceOver получает объявление на обеих платформах.

**Файлы, которые различаются целиком.**

- `App/AppDelegate.swift` — под `#if os(iOS)`. `App/AppDelegateMac.swift` — `NSApplicationDelegate`. Общая настройка (настройки по умолчанию, делегат уведомлений, таймаут Nuke) выносится в одну функцию. `HDRezkaApp` выбирает адаптер делегата по платформе.
- `Player/PlayerViewComponent.swift` делится: `Coordinator` и чистые функции (`progressKey`, `restorePosition`, `positionToSave`) остаются общими и работают с протоколом-хозяином плеера вместо `AVPlayerViewController`. Представление для iOS остаётся `UIViewControllerRepresentable`. `PlayerViewComponentMac.swift` — `NSViewRepresentable` над `AVPlayerView` с `allowsPictureInPicturePlayback`. `AVAudioSession` и наблюдатели ухода в фон работают только на iOS. На Mac позиция сохраняется при закрытии представления и по `NSApplication.willTerminateNotification`.
- `Downloads/DownloadManager.swift`: Photos и обработчик фоновой сессии — под `#if os(iOS)`. На Mac `session` всегда обычная. `DownloadDestination.available` отдаёт список для платформы (на Mac без `.gallery`). Запись `.gallery` на Mac сохраняется как `.app`. `.files` на Mac — это `FileManager.urls(for: .downloadsDirectory)`. Если переместить туда не удалось, файл остаётся в загрузках приложения, как сейчас при отказе Photos.

**Проверки доступности.** Везде, где стоит `#available(iOS 18.0, *)` или `iOS 26.0`, добавляется `macOS 15.0` или `macOS 26.0`.

**Тесты.** `HDrezkaTests/TestHosting.swift` даёт общий способ положить SwiftUI-представление в окно. Тесты, которые меряют раскладку iPhone или iPad, закрываются `#if os(iOS)`. Парсеры, сеть, логика, плеер и загрузки идут на обеих платформах. Новый `PlatformSupportTests` проверяет слой: список назначений по платформам, чтение записи `.gallery`, выбор папки для `.files`, очередь тостов.

**Сборка.** `PLATFORM=mac ./build.sh <тег> [test]` выбирает схему `HDrezkaMac` и `-destination 'platform=macOS'`. Без переменной скрипт работает как раньше.

Почему так: имена iOS-таргета и схемы остаются, поэтому конвейер, `build-ipa.sh` и CI не замечают изменения. Слой даёт одну точку для платформенных различий, и часть 2 (меню, клавиши, наведение) ложится на него без новой волны `#if`.

## Риски

- **Скрытые API только для iOS.** Поиск нашёл 35 файлов, но компилятор покажет ещё (стили списков, `persistentSystemOverlays`, жесты). Видно сразу: `PLATFORM=mac ./build.sh` падает с ошибками. В этапе 2 есть отдельный пункт на добивание.
- **Регресс на iOS из-за обёрток.** Обёртка может незаметно сменить модификатор. Ловят существующие тесты раскладки (`ViewsD*Tests`, `DetailsRedesignTests`, `ShellCatalogViewTests`) и полный прогон перед приёмкой. Этап 1 меняет только iOS-код и завершается зелёными тестами до появления Mac-таргета.
- **Раскладки iPad на Mac.** Сетки и карточки `*Ipad` рассчитаны на касание и размеры iPad, в узком окне Mac они могут ломаться. В этой части достаточно, чтобы экраны открывались и работали. Доводка идёт в части 2. Заметить можно ручным прогоном в окне 900×600.
- **Тост на Mac нарисован своими силами.** Владелец предпочитает системные компоненты, а системного HUD на macOS нет. Баннер сделан минимальным: материал, значок, строка. Если не понравится, замена — системное уведомление или `NSAlert` для ошибок, правится только `Notice.swift`.
- **Тесты на Mac портят данные владельца.** Закрыто отладочным bundle ID `me.keet.HDRezka.dev`. Проверка: после прогона тестов сессия в Release-сборке на месте.
- **Плеер на Mac.** `AVPlayerView` иначе ведёт себя с полноэкранным режимом и PiP, а пульт «Сейчас играет» на macOS живёт в Пункте управления. Проверяется вручную: воспроизведение, перемотка, закрытие с сохранением позиции, автопереход к следующей серии.
- **Запуск без подписи на Apple Silicon.** Сборке с `CODE_SIGNING_ALLOWED=NO` может не хватить подписи для запуска. Для Mac-таргета сборка идёт с ad-hoc подписью (`CODE_SIGN_IDENTITY=-`). Упаковка и Gatekeeper — тема части 3.
- **`project.yml` разъезжается.** Список пакетов повторён в двух таргетах, новый пакет легко забыть во втором. Видно по ошибке линковки Mac-сборки. В `project.yml` стоит комментарий об этом.
