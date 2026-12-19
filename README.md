# Фото на Android — отдельное iOS-приложение (SwiftUI)

Нативное приложение для iPhone (SwiftUI, iOS 17+ — работает и на iOS 27.2.1).
Одна кнопка — и **все фото и видео из галереи iPhone** отправляются на Android-приложение
**«iPhone Sync»** (см. проект `iphone_to_android_apk`). Никаких «Команд», Safari и выделения фото:
iOS-приложение само читает медиатеку через Photos Framework и загружает файлы на Android-сервер.

> Android-приложение должно быть открыто (сервер запускается сам, QR и адрес `IP:порт` на экране),
> оба устройства — в одной Wi‑Fi-сети или iPhone подключён к точке доступа Android.

---

## Как работает

1. Вводите в iOS-приложении адрес Android вида `192.168.1.115:8080` (запоминается).
2. Нажимаете **«Отправить все фото на Android»**.
3. Приложение запрашивает доступ к фото (разрешите «Все фото») и к локальной сети.
4. Каждый файл (фото и видео, сначала новые) отправляется по одному на Android:
   `POST http://<IP>:<port>/api/upload?name=<имя>` с сырыми байтами файла
   (`X-File-Name`, `X-File-Type`); поддерживаются большие видео — файл заранее
   сохраняется во временный файл и отправляется потоково через `URLSession.upload(fromFile:)`.
5. Android сам отсеивает дубликаты по SHA-256 и сохраняет файлы напрямую в галерею
   (`DCIM/iPhone_Sync`), они появляются в ленте приложения. Повторная отправка безопасна.
6. Прогресс: «Обработано N из M», счётчики «Сохранено / Дубликатов / Ошибок», текущий файл.
   Отправку можно отменить.

Если на Android включён «Выборочный приём на Android», файлы попадут в список «На подтверждении».
Если в Android заполнено поле «IP iPhone» с другим адресом — сервер вернёт 403, приложение покажет подсказку.

---

## Структура

```
iphone_to_android_ios/
├── project.yml                       # конфиг XcodeGen (генерирует IPhoneToAndroid.xcodeproj и Info.plist)
├── IPhoneToAndroid/
│   ├── IPhoneToAndroidApp.swift      # точка входа SwiftUI
│   ├── ContentView.swift             # экран: адрес Android, кнопка, прогресс, статус
│   ├── SenderViewModel.swift         # Photos Framework + отправка на /api/upload
│   └── Assets.xcassets/              # иконка AppIcon-1024.png
├── .github/workflows/build_ios.yml   # GitHub Actions (macOS): сборка unsigned .ipa
└── README.md
```

`Support/Info.plist` генерируется автоматически из `project.yml` (ключи `NSPhotoLibraryUsageDescription`,
`NSLocalNetworkUsageDescription`, `NSAppTransportSecurity/NSAllowsArbitraryLoads` для HTTP по локальной сети).

---

## Вариант 1. Получить `.ipa` без Mac (GitHub Actions)

1. Создайте репозиторий на GitHub (можно приватный).
2. Загрузите в него всё содержимое папки `iphone_to_android_ios` (сохранив `.github/workflows/build_ios.yml`):
   ```powershell
   cd C:\Users\house\Desktop\proekty\iphone_to_android_ios
   git init
   git add .
   git commit -m "iOS app: Фото на Android"
   git branch -M main
   git remote add origin https://github.com/<ВАШ_ЛОГИН>/iphone-to-android-ios.git
   git push -u origin main
   ```
3. Вкладка **Actions** → workflow **«Build iOS IPA (unsigned)»** запустится сам (или **Run workflow**).
   На `macos-latest` установится XcodeGen, сгенерируется Xcode-проект, соберётся архив и упакуется
   **`IPhoneToAndroid-unsigned.ipa`** (5–10 минут).
4. Скачайте **Artifacts → IPhoneToAndroid-ipa**. Для релиза: `git tag v1.0.0; git push origin v1.0.0` —
   IPA прикрепится к **Releases**.

### Как установить неподписанный IPA на iPhone

`.ipa` из Actions не подписан Apple (`CODE_SIGNING_ALLOWED=NO`), поэтому просто перетащить его в
«Файлы» недостаточно — нужна подпись вашим Apple ID. Любой из способов:

- **Sideloadly (Windows/Mac)** — подключите iPhone кабелем к ПК, перетащите `IPhoneToAndroid-unsigned.ipa`
  в Sideloadly, введите Apple ID, нажмите Start. На iPhone: Настройки → Основные → VPN и управление
  устройством → доверяйте сертификату. Бесплатный Apple ID: приложение работает 7 дней, потом переподписать.
- **AltStore / AltServer** — то же самое, автоматическая переподпись по Wi‑Fi раз в 7 дней.
- **Xcode на Mac (сборка из исходников, подпись вашей командой)**:
  ```bash
  brew install xcodegen
  cd iphone_to_android_ios
  xcodegen generate
  open IPhoneToAndroid.xcodeproj
  ```
  В Xcode: таргет `IPhoneToAndroid` → Signing & Capabilities → выберите свою **Team** и при необходимости
  смените **Bundle Identifier** (`ru.iphonesync.iptoandroid` → например `com.вашеимя.iptoandroid`).
  Подключите iPhone, выберите его вверху и нажмите **▶ Run**. На iPhone разрешите режим разработчика
  (Настройки → Конфиденциальность и безопасность → Режим разработчика) и доверяйте сертификату.
  С платным Apple Developer аккаунтом приложение работает год, бесплатно — 7 дней.

---

## Использование

1. На Android откройте **«iPhone Sync»** — сервер стартует сам; на экране видны **QR-код** и адрес
   `IP:порт` (обычно `192.168.x.x:8080`).
2. Подключите iPhone к той же Wi‑Fi-сети (или к точке доступа Android).
3. Откройте приложение **«Фото на Android»** на iPhone, впишите адрес Android, например
   `192.168.1.115:8080`, и нажмите **«Отправить все фото на Android»**.
4. При первом запуске:
   - разрешите доступ к фото (**«Все фото»**);
   - разрешите доступ к локальной сети (системный запрос при первом подключении).
5. Дождитесь окончания: «Готово: сохранено N, уже были K». Фото и видео появятся в галерее Android
   (`DCIM/iPhone_Sync`) и в ленте Android-приложения.

> Большие видео отправляются потоково с диска (временный файл), не блокируя память.
> Не блокируйте iPhone во время отправки больших видео — iOS может приостановить приложение.

---

## Решение проблем

- **«Нет доступа к фото»** — Настройки iPhone → «Фото на Android» → «Фото» → «Все фото».
- **«Нет связи с Android»** — проверьте, что устройства в одной сети/точке доступа, на Android
  сервер запущен (зелёная точка), адрес и порт совпадают с экраном Android; попробуйте открыть
  `http://<IP>:<порт>/` в Safari.
- **403** — на Android в поле «IP iPhone (ограничить доступ)» указан другой IP: очистите поле
  или впишите IP iPhone (он виден в строке «Клиент iPhone» после первой попытки).
- **iOS не спрашивает про локальную сеть, но связи нет** — Настройки → «Конфиденциальность и
  безопасность» → «Локальная сеть» → включить для «Фото на Android».
- **Отправляется не всё** — это приложение отправляет все фото и видео из галереи; если часть
  файлов не прочиталась (например, iCloud-фото без загрузки), включите интернет на iPhone или
  «Оптимизация хранилища» подкачает оригиналы; ошибки перечисляются в итоговом статусе.
- **Нужно выборочно** — используйте веб-страницу Android-приложения в Safari («Выбрать фото вручную»)
  или «Выборочный приём на Android».

---

## Примечания

- Минимальная версия iOS — 17.0 (на iOS 27.2.1 работает; SDK берётся из Xcode на macOS-раннере).
- Используются только системные фреймворки: SwiftUI, Photos, Foundation — без CocoaPods/SPM-зависимостей.
- Bundle ID по умолчанию: `ru.iphonesync.iptoandroid`; имя приложения: «Фото на Android».
