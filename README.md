<p align="center"><img src="Icon.png" width="128" alt="FirstClick"></p>

# FirstClick

[Русский](#ru) · [English](#en) · [MIT](LICENSE)

**0.5.1 · macOS 14+ · Apple silicon**

<a id="ru"></a>
## Русский

FirstClick позволяет работать с неактивным окном с первого клика. Например, если рядом открыты Word и Excel, можно одним нажатием перейти из документа в таблицу и сразу выделить нужную ячейку.

### Сборка и запуск

Понадобятся Xcode или Command Line Tools с актуальным SDK macOS. Выполни в Терминале следующие команды.

```sh
git clone https://github.com/dennes544/FirstClick.git
cd FirstClick
bash build.sh
open ../FirstClick.zip
```

Перемести распакованное приложение в «Программы» и запусти его. В **Системных настройках → Конфиденциальность и безопасность → Универсальный доступ** разреши FirstClick управлять интерфейсом Mac. У локальной сборки подпись ad hoc. После пересборки может понадобиться удалить старую запись из списка разрешений и добавить приложение заново.

### Настройки

Нажми значок курсора в строке меню и выбери **Настройки…**. Интерфейс приложения на русском языке.

- **Excel.** Перед передачей нажатия FirstClick проверяет, что нужное окно получило фокус. Дополнительная пауза для сетки по умолчанию составляет 30 мс. Если первый клик теряется, увеличивай её по 5 мс в пределах от 0 до 80 мс.
- **Исключения.** Добавь приложения, в которых хочешь сохранить обычное поведение macOS.
- **Автозапуск.** Включи запуск при входе в систему по желанию.
- **Пауза.** Выбери «Приостановить» в строке меню, чтобы временно отключить обработку кликов.

### Как это работает

FirstClick получает событие нажатия левой кнопки через CGEventTap, определяет окно под курсором через Accessibility и пытается активировать его до передачи исходного нажатия. Дополнительный клик не создаётся. Нажатия с модификаторами и последующие нажатия в серии проходят без вмешательства. Результат зависит от того, как приложение предоставляет доступ к своим окнам.

Настройки, тип последнего элемента Excel, результат обработки и счётчик активаций хранятся локально. FirstClick не записывает содержимое ячеек и не отправляет телеметрию.

### Обновления

Начиная с 0.5.0 выбери **Проверить обновления…** в меню FirstClick. Приложение обращается к последнему стабильному выпуску [GitHub Releases](https://github.com/dennes544/FirstClick/releases) только по команде. После подтверждения оно скачивает FirstClick.zip, сверяет размер и SHA-256 с метаданными GitHub, проверяет целостность подписи, идентификатор и версию приложения. Если macOS не запустит обновление, FirstClick попытается восстановить предыдущую копию.

Начиная с 0.5.1 обновлятор принимает только сборки с закреплённым сертификатом FirstClick. Релизы подписаны самоподписанным сертификатом без нотариального заверения Apple. При первом переходе установи релиз вручную из GitHub Releases. macOS может заблокировать запуск или попросить заново выдать универсальный доступ. При следующих обновлениях с тем же сертификатом разрешение обычно сохраняется.

### Выпуск версии

Для релизов нужны секреты Actions `FIRSTCLICK_P12` (PKCS#12 в Base64) и `FIRSTCLICK_PASSWORD`. Проверить подпись без публикации можно через `verify_only` при ручном запуске. Обычная сборка CI использует ad hoc.

Обнови версию в Info.plist (формат X.Y.Z) и увеличь номер сборки. После успешной проверки main запусти **Actions → Release FirstClick → Run workflow** для main или отправь тег vX.Y.Z на соответствующий коммит. Используй один способ. GitHub Actions публикует FirstClick.zip и FirstClick.zip.sha256. Проверить архив можно командой `shasum -a 256 -c FirstClick.zip.sha256` в папке с обоими файлами.

### Проверка

Скрипт сборки проверяет подпись и фильтры событий. Для проверки в Excel открой пустую книгу рядом с другим приложением. Активируй соседнее окно и один раз щёлкни по другой ячейке. В поле имени должен появиться её адрес без перехода в режим редактирования.

---

<a id="en"></a>
## English

FirstClick lets you interact with an inactive window on the first click. With Word and Excel side by side, you can switch from your document to a spreadsheet and select a cell in one click.

### Build and run

Install Xcode or the Command Line Tools with a recent macOS SDK. Run these commands in Terminal.

```sh
git clone https://github.com/dennes544/FirstClick.git
cd FirstClick
bash build.sh
open ../FirstClick.zip
```

Move the extracted app to Applications and launch it. Enable FirstClick in **System Settings → Privacy & Security → Accessibility**. This permission allows FirstClick to control the Mac interface. Local builds use an ad hoc signature. After rebuilding, you may need to remove and re-add the app in Accessibility.

### Settings

Click the cursor icon in the menu bar and choose **Настройки…** (Settings). The app interface is in Russian.

- **Excel.** FirstClick checks that the target window has focus before passing the press along. The default extra delay for the grid is 30 ms. If clicks are missed, increase it in 5 ms steps within the 0–80 ms range.
- **Exclusions.** Add apps that should keep the standard macOS click behavior.
- **Launch at login.** Enable this if you want FirstClick to start when you sign in.
- **Pause.** Choose **Приостановить** in the menu bar to temporarily stop handling clicks.

### How it works

FirstClick receives left mouse presses through CGEventTap, identifies the window under the pointer using Accessibility and tries to activate it before forwarding the original press. It never generates a second click. Modified clicks and subsequent presses in a multi-click sequence pass through unchanged. Results depend on how each app exposes its windows to Accessibility.

Settings, the last Excel element role, processing result and activation count stay on your Mac. FirstClick does not record cell contents or send telemetry.

### Updates

Starting with 0.5.0, choose **Проверить обновления…** (Check for Updates) in the menu bar. FirstClick contacts the latest stable [GitHub release](https://github.com/dennes544/FirstClick/releases) only on request. After confirmation it downloads FirstClick.zip, checks the size and SHA-256 against GitHub metadata, verifies signature integrity, bundle ID and version, then replaces and relaunches the app. If macOS refuses to launch the new copy, FirstClick attempts to restore the previous one.

Starting with 0.5.1 the updater accepts only builds signed with the pinned FirstClick certificate. Releases are self-signed and not notarized by Apple. Install the first signed release manually from GitHub Releases. macOS may block the first launch or ask for Accessibility access again. Subsequent updates using the same certificate should retain that permission.

### Publishing a version

Releases require Actions secrets `FIRSTCLICK_P12` (Base64 PKCS#12) and `FIRSTCLICK_PASSWORD`. Select `verify_only` when running manually to test signing without publishing. Regular CI uses ad hoc signing.

Set the version in Info.plist to X.Y.Z and increment the build number. Once main passes CI, either run **Actions → Release FirstClick → Run workflow** on main or push the matching vX.Y.Z tag. Use one method per version. Actions publishes FirstClick.zip and FirstClick.zip.sha256. Run `shasum -a 256 -c FirstClick.zip.sha256` in the folder containing both downloads.

### Testing

The build script verifies the local signature and runs the input filter checks. To test Excel, put a blank workbook beside another app. Activate the other window, then click a different cell once. The name box should show the new address without entering edit mode.
