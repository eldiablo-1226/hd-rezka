# Нативная сборка HDrezka для macOS: таргет и запуск

## Why

Приложение собирается только под iPhone и iPad: `app/project.yml` описывает один таргет iOS, а 35 файлов напрямую зовут UIKit, AlertKit, Photos и `AVPlayerViewController`. Владельцу нужен нативный клиент для Mac на SwiftUI/AppKit из тех же исходников, без Catalyst.

## What Changes

Это часть 1 из 3: Mac-приложение собирается, запускается и выполняет основные сценарии. Интерфейс под Mac (меню, клавиши, окно, наведение, выбор папки) и выпуск через CI идут следующими частями.

- Новые таргеты XcodeGen `HDrezkaMac` (приложение, macOS 14.0) и `HDrezkaMacTests` и схема `HDrezkaMac`. Они собираются из тех же папок `app/HDrezka` и `app/HDrezkaTests`. Таргет, схема и bundle ID iOS не меняются.
- Платформенный слой `app/HDrezka/Platform/`: тип устройства, буфер обмена, картинка, системные цвета, объявления VoiceOver и обёртки над модификаторами, которых нет на macOS (`navigationBarTitleDisplayMode`, `topBarTrailing`, `textInputAutocapitalization`, `keyboardType`, `fullScreenCover`). Экраны зовут слой, а не UIKit.
- Точка входа: `AppDelegate` для iOS остаётся, для Mac появляется `NSApplicationDelegate` с той же настройкой (настройки по умолчанию, таймаут картинок Nuke, делегат уведомлений).
- Плеер: на Mac `PlayerViewComponent` показывает `AVPlayerView` через `NSViewRepresentable`. Логика прогресса, автоперехода к следующей серии и «Сейчас играет» остаётся общей. `AVAudioSession` вызывается только на iOS.
- Загрузки на Mac: назначение «Галерея» скрыто, «Файлы» сохраняет в папку «Загрузки» пользователя, фоновая сессия `URLSession` не используется, её переключатель скрыт.
- Уведомления-тосты: на iOS остаётся AlertKit, на Mac их показывает собственный короткий баннер на системном материале. AlertKit в Mac-таргет не линкуется, потому что пакет не поддерживает macOS.
- Оболочка на Mac — боковая панель из `ContentViewIpad`. Ссылки `hdr://` открывают фильм и на Mac.
- `app/build.sh` получает переменную `PLATFORM=mac` для сборки и тестов Mac-таргета.
- Тесты: общие проверки логики идут на обеих платформах. Тесты, которые меряют раскладку через `UIHostingController`, остаются только на iOS.

## Impact

Спецификации: новая способность `mac-platform` (`openspec/changes/dobavit-platformu-mac-098b/specs/mac-platform/spec.md`).

Сборка и проект:
- `app/project.yml` — таргеты `HDrezkaMac`, `HDrezkaMacTests`, схема `HDrezkaMac`, AlertKit только у iOS
- `app/HDrezkaMac/Info.plist` (новый, его пишет XcodeGen из `project.yml`)
- `app/build.sh`, `app/regen.sh`
- `app/HDrezka/Resources/Assets.xcassets/AppIcon.appiconset/` — размеры значка для Mac
- `README.md` — раздел сборки

Новые файлы:
- `app/HDrezka/Platform/Platform.swift`, `PlatformViewModifiers.swift`, `Notice.swift`
- `app/HDrezka/App/AppDelegateMac.swift`
- `app/HDrezka/Player/PlayerViewComponentMac.swift`
- `app/HDrezkaTests/PlatformSupportTests.swift`, `app/HDrezkaTests/TestHosting.swift`

Изменяемые файлы:
- `app/HDrezka/App/AppDelegate.swift`, `HDRezkaApp.swift`
- `app/HDrezka/Views/Common/Extensions.swift` (`announce`, `presentFailure`, `opaqueSheetBackground`, расширение `UINavigationController`)
- `app/HDrezka/Player/PlayerViewComponent.swift`
- `app/HDrezka/Downloads/DownloadManager.swift`, `Download.swift`
- `app/HDrezka/Views/Shell/ContentView.swift`, `ContentViewIpad.swift`
- `app/HDrezka/Views/Details/`: `DetailsViewComponent.swift`, `DetailsCatalogSections.swift`, `DownloadParamsSheet.swift`, `QualitySelectionSheet.swift`, `FranchiseRowView.swift`, `WipeTransition.swift`, `BookmarksSelectionListViewComponent.swift`
- `app/HDrezka/Views/Downloads/DownloadsView.swift`
- `app/HDrezka/Views/Settings/BehaviorSettingsView.swift`, `MirrorSettingsView.swift`
- `app/HDrezka/Views/Home/`: `HomeView.swift`, `MovieListView.swift`, `TitleCardComponent.swift`, `TitleCardComponentIpad.swift`
- `app/HDrezka/Views/Collections/`: `CollectionsListViewComponent.swift`, `CollectionsListViewComponentIpad.swift`, `CollectionsCardViewComponent.swift`, `CollectionsCardViewComponentIpad.swift`
- `app/HDrezka/Views/Account/`: `LogInView.swift`, `RegisterView.swift`, `BookmarksView.swift`, `WatchLaterView.swift`, `BookmarkListGridComponent.swift`
- `app/HDrezka/Views/Catalog/CatalogListingView.swift`, `Views/Search/SearchView.swift`, `SearchResultsView.swift`, `Views/Person/PersonPosterView.swift`, `PersonGridComponent.swift`, `Views/Profile/ProfileView.swift`
- `app/HDrezkaTests/`: восемь файлов с `UIHostingController` и `UIWindow` (`ViewsD1ATests`, `ProfileAccountViewTests`, `HardeningTests`, `LoadingOrbTests`, `SiteMenuTests`, `PlayerDownloadsTests`, `DetailsRedesignTests`, `LogicBugsTests`)

Зависимости не добавляются, `app/Package.resolved` не меняется.

## Invariants

- Таргет `HDrezka`, схема `HDrezka`, bundle ID `me.keet.HDRezka` и `app/build-ipa.sh` работают как раньше: команда тестов проекта и сборка IPA проходят без изменений.
- На iPhone и iPad поведение не меняется: тосты показывает AlertKit, плеер открывается на весь экран, назначения загрузки — «Приложение», «Галерея», «Файлы», фоновая сессия включается тем же переключателем.
- Версии Alamofire 5.8.0 и SwiftSoup 2.6.x и файл `app/Package.resolved` остаются прежними. AlertKit не попадает в Mac-таргет.
- Сохранённый `downloads.json` читается на обеих платформах. Запись с назначением «Галерея» на Mac не роняет приложение и не теряется.
- Позиция просмотра сохраняется под тем же ключом (`PlayerViewComponent.progressKey`) и по тем же правилам (`restorePosition`, `positionToSave`) на обеих платформах. Закрытие плеера и выход из приложения на Mac позицию не теряют.
- Готовая загрузка на Mac не пропадает, если папка «Загрузки» недоступна: файл остаётся в загрузках приложения, а запись получает назначение «Приложение».
- Тесты Mac-таргета не трогают личную сессию владельца: отладочная сборка Mac идёт под bundle ID `me.keet.HDRezka.dev` со своими cookie и `UserDefaults`.
- Всё, что публикует состояние для SwiftUI, по-прежнему выполняется на `@MainActor`, в том числе новый показ тостов на Mac.

## Next Parts

- Часть 2. Интерфейс под Mac: строка меню и горячие клавиши (поиск, вкладки, назад, управление плеером), размеры окна и его минимальный размер, отклик на наведение курсора на карточках и строках, плеер в отдельном окне, сохранение загрузки в папку, которую выбрал пользователь (`NSOpenPanel`, закладка на папку в настройках), «Показать в Finder».
- Часть 3. Выпуск через CI: `app/build-mac.sh` собирает Release `HDrezka.app` с ad-hoc подписью и упаковывает его в zip или dmg, `.github/workflows/release-ipa.yml` прикладывает архив к тому же релизу GitHub, что и IPA. README получает раздел про установку на Mac и обход Gatekeeper.

## Checks

- `mkdir -p .build && cd app && ./regen.sh && xcodebuild test -project HDrezka.xcodeproj -scheme HDrezka -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:HDrezkaTests/PlatformSupportTests -only-testing:HDrezkaTests/PlayerDownloadsTests -only-testing:HDrezkaTests/ShellCatalogViewTests -only-testing:HDrezkaTests/DetailsRedesignTests -only-testing:HDrezkaTests/HardeningTests -only-testing:HDrezkaTests/SmokeTests -derivedDataPath ../.build/dd-main -clonedSourcePackagesDirPath ../.build/spm -disableAutomaticPackageResolution -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO`
