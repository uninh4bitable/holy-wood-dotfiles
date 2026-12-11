# Testing

```bash
tools/validate.sh            # static checks (add --fast for the quick subset, --online for package lookups)
tests/run.sh                 # hardware fixtures, deploy engine, simulated installer runs
ONLY=installer tests/run.sh  # one suite; KEEP=1 keeps the temporary trees
```

Results below are labelled **real** (ran on real software or hardware), **simulated** (ran
against fixtures or mock commands), or **unverified**.

## Status for 1.0.0

| Area | How | Result | Kind |
| --- | --- | --- | --- |
| Shell syntax, ShellCheck | `bash -n`, `shellcheck -S warning` (installer, session, tools); `-S error` on upstream scripts | clean | real |
| Lua, JSON, TOML, Python, desktop file, PKGBUILD | `luac -p`, parsers, `desktop-file-validate`, `makepkg --printsrcinfo` | clean | real |
| QML | `qmllint` on 278 files | 0 critical errors (type warnings are expected) | real |
| Shaders | `qsb` compile and compare with the shipped `.qsb` | 6 of 6 match | real |
| Hyprland configuration | `Hyprland --verify-config` on the base with no user layer and with generated layers | `config ok` | real |
| Rust | `cargo fmt --check`, `clippy -D warnings`, `cargo test` | 31 tests pass | real |
| systemd units | `systemd-analyze --user verify` | clean | real |
| Package | `makepkg` build; contents and permissions inspected; Hyprland verify and `holy-wood-sync` run from the extracted package in a temporary home | as expected | real |
| Privacy | secrets, e-mails, home paths, MACs, image metadata, `gitleaks` on the tree and history, private deny-list | clean | real |
| Package names | official sync databases and the AUR RPC (`--online`) | all exist and are maintained | real |
| Hardware detection and driver plans | 24 simulated machines (`tests/hw/*.spec`): Intel old/new, AMD, radeon legacy, NVIDIA Kepler to Turing+, mismatch, userspace without module, third-party driver, multiple kernels with DKMS, custom kernel without headers, hybrids, multi-GPU, VMs, no GPU, peripheral battery | 173 checks pass | simulated |
| Deploy engine | temporary homes: create, update, keep edits, conflicts, symlink escape, rollback | 23 checks pass | simulated |
| Installer flows | mock `pacman`, `sudo`, `makepkg`, `git`, `systemctl`... on a fake root: dry run changes nothing, full run, idempotent second run, failure then `--resume`, keep/integrate/replace, flags, refusals (non-Arch, pacman lock, unknown option, upstream package present, orphaned or missing AUR package), another display manager kept, update and rollback, uninstall and purge | 82 checks pass | simulated |
| Detection on the author's machine | `./install.sh --hw-report` | correct, no identifiers in the report | real |
| Daily use of the shell and session | two machines: a laptop (Intel Core i5 12th gen, GTX 1650 Mobile, 24 GB DDR4, 1920×1080 @ 144 Hz) and a desktop (Core i7-12700K, RTX 4080, 32 GB DDR5, 2560×1440 @ 240 Hz) | in use | real |
| Full install in a clean Arch container | CI job `install` (no systemd, no GPU, no display manager) | runs on every push; see the Actions tab | real, partial |
| Full install on a clean physical or virtual machine, then login from SDDM and TTY | — | not done yet | **unverified** |
| NVIDIA driver installation on real cards, hybrids, legacy 580xx | — | plans tested only on fixtures | **unverified** |
| Display managers other than SDDM | — | — | **unverified** |

## Adding a hardware case

Copy a file in `tests/hw/`, change the lines (`gpu`, `kernel`, `driver`, `pkg`... are documented
at the top of `tests/lib/hwfixture.sh`), add the expected plan lines (`expect` / `expect_not`),
and run `ONLY=hw tests/run.sh`. Use public PCI IDs from the PCI ID repository, never a dump of a
real machine.

## Mock rules

The installer tests run with a `PATH` that contains only the mocks and harmless system tools:
`sudo`, `pacman`, `paru`, `systemctl` and other privileged commands are never reachable, so a test
cannot change the machine it runs on.
