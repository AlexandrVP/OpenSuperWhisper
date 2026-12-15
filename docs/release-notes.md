# OpenSuperWhisper 0.1.4

**В приложении появился GigaAM.** Выберите модель при первом запуске или откройте
**Settings → Model → GigaAM**. Каждая модель скачивается отдельно и работает на Mac.

| Модель | Размер загрузки | Особенности |
| --- | ---: | --- |
| GigaAM v3 E2E CTC | 442 МБ | Русская речь с пунктуацией и заглавными буквами |
| GigaAM Multilingual 220M | 442 МБ | Русский, английский, казахский, кыргызский и узбекский |
| GigaAM Large 600M | 2,34 ГБ | Многоязычная модель, требуется **macOS 26+** |

### Что ещё изменилось

- **Trim Silence (Silero VAD)** пропускает тишину перед распознаванием. По умолчанию включён для Whisper, Parakeet v2/v3 и GigaAM. Исходная запись сохраняется.
- **Filter Known Phrases** применяет ваши списки и к GigaAM. Оба переключателя и редактор фраз находятся в **Settings → Transcription → Output Options**.
- В списке моделей видны названия Whisper и Parakeet. Для Whisper large-v3-turbo указаны варианты FP16, Q8_0 и Q5_0.
- У приложения новая иконка с обезьянкой.

### Установка и обновление

Нужны **Apple Silicon (M1 и новее) и macOS 15+**. Скачайте `OpenSuperWhisper-0.1.4-macOS-arm64.zip` в разделе **Assets**. Завершите предыдущую версию, распакуйте ZIP и перенесите приложение в «Программы». При обновлении оставьте модели, историю и настройки на месте.

Сборка подписана локально (ad hoc), без Developer ID и нотариализации Apple. Если macOS блокирует первый запуск и вы доверяете загрузке, нажмите **«Готово» / «Отмена»**, затем откройте **Системные настройки → Конфиденциальность и безопасность → Всё равно открыть**. Кнопка «Переместить в Корзину» удаляет приложение.

При первом запуске скачайте модель, нажмите **Continue** и разрешите доступ к микрофону и универсальному доступу. Для правой Option включите мониторинг ввода. Если после обновления клавиша не работает, удалите старую запись из «Универсального доступа» и «Мониторинга ввода», заново добавьте `/Applications/OpenSuperWhisper.app` и перезапустите приложение.

[Подробная инструкция](https://github.com/AlexandrVP/OpenSuperWhisper/blob/v0.1.4/docs/install.md) также есть в ZIP в файле `INSTALL.md`. Рядом с архивом опубликована контрольная сумма SHA-256.

### English

**GigaAM** joins Whisper and Parakeet. Download v3 E2E CTC, Multilingual 220M or Large 600M separately under **Settings → Model → GigaAM**. Large 600M requires macOS 26+. All engines share the editable phrase lists and the new **Trim Silence (Silero VAD)** switch under **Settings → Transcription → Output Options**. Silence trimming is on by default. This release also clarifies the model names and adds a monkey app icon.

Requires Apple Silicon and macOS 15+. Download the arm64 ZIP, quit the previous version and move the extracted app to Applications. This build is ad-hoc signed without Apple notarization. Trusted downloads may require **Privacy & Security → Open Anyway**. Grant Microphone, Accessibility and Input Monitoring for modifier shortcuts. After an update you may need to re-add the app in Privacy & Security and restart it. See `INSTALL.md` in the archive.
