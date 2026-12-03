# Orange Pi RV: mainline-образ Armbian (userpatches)

> **Note: this content was created with the help of AI. Review it before use.**

*English summary: `userpatches` for [Armbian](https://github.com/armbian/build) that build a bootable mainline-kernel image for the
Orange Pi RV (StarFive JH7110), with optional first-run presets (user, passwords, Wi-Fi, locale, SSH keys) from a local untracked file.
Untested on hardware beyond the author's board; use at your own risk. Details below (Russian).*

## Установка

Содержимое репозитория нужно скопировать в каталог `userpatches` внутри каталога сборки Armbian (рядом с `compile.sh`),
например `~/build/userpatches/`.

Сборка: `./compile.sh build BOARD=orangepirv BRANCH=current RELEASE=trixie BUILD_MINIMAL=yes KERNEL_CONFIGURE=no`

## Что делает этот набор файлов

| Файл | Назначение |
|---|---|
| `config/boards/orangepirv.csc` | плата; явный DTB (`BOOT_FDT_FILE`), boot.scr вместо extlinux, консоль только serial, проверка образа перед упаковкой |
| `config/sources/families/starfive2.conf` | mainline-ядро (последняя серия `linux-X.Y.y`), генерация конфига ядра из `make defconfig` + опции (NVMe/PCIe встроены, governor `ondemand` по умолчанию) |
| `bootscripts/boot-orangepirv.cmd` | скрипт U-Boot: исправляет `/memory` в DTB по реальному объёму ОЗУ, отключает неиспользуемые контроллеры ISP/VOUT (домены питания) |
| `bootenv/orangepirv.txt` | начальный `/boot/armbianEnv.txt` |
| `extensions/orangepirv-presets.sh` | предварительная настройка первого входа из локального файла (см. ниже) |
| `orangepirv-presets.conf.example` | шаблон файла настроек (настоящий `orangepirv-presets.conf` в git не попадает) |

Серия ядра определяется через `git ls-remote`. Для воспроизводимой или офлайн-сборки: `STARFIVE2_STABLE_SERIES=7.3`.

## Предварительная настройка (пользователь, Wi-Fi)

```bash
cp orangepirv-presets.conf.example orangepirv-presets.conf     # в каталоге userpatches
$EDITOR orangepirv-presets.conf                                # user, пароли, Wi-Fi, locale, timezone, hostname
./compile.sh build ...                                          # сборка как обычно
```

Расширение `orangepirv-presets` читает этот файл и создаёт в образе `/root/.not_logged_in_yet`, поэтому мастер первого входа Armbian
проходит без вопросов: создаёт пользователя, задаёт пароли, подключает Wi-Fi (DHCP или статический адрес), ставит locale и часовой пояс.
Можно положить публичные SSH-ключи (`ORPI_SSH_KEYS_FILE`, формат `authorized_keys`): они попадают к root и к созданному пользователю.
Файла нет: образ ведёт себя штатно и спрашивает всё на первом входе (по serial). Пустые пользователь или пароли: сборка останавливается с сообщением.

Безопасность: до первого входа пароли и ключ Wi-Fi лежат в образе открытым текстом (мастер потом удаляет файл, ключ Wi-Fi остаётся в
конфигурации сети). Не публикуйте такие образы. Файлы `orangepirv-presets.conf` и `orangepirv-authorized_keys` перечислены в `.gitignore`.

## Один раз на плату: окружение U-Boot в SPI NOR

U-Boot зашит в SPI NOR и в образ не входит. Его штатный `bootcmd` ждёт FAT-раздел в разметке StarFive и с образом Armbian не работает.
Нужно один раз записать свой `bootcmd` (через последовательную консоль, остановив автозагрузку клавишей).

Сначала резервная копия SPI (из Linux):

```bash
sudo cat /dev/mtd0ro /dev/mtd1ro /dev/mtd2ro > ~/spi-16M.bin
```

Затем в U-Boot:

```
printenv bootcmd_vendor
# если пусто (плата ещё не настраивалась):
setenv bootcmd_vendor 'run sdk_boot_env; run distro_boot_env; run distro_boot_env_test;'

setenv bootcmd 'devnum=1; run mmc_boot; devnum=0; setenv nvme_need_init true; run nvme_boot; run usb_boot; run bootcmd_vendor'
saveenv
```

Порядок поиска: microSD, затем NVMe, затем USB, затем прежняя вендорная цепочка. Стандартный поиск U-Boot находит и `/boot/boot.scr`
(образы этого набора), и `/boot/extlinux/extlinux.conf` (прежние образы), так что переход плавный.

Если что-то пошло не так: `env default -a; saveenv` в консоли U-Boot, либо из Linux
`sudo flashcp -v ~/spi-16M.bin /dev/mtd...` для нужного раздела (`mtd-utils`).

## Что проверить после первой загрузки

```bash
cat /proc/cmdline          # console=ttyS0,115200n8 ... без clk_ignore_unused и pd_ignore_unused
free -m                    # около 1.9 ГБ на плате с 2 ГиБ (не 3.8)
cat /sys/devices/system/cpu/cpufreq/policy0/scaling_governor    # ondemand
sudo cat /sys/kernel/debug/pm_genpd/pm_genpd_summary            # ISP, VOUT, VENC, VDEC, GPUA, DPHY-*: off-0 (включены только CPU и SYSTOP)
lsmod | grep -E 'jh7110.(isp|vout)|dphy'                        # пусто
```

В простое ядра работают на 375 МГц при 0.8 В, под нагрузкой на 1500 МГц при 1.04 В
(`/sys/class/regulator/*/name` = `vdd_cpu`, файл `microvolts`; `.../cpufreq/policy0/stats/time_in_state`).

## Заметки

- **HDMI не работает, это ожидаемо.** В mainline нет драйвера дисплея JH7110, а U-Boot останавливает дисплей перед запуском ядра
  (проверено на плате: simple-framebuffer создаётся и привязывается, но картинки нет). Консоль только на serial (`ttyS0`, 115200).
- **ISP/VOUT.** `boot.scr` помечает узлы `ispcrg`, `voutcrg` и `csi_phy` как `disabled`: пока они «ждут» драйверы, ядро не выключает
  неиспользуемые домены питания (`genpd sync_state`), а VOUT после U-Boot остаётся включённым. Для камеры или дисплея в
  `/boot/armbianEnv.txt` нужно `disable_isp_vout=false`.
  Если VOUT всё же остался `on`, запасной вариант: `extraargs=fw_devlink.sync_state=timeout` в `/boot/armbianEnv.txt`
  (проверено на плате).
- **Ethernet без кабеля при загрузке.** Без `clk_ignore_unused` драйвер `stmmac` не может открыть `eth0`, пока PHY не даёт такт приёма
  (`Failed to reset the dma` в `dmesg`). С подключённым кабелем при загрузке интерфейс должен подниматься сам; если кабель
  воткнули позже: `sudo ip link set eth0 up`.
- **Wi-Fi** (`brcmfmac`, AP6256 на mmc0) постоянно включён; если не нужен, `sudo ip link set wlan0 down` или отключите
  NetworkManager/wpa_supplicant для него.
- Если после правки `/boot/boot.cmd` нужно пересобрать скрипт: `mkimage -C none -A riscv -T script -d /boot/boot.cmd /boot/boot.scr`.
