# Установка OpenSuperWhisper / Installation

Для OpenSuperWhisper 0.1.4 нужен **Mac с Apple Silicon (M1 или новее) и macOS 15+**.
Только для модели GigaAM Large 600M требуется **macOS 26+**.
Intel и Windows не поддерживаются. Xcode, Homebrew и Git для установки не нужны.

1. Скачайте `OpenSuperWhisper-<версия>-macOS-arm64.zip` из
   [последнего релиза](https://github.com/AlexandrVP/OpenSuperWhisper/releases/latest).
   Архивы **Source code** содержат исходники, а не готовое приложение.
2. Распакуйте ZIP. Перенесите `OpenSuperWhisper.app` в **Программы / Applications**.
   Если заменяете старую версию, сначала завершите её через меню приложения.
3. Запустите приложение. Эта сборка имеет локальную подпись (ad hoc), без Apple
   Developer ID и нотариализации. Если macOS не может проверить разработчика,
   выберите **«Готово» / «Отмена»**, а не «Переместить в Корзину»: последняя кнопка
   удаляет приложение из «Программ». Затем откройте **Системные настройки →
   Конфиденциальность и безопасность → Всё равно открыть** и подтвердите запуск
   в следующем окне; при необходимости используйте Touch ID или пароль Mac.
   Используйте это только для скачанной вами сборки, которой доверяете.
   [Инструкция Apple](https://support.apple.com/102445).
4. На начальном экране выберите язык, клавишу и скачайте модель. Для русского
   языка подойдёт **GigaAM v3 E2E CTC** (442 МБ) или **Whisper large-v3-turbo (FP16)**
   (около 1,6 ГБ). Дождитесь загрузки и нажмите **Continue**. Для смены модели
   откройте **Settings → Model**. В разделе **GigaAM** нажмите **Download**,
   дождитесь подготовки модели и нажмите **Select**.
5. Разрешите **Микрофон** и **Универсальный доступ**. Для глобальной клавиши вроде
   правой Option также включите **Мониторинг ввода** для приложения. Перезапустите
   приложение после выдачи разрешений.
6. Проверьте выбранный микрофон и клавишу записи. При включённом **Hold to Record**
   удерживайте её во время речи, затем отпустите. Сначала можно проверить запись
   кнопкой приложения.
7. Фильтр находится в **Settings → Transcription → Output Options → Filter Known
   Phrases**. Кнопка **«Посмотреть фразы…»** открывает редактируемые списки. Эти
   списки общие для Whisper, Parakeet v2/v3 и GigaAM. Parakeet v2 распознаёт только английский.
8. Рядом расположен переключатель **Trim Silence (Silero VAD)**. По умолчанию
   он включён. Если пропадают короткие или тихие фразы, попробуйте его отключить.

## Обновление и разрешения

При смене локально подписанной сборки macOS может привязать разрешения к старой
подписи. Если клавиша не работает, удалите старую запись OpenSuperWhisper из
«Универсального доступа» и «Мониторинга ввода», добавьте приложение из `/Applications`
заново и перезапустите его. Проверьте разрешение микрофона и выбранное устройство.
Удалять модели, историю и настройки для обновления не требуется.

Контрольная сумма находится в соседнем файле `.zip.sha256`. Для проверки положите
оба файла в одну папку и выполните `shasum -a 256 -c <имя-архива>.zip.sha256`.

## English

Requires **Apple Silicon (M1 or later), macOS 15 or later**. Download the release
ZIP (not “Source code”), extract it, and move the app into Applications. Quit the
old app before replacing it. No Xcode, Homebrew or Git is needed to run the app.

This build is ad-hoc signed and is not notarized by Apple. For a trusted download,
choose Done/Cancel if macOS cannot verify the developer, then use System Settings
→ Privacy & Security → Open Anyway and confirm. Move to Trash removes the app.
Download a model in onboarding and click Continue. Grant Microphone and Accessibility;
also grant Input Monitoring for single-modifier shortcuts. Restart the app.
Choose your microphone and configure the recording shortcut. Models are not
included in the archive. Choose a model under Settings → Model. GigaAM Large 600M
requires macOS 26 or later.
The editable phrase filter is under Settings → Transcription → Output Options →
Filter Known Phrases. Whisper, Parakeet v2/v3 and GigaAM share the saved lists and
the adjacent Trim Silence (Silero VAD) switch. Both filters are on by default.
Existing preferences are preserved. Parakeet v2 remains English-only.

After an update, macOS may require removing and re-adding the app in Accessibility
and Input Monitoring because the ad-hoc signature changes. Keep your models and
settings. Intel Macs and Windows are not supported.
