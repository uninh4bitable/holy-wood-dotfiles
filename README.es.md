# Holy Wood's Dotfiles: Mugen Shell

Un escritorio Hyprland completo para Arch Linux, construido sobre
[Mugen Shell](https://github.com/tmy7533018/mugen-shell) de tmy7533018: barra y paneles en
Quickshell (QML), configuración de Hyprland en Lua, un motor nativo de luz nocturna y perfiles de
color escrito en Rust, y colores tomados del fondo de pantalla. Un solo instalador lo prepara en un
Arch recién instalado, elige el controlador gráfico adecuado para tu hardware y añade la sesión
**Holy Wood** a la pantalla de inicio. Si ya usas Hyprland, tu configuración sigue funcionando
aparte.

> **Estado:** 1.0.0, primera versión pública. La shell y su configuración son el escritorio diario
> del autor; las decisiones del instalador se prueban en 24 máquinas simuladas, y todavía no se ha
> verificado una instalación completa en una máquina limpia. Detalles en
> [Testing](docs/TESTING.md) (en inglés). Las capturas llegarán más adelante.

## Instalación

```bash
sudo pacman -S --needed git base-devel
git clone --depth 1 https://github.com/uninh4bitable/holy-wood-dotfiles.git ~/HolyWood
cd ~/HolyWood
./install.sh
```

Ejecútalo con tu usuario normal: explica cada paso que necesita root antes de pedir la
contraseña. Solo pregunta: instalación completa o personalizada, confirmación de los
controladores detectados, SDDM como pantalla de inicio, distribución del teclado y, si ya tienes
archivos de configuración, si conservarlos, integrarlos o reemplazarlos (con copia de seguridad).

- `./install.sh --dry-run` muestra el plan completo sin cambiar nada.
- `./install.sh --yes` usa las opciones recomendadas y nunca acepta por ti nada que pueda
  reemplazar o borrar algo tuyo.
- Otras opciones: `--no-drivers`, `--no-sddm`, `--custom`, `--resume`, `--help`.

## Requisitos

Arch Linux x86_64 instalado, usuario con `sudo`, conexión a internet, ~6 GiB libres en `/` y
~4 GiB en tu carpeta personal. GPU Intel (Sandy Bridge o posterior), AMD, NVIDIA (Maxwell o
posterior; las más antiguas usan nouveau) o máquina virtual con aceleración 3D.

## Hardware

El instalador detecta CPU, GPU (incluida la generación de NVIDIA), portátiles híbridos, máquinas
virtuales y **todos** los kernels instalados, y propone: Mesa/Vulkan/VA-API para Intel y AMD;
`nvidia-open` o `nvidia-open-dkms` con los headers de cada kernel para NVIDIA Turing o posterior;
la rama heredada 580xx del AUR para Maxwell–Volta; nouveau para Kepler y anteriores; `prime-run`
en híbridos; microcódigo de la CPU. Un controlador NVIDIA que ya funciona no se toca, y nunca se
modifican el gestor de arranque, los parámetros del kernel ni Secure Boot.
Más: [Hardware](docs/HARDWARE.md).

## Iniciar Holy Wood

- Desde SDDM (u otro gestor de sesiones): elige **Holy Wood**.
- Desde una consola de texto: inicia sesión y escribe `holy-wood`.

## Configuración

Casi todo está en **Ajustes** (`SUPER+,`). Para lo demás, tus archivos están en
`~/.config/holy-wood/hypr/configs/`: `user-overrides.lua` (cualquier ajuste de Hyprland),
`keybind-overrides.lua` (atajos y aplicaciones por defecto) y `local.lua` (monitores, teclado,
variables de la GPU). Las actualizaciones nunca los sobrescriben.
Más: [Configuración y temas](docs/THEMING.md).

## Actualizar, recuperar y desinstalar

```bash
cd ~/HolyWood
./update.sh               # actualiza conservando tus ajustes y archivos editados
./update.sh --rollback    # vuelve a la versión anterior
./doctor.sh               # diagnóstico de solo lectura
./uninstall.sh            # quita Holy Wood; conserva tus archivos y los paquetes compartidos
```

Más: [Mantenimiento](docs/MAINTENANCE.md) · [Solución de problemas](docs/TROUBLESHOOTING.md) ·
[Limitaciones conocidas](docs/KNOWN_LIMITATIONS.md).

## Créditos y licencia

- [Mugen Shell](https://github.com/tmy7533018/mugen-shell) de **tmy7533018** (MIT): la base de
  este proyecto.
- [Hyprland](https://hyprland.org) y [Quickshell](https://quickshell.org).
- [HyDE](https://github.com/HyDE-Project/HyDE) inspiró la forma del instalador (no incluye código
  de HyDE).

Licencia [MIT](LICENSE). Los componentes de terceros conservan sus licencias:
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
