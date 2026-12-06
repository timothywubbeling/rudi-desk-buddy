# Rudi's desk buddy: Raspberry Pi Pico (RP2040) + 16x2 I2C LCD.
#
# A "dumb terminal": the PC does all the thinking (see host\deskbuddy.ps1) and sends two
# 16-char lines over USB; the Pico just displays them. New screens are added by editing the
# PowerShell on the PC, never by re-flashing this.
#
# Wiring: LCD SDA->GP0, SCL->GP1, VCC->VBUS, GND->GND.
#
# Protocol over USB serial (newline-terminated):
#   PC -> Pico : "<top>\t<bottom>\n"  show these two lines (each padded/truncated to 16)
#   PC -> Pico : "BOOTSEL\n"          reboot into the UF2 bootloader (virtual BOOTSEL)
import sys
import time
import machine
from machine import I2C, Pin


class LCD:
    """HD44780 behind a PCF8574 backpack (P0=RS, P2=E, P3=backlight, P4-P7=data)."""

    def __init__(self, i2c, addr):
        self.i2c, self.addr = i2c, addr
        time.sleep_ms(50)
        for n in (0x30, 0x30, 0x30, 0x20):  # reset sequence, ends in 4-bit mode
            self._nibble(n, 0)
            time.sleep_ms(5)
        for cmd in (0x28, 0x0C, 0x06, 0x01):  # 2 lines, display on, cursor off, clear
            self._byte(cmd, 0)
        time.sleep_ms(2)

    def _nibble(self, n, rs):
        b = n | rs | 0x08
        self.i2c.writeto(self.addr, bytes([b | 0x04, b]))  # data latches when E falls

    def _byte(self, v, rs=1):
        self._nibble(v & 0xF0, rs)
        self._nibble(v << 4 & 0xF0, rs)

    def show(self, top, bottom=''):
        for row, text in ((0x80, top), (0xC0, bottom)):
            self._byte(row, 0)
            for ch in '{:<16}'.format(text[:16]):
                self._byte(ord(ch))


def find_lcd():
    """Return an LCD if one answers on I2C0, else None. Never raises, so the serial
    listener (and BOOTSEL recovery) keeps working even if the LCD is unplugged."""
    try:
        i2c = I2C(0, sda=Pin(0), scl=Pin(1), freq=100000)  # PCF8574 is rated for 100 kHz
        found = i2c.scan()
        if found:
            return LCD(i2c, found[0])  # usually 0x27 or 0x3F
    except Exception:
        pass
    return None


lcd = find_lcd()


def display(top, bottom):
    if lcd:
        lcd.show(top, bottom)


display('Rudi deskbuddy', 'waiting for PC..')

while True:
    line = sys.stdin.readline()  # blocks until the PC sends a line
    if not line:
        time.sleep_ms(50)        # guard against a busy-loop if the stream ever yields nothing
        continue
    line = line.strip()
    if line == 'BOOTSEL':
        display('Rebooting to', 'BOOTSEL...')
        time.sleep_ms(300)
        machine.bootloader()
    else:
        top, _, bottom = line.partition('\t')
        display(top, bottom)
