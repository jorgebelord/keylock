# KeyLock

Made with OpenAI Codex. Original idea by jorgebelord.

<p align="center">
  <a href="#english"><kbd>English</kbd></a>
  <a href="#russian"><kbd>Русский</kbd></a>
  <a href="#spanish"><kbd>Español</kbd></a>
</p>

---

<a id="english"></a>
## English

KeyLock is a small macOS terminal script that temporarily blocks keyboard, mouse,
and trackpad input for a chosen number of seconds. It is useful when you need a
short, controlled window to wipe a keyboard, clean a trackpad, or avoid accidental
input while something is running.

### Requirements

- macOS
- Swift available in Terminal, usually through Xcode Command Line Tools
- Accessibility permission for your terminal app

### Install

Download `keylock.swift` from this release and put it anywhere you like.

You can run it directly with Swift:

```sh
swift keylock.swift 30
```

Or make the script executable:

```sh
chmod +x keylock.swift
./keylock.swift 30
```

If you want to launch it simply as `keylock`, copy it to a directory that is in
your `PATH`, or create a symlink there:

```sh
mkdir -p "$HOME/.local/bin"
cp keylock.swift "$HOME/.local/bin/keylock"
chmod +x "$HOME/.local/bin/keylock"
```

If `~/.local/bin` is not in your `PATH`, add this line to your shell profile
(`~/.zshrc`, `~/.bashrc`, or another file used by your shell):

```sh
export PATH="$HOME/.local/bin:$PATH"
```

Open a new terminal window, or reload the profile, then run:

```sh
keylock 30
```

### Usage

Lock input for a specific number of seconds:

```sh
keylock 20
```

Run without a number to use the saved default duration. If no default was saved
yet, KeyLock uses 30 seconds:

```sh
keylock
```

Save a default duration:

```sh
keylock --default 20
keylock -d 20
```

Ask for the default duration interactively:

```sh
keylock --default
keylock -d
```

Stop early while input is locked:

```text
Command + Shift + U
```

Show help:

```sh
keylock --help
```

The default duration is stored at:

```text
~/Library/Application Support/KeyLock/default-seconds
```

### Permissions

macOS requires Accessibility permission for system-wide input blocking.

If KeyLock asks for permission, grant it to your terminal app in:

```text
System Settings > Privacy & Security > Accessibility
```

Then run KeyLock again.

### How It Works

KeyLock uses macOS Accessibility and CoreGraphics event taps to intercept
keyboard, mouse, scroll, and trackpad gesture events while the timer is active.
It also attempts to seize matching HID devices and temporarily detaches mouse or
trackpad movement from the cursor, keeping the pointer fixed in place.

During the lock, the terminal shows an adaptive countdown with the remaining
time. When the timer finishes, KeyLock disables its event taps, releases any HID
seizure, restores mouse-cursor association, and moves the cursor back to the
position where the lock started.

KeyLock does not install a background service, does not send network requests,
does not change login settings, and does not permanently modify system input
configuration. The only persistent file it writes is the optional default
duration file shown above.

### Safety And Recovery

A dimmed or black display is not a problem by itself. If only the screen turns
off, the timer continues and input is restored when the lock expires. If the Mac
sleeps, the script resumes on wake and exits once it sees that the requested time
has passed. While the Mac is asleep, KeyLock is not actively blocking input: you
can wake the Mac with the keyboard, trackpad, or mouse, and Touch ID and password
entry from the keyboard continue to work.

KeyLock restores input when the timer ends, when you stop it with
`Command + Shift + U`, or when the process receives common termination signals
such as `Ctrl-C`, `SIGTERM`, `SIGHUP`, or `SIGQUIT`.

Before detaching the cursor, KeyLock also starts a small watchdog process. The
watchdog waits slightly longer than the requested duration and then re-enables
mouse-cursor association as a fallback if the main script exits unexpectedly.

If the terminal is closed or the process dies, macOS releases event taps and HID
device seizures with that process. If the computer loses power or shuts down
unexpectedly, there is no persistent lock to survive reboot; normal input returns
after the system starts again.

The only cases a script cannot cleanly handle are force-kill situations such as
`SIGKILL` or severe system failure. A forced reboot remains the last-resort
recovery path, but KeyLock is designed so ordinary screen sleep, terminal
closure, and interrupted runs should not leave input permanently blocked.

---

<a id="russian"></a>
## Русский

KeyLock - небольшой терминальный скрипт для macOS, который временно блокирует
ввод с клавиатуры, мыши и трекпада на выбранное количество секунд. Он удобен,
когда нужно быстро протереть клавиатуру или трекпад, либо ненадолго исключить
случайный ввод.

### Требования

- macOS
- Swift, доступный из Terminal, обычно через Xcode Command Line Tools
- Разрешение Accessibility для вашего терминального приложения

### Установка

Скачайте `keylock.swift` из этого релиза и положите файл в любое удобное место.

Можно запускать его напрямую через Swift:

```sh
swift keylock.swift 30
```

Можно сделать скрипт исполняемым:

```sh
chmod +x keylock.swift
./keylock.swift 30
```

Если хотите запускать его просто как `keylock`, скопируйте файл в папку,
которая находится в `PATH`, или создайте там symlink:

```sh
mkdir -p "$HOME/.local/bin"
cp keylock.swift "$HOME/.local/bin/keylock"
chmod +x "$HOME/.local/bin/keylock"
```

Если `~/.local/bin` еще не добавлена в `PATH`, добавьте эту строку в профиль
вашей оболочки (`~/.zshrc`, `~/.bashrc` или другой файл, который использует
ваш shell):

```sh
export PATH="$HOME/.local/bin:$PATH"
```

Откройте новое окно терминала или перечитайте профиль, затем запускайте:

```sh
keylock 30
```

### Использование

Заблокировать ввод на конкретное количество секунд:

```sh
keylock 20
```

Запустить без числа, чтобы использовать сохраненную длительность по умолчанию.
Если она еще не сохранена, KeyLock использует 30 секунд:

```sh
keylock
```

Сохранить длительность по умолчанию:

```sh
keylock --default 20
keylock -d 20
```

Ввести длительность по умолчанию интерактивно:

```sh
keylock --default
keylock -d
```

Остановить блокировку раньше времени:

```text
Command + Shift + U
```

Показать справку:

```sh
keylock --help
```

Длительность по умолчанию сохраняется здесь:

```text
~/Library/Application Support/KeyLock/default-seconds
```

### Разрешения

macOS требует Accessibility-разрешение для системной блокировки ввода.

Если KeyLock попросит разрешение, выдайте его вашему терминальному приложению:

```text
System Settings > Privacy & Security > Accessibility
```

После этого запустите KeyLock еще раз.

### Как Это Работает

KeyLock использует macOS Accessibility и CoreGraphics event taps, чтобы
перехватывать события клавиатуры, мыши, прокрутки и жестов трекпада, пока идет
таймер. Скрипт также пытается захватить подходящие HID-устройства и временно
отвязать движение мыши или трекпада от курсора, чтобы указатель оставался на
месте.

Во время блокировки в терминале отображается адаптивный обратный отсчет. Когда
таймер завершается, KeyLock отключает event taps, освобождает HID-устройства,
восстанавливает связь мыши с курсором и возвращает курсор в позицию, где
началась блокировка.

KeyLock не устанавливает фоновый сервис, не отправляет сетевые запросы, не меняет
настройки входа в систему и не делает постоянных изменений в системной
конфигурации ввода. Единственный постоянный файл, который он может записать, -
это файл длительности по умолчанию, указанный выше.

### Безопасность И Восстановление

Погасший или темный экран сам по себе не проблема. Если выключился только экран,
таймер продолжает идти, и ввод будет восстановлен по окончании блокировки. Если
Mac уснул, скрипт продолжит работу после пробуждения и завершится, когда увидит,
что заданное время уже прошло. Во время сна KeyLock не блокирует ввод активно:
Mac можно разбудить клавиатурой, трекпадом или мышью, а Touch ID и ввод пароля с
клавиатуры продолжают работать.

KeyLock восстанавливает ввод после окончания таймера, при ранней остановке через
`Command + Shift + U`, а также при получении обычных сигналов завершения:
`Ctrl-C`, `SIGTERM`, `SIGHUP` или `SIGQUIT`.

Перед отвязкой курсора KeyLock запускает небольшой watchdog-процесс. Он ждет
чуть дольше выбранной длительности и затем заново включает связь мыши с
курсором, если основной скрипт неожиданно завершился.

Если закрыть терминал или процесс завершится, macOS освобождает event taps и
HID-захваты вместе с этим процессом. Если компьютер потерял питание или
неожиданно выключился, постоянной блокировки, которая могла бы пережить
перезагрузку, не остается; после запуска системы ввод возвращается в обычное
состояние.

Скрипт не может аккуратно обработать только принудительное убийство процесса
через `SIGKILL` или серьезный системный сбой. Принудительная перезагрузка
остается крайним способом восстановления, но KeyLock спроектирован так, чтобы
обычное гашение экрана, закрытие терминала и прерванные запуски не оставляли
ввод заблокированным навсегда.

---

<a id="spanish"></a>
## Español

KeyLock es un pequeño script de terminal para macOS que bloquea temporalmente la
entrada del teclado, el ratón y el trackpad durante la cantidad de segundos que
elijas. Sirve para tener una ventana corta y controlada para limpiar el teclado,
limpiar el trackpad o evitar entradas accidentales mientras algo se está
ejecutando.

### Requisitos

- macOS
- Swift disponible en Terminal, normalmente mediante Xcode Command Line Tools
- Permiso de Accessibility para tu aplicación de terminal

### Instalación

Descarga `keylock.swift` desde este release y colócalo donde prefieras.

Puedes ejecutarlo directamente con Swift:

```sh
swift keylock.swift 30
```

O puedes hacerlo ejecutable:

```sh
chmod +x keylock.swift
./keylock.swift 30
```

Si quieres iniciarlo simplemente como `keylock`, copia el archivo a un
directorio que esté en tu `PATH`, o crea allí un enlace simbólico:

```sh
mkdir -p "$HOME/.local/bin"
cp keylock.swift "$HOME/.local/bin/keylock"
chmod +x "$HOME/.local/bin/keylock"
```

Si `~/.local/bin` no está en tu `PATH`, añade esta línea al perfil de tu shell
(`~/.zshrc`, `~/.bashrc` u otro archivo que use tu shell):

```sh
export PATH="$HOME/.local/bin:$PATH"
```

Abre una nueva ventana de terminal, o recarga el perfil, y luego ejecuta:

```sh
keylock 30
```

### Uso

Bloquear la entrada durante una cantidad concreta de segundos:

```sh
keylock 20
```

Ejecutar sin número para usar la duración predeterminada guardada. Si todavía no
hay una duración guardada, KeyLock usa 30 segundos:

```sh
keylock
```

Guardar una duración predeterminada:

```sh
keylock --default 20
keylock -d 20
```

Pedir la duración predeterminada de forma interactiva:

```sh
keylock --default
keylock -d
```

Detener el bloqueo antes de tiempo:

```text
Command + Shift + U
```

Mostrar ayuda:

```sh
keylock --help
```

La duración predeterminada se guarda en:

```text
~/Library/Application Support/KeyLock/default-seconds
```

### Permisos

macOS requiere permiso de Accessibility para bloquear la entrada en todo el
sistema.

Si KeyLock pide permiso, concédeselo a tu aplicación de terminal en:

```text
System Settings > Privacy & Security > Accessibility
```

Luego ejecuta KeyLock de nuevo.

### Cómo Funciona

KeyLock usa Accessibility de macOS y event taps de CoreGraphics para interceptar
eventos del teclado, ratón, scroll y gestos del trackpad mientras el temporizador
está activo. También intenta tomar control de los dispositivos HID coincidentes
y separa temporalmente el movimiento del ratón o trackpad del cursor, manteniendo
el puntero fijo.

Durante el bloqueo, la terminal muestra una cuenta regresiva adaptable con el
tiempo restante. Cuando el temporizador termina, KeyLock desactiva sus event
taps, libera cualquier captura HID, restaura la asociación entre ratón y cursor,
y mueve el cursor de vuelta a la posición donde empezó el bloqueo.

KeyLock no instala un servicio en segundo plano, no envía solicitudes de red, no
cambia ajustes de inicio de sesión y no modifica de forma permanente la
configuración de entrada del sistema. El único archivo persistente que puede
escribir es el archivo opcional de duración predeterminada mostrado arriba.

### Seguridad Y Recuperación

Una pantalla atenuada o negra no es un problema por sí misma. Si solo se apaga la
pantalla, el temporizador continúa y la entrada se restaura cuando vence el
bloqueo. Si el Mac entra en reposo, el script continúa al despertar y termina
cuando detecta que el tiempo solicitado ya pasó. Mientras el Mac está en reposo,
KeyLock no bloquea activamente la entrada: puedes despertar el Mac con el
teclado, el trackpad o el ratón, y Touch ID y la entrada de contraseña desde el
teclado siguen funcionando.

KeyLock restaura la entrada cuando termina el temporizador, cuando lo detienes
con `Command + Shift + U`, o cuando el proceso recibe señales comunes de
terminación como `Ctrl-C`, `SIGTERM`, `SIGHUP` o `SIGQUIT`.

Antes de separar el cursor, KeyLock inicia también un pequeño proceso watchdog.
El watchdog espera un poco más que la duración solicitada y luego vuelve a
activar la asociación entre ratón y cursor como respaldo si el script principal
termina de forma inesperada.

Si se cierra la terminal o muere el proceso, macOS libera los event taps y las
capturas HID junto con ese proceso. Si el ordenador pierde energía o se apaga de
forma inesperada, no queda ningún bloqueo persistente que sobreviva al reinicio;
la entrada normal vuelve cuando el sistema arranca otra vez.

Los únicos casos que un script no puede manejar limpiamente son situaciones de
forzado como `SIGKILL` o un fallo grave del sistema. Un reinicio forzado sigue
siendo la recuperación de último recurso, pero KeyLock está diseñado para que el
apagado normal de pantalla, el cierre de terminal y las ejecuciones
interrumpidas no dejen la entrada bloqueada permanentemente.
