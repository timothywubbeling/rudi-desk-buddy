# Rudi's desk buddy

A Raspberry Pi Pico with a 16x2 LCD that sits on the desk and shows live stats about the
PC it's plugged into: CPU load and clock, RAM, battery, disk, network, ping, uptime, the
busiest process, how many Windows event-log alerts fired in the last day, plus an
excuse-o-matic and a subnet flash-card for old times' sake. Flip screens with **F1**.

## Quick start (the Pico is already flashed)

1. Download **[RudiDeskBuddy-PC.zip](https://github.com/timothywubbeling/rudi-desk-buddy/raw/main/download/RudiDeskBuddy-PC.zip)**
   from the [`download`](download) folder and extract it somewhere permanent, e.g. `Documents`.
   Auto-start remembers that spot, so leave the folder there.
2. Plug in the desk buddy. It shows `waiting for PC..`.
3. Open the extracted folder, **Shift**+right-click an empty spot, choose *Open PowerShell window here*, and run:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1
wscript launcher.vbs
```

The first line makes it start at every login; the second starts it now. Your stats appear
within a couple of seconds. The printable guide is in the [`download`](download) folder too.

## Using it

- **F1** - next screen (global hotkey while the agent runs).
- **Ctrl+Alt+F12** - push the Pico back into BOOTSEL from the PC, for re-flashing. This is
  the "virtual BOOTSEL" escape hatch, so you never need to hold the board's button.
- Stop it starting at login: `powershell -ExecutionPolicy Bypass -File .\install.ps1 -Remove`

If F1 clashes with something you use (it's normally Help), change `$HotkeyNextVk` at the top
of `deskbuddy.ps1`.

## How it's built

The Pico is a **dumb terminal**. All the thinking happens on the PC in one PowerShell
script; the Pico just displays the two lines it's sent. So new screens are added by
editing the PC script, never by re-flashing the Pico.

- `main.py` - Pico firmware (MicroPython). Reads lines over USB and drives the LCD.
- `host\deskbuddy.ps1` - the PC agent. Pure Windows PowerShell 5.1 + .NET: **nothing to install, nothing downloaded at runtime.**
- `host\install.ps1` + `host\launcher.vbs` - make the agent start automatically at login.
- `download\` - the `host` files as one zip, plus the printable guide (made from `pamphlet.html`).
  After changing anything in `host\`, rebuild the zip: `Compress-Archive host\* download\RudiDeskBuddy-PC.zip -Force`
- `Casing Model.*`, `CasingLid.stl`, `TopLid.dwg` - the 3D-printed case (the `.gcode.3mf` is sliced for a Creality K2 Plus).

### Why not "auto-download and run on plug-in"?

The original idea was for the PC to fetch and run the software by itself the moment the Pico
is plugged in. That's deliberately **not** how this works: a USB device that auto-runs
downloaded code on plug-in is the classic *BadUSB* attack. Windows disabled USB autorun
years ago to stop exactly that, and the only way to force it is to make the Pico pretend to
be a keyboard and type commands - which antivirus flags and which is a bad idea even for a
gift. Instead the agent lives on the PC and starts at login, so once it's set up there is
**still nothing to do when you plug the Pico in** - it connects on its own.

## Wiring

- LCD: SDA -> GP0, SCL -> GP1, VCC -> VBUS, GND -> GND.

## Known limits

- **CPU temperature** reads `n/a` on most laptops: Windows doesn't expose a real temp sensor
  to scripts. To get it, install [LibreHardwareMonitor](https://github.com/LibreHardwareMonitor/LibreHardwareMonitor)
  and add a reader for its WMI namespace - left out to keep the agent dependency-free.
- **Notifications:** the "Alerts 24h" screen counts Windows **event-log** errors/warnings,
  which is what's actually readable without extra software. Reading Action Center *toast*
  popups needs a signed-in WinRT permission grant and a package, so it's not included.

## Re-flashing from scratch

1. Put the Pico in BOOTSEL (press Ctrl+Alt+F12 with the agent running, or hold the board's
   **BOOTSEL** button while plugging it in). It mounts as a drive named `RPI-RP2`.
2. Copy a MicroPython `RPI_PICO` `.uf2` (<https://micropython.org/download/RPI_PICO/>) onto it.
   It reboots and appears as a COM port.
3. Copy the firmware (needs `py -m pip install mpremote` once):
   `py -m mpremote connect auto fs cp main.py :main.py` then `py -m mpremote connect auto reset`.
