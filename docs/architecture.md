Living document — last reviewed 2026-12-19; update these diagrams when adding features.

# lampy-installer — Architecture

Windows installer for the Lampy WSL stack. The repo holds the PowerShell install/uninstall scripts, the NSIS wrapper definitions, the chunk manifest, and build-time helpers. It has no runtime application of its own: `install.ps1` is the product, and it performs a one-shot install of the Lampy system image as a WSL2 distro named `lampy`, then configures it and registers a Windows boot task.

`build.ps1` at the repo root is the release-build entry point: run on the build machine, it builds (or reuses the released) `lampy-single` Docker image, exports the container filesystem to `lampy-wsl.tar`, stages `install.ps1`/`uninstall.ps1`, and wraps them with the tarball into `Lampy-Setup.exe` via NSIS (`lampy.nsi`) — "Everything from code, no manual steps" per its header. `BUILD.md` documents the build pipeline steps as manual commands; `build.ps1` automates the build/export/stage/NSIS-wrap sequence (BUILD.md's slimming and release-splitting steps are not in the script).

**2026-12-19 revision — diagram-audit rebuild: build-pipeline actors in the context, code-server credential flow corrected.** Two fixes from the 2026-12-18 context-diagram audit: (1) the context diagram (§1) now draws the release-build pipeline it previously omitted — `build.ps1` builds or reuses the released `kitcosby/lampy-single:latest` Docker image, exports its filesystem to `lampy-wsl.tar`, and wraps it into `Lampy-Setup.exe` via NSIS (Docker image -> WSL distro tarball -> Lampy-Setup.exe); lampy-single's principal consumer is this installer. Docker/Docker Hub, lampy-single, and NSIS now appear as external systems E6–E8. (2) The code-server credential flow is corrected at the DFD/grounding level (the context diagram states no code-server flow): code-server on the live stack now runs `--auth none` by Kit's ruling (2026-12-18; SAD-LAMPY-001 §4.10) — its password was removed and the password env file shredded, and tailnet membership is the credential. The v1 password collection in `install.ps1` / `set-passwords.py` described in the grounding notes predates that ruling; no code-server password flow applies to the current system.

**2026-11-07 revision — pre-sign-in boot tasks, flock-guarded boot, split pgai workers.** Three changes since the 2026-10-24 revision, all in the v2 flow: (1) an OPTIONAL pre-sign-in boot recovery update (added 2026-11-02, made optional 2026-11-03 on Kit's ruling): `install-v2.ps1` step 10 registers two extra Windows scheduled tasks — `LampyStackBoot` (at startup, S4U logon for the installing user, runs the new `lampy-stack-start.sh` hidden via `run-hidden.vbs`: PostgreSQL first via `pg_ctl`, standing down if PostgreSQL is already running, then `lampy-boot.sh keepalive` holding the distro open) and `LampyNetRebind` (at startup + 2 minutes, re-applies the Tailscale-to-WSL portproxy rule for port 80 using the machine's current tailnet IP) — only with `-WithBootTasks` or an interactive yes; `uninstall.ps1` removes both tasks whenever present. The task definitions were captured from the live tasks verified on the 2026-11-01 cold-start test. (2) `wsl-envfix.py` is now `BOOT_VERSION = 3`: the `lampy-boot.sh` template it writes runs its check-and-start sequence under an `flock` guard, so two overlapping boot runs cannot both start supervisord (live incident 2026-09-29). (3) `setup-forum-v2.py` now replaces a legacy single supervisor program `pgai-worker` with the two split workers `pgai-worker-rtheory` and `pgai-worker-bible` (the R Theory and Bible corpora embed separately; definitions as on the live stack).

**2026-10-24 revision — installer v2 is now the production installer.** `install-v2.ps1` (added 2026-10-05, README rewritten for v2.0.0 on 2026-10-07) supersedes the v1 flow described in sections 1–2 for fresh installs: 14 chunks under the v2 manifest shape, a password prompted securely twice with no default and no bypass flag, a client-side from-source database build (`build-database.sh`), forum setup (`setup-forum-v2.py`), and a Bible-website refresh fetched from `kitcosby/bible-project`. The v1 processes are retained below because `install.ps1` remains in the repo; the v2-only processes are numbered 9.0–12.0 in the DFD, and the ERD now describes the v2 manifest.

The install is **per-user**: no elevation is required. Elevation matters only for the one-time WSL feature enablement (if WSL is missing, the script throws and tells the user to re-run once as administrator, enable WSL, reboot, and re-run normally). When run elevated, the boot task is registered at-startup as SYSTEM (previous behavior); the normal per-user path registers an at-logon task as the installing user. WSL distros are per-user (registered under HKCU), so an elevated SYSTEM task would not see the user's distro.

## 1. Context diagram (level 0)

```mermaid
flowchart
    E1["End user on Windows"]
    E2["GitHub (Releases, API, raw content)"]
    E3["Windows OS (WSL, Task Scheduler)"]
    E4["kitcosby/bible-project repository"]
    E5["Tailscale CLI on the target machine"]
    E6["Docker / Docker Hub (release build machine)"]
    E7["kitcosby/lampy-single — released Docker image"]
    E8["NSIS (makensis)"]

    subgraph SYS["Lampy installer — system boundary"]
        S("0 Lampy installer")
    end

    E1 -->|"install parameters (InstallDir, DistroName, TarballPath, InstallMode, WithBootTasks)"| S
    S -->|"progress output, install.log, and generated passwords (shown once)"| E1
    E1 -->|"uninstall request with YES confirmation"| S
    S -->|"uninstall progress"| E1
    S -->|"latest-release tag query (public API)"| E2
    E2 -->|"latest installer release tag"| S
    S -->|"manifest.json fetch (network, cache, or bundled fallback)"| E2
    E2 -->|"manifest with 14 chunk descriptors (v2) or 7 chunk descriptors (v1)"| S
    S -->|"chunk download requests (HTTP Range resume, 3 retries)"| E2
    E2 -->|"image chunks (14 in v2, 7 in v1)"| S
    S -->|"lampy-stack-start.sh fetch when not bundled (v2, optional boot tasks)"| E2
    E2 -->|"lampy-stack-start.sh script"| S
    S -->|"Bible website file requests (app_v2.py, papyrus-tile.png)"| E4
    E4 -->|"current Bible website files"| S
    S -->|"distro import / unregister requests"| E3
    E3 -->|"distro registration state"| S
    S -->|"WSL feature-enablement request (dism, admin only)"| E3
    E3 -->|"WSL availability"| S
    S -->|"boot-task registration / removal request"| E3
    E3 -->|"task registration state"| S
    S -->|"optional pre-sign-in boot-task registration / removal request (LampyStackBoot, LampyNetRebind)"| E3
    E3 -->|"pre-sign-in boot-task registration state"| S
    S -->|"boot-script start request and service-probe commands"| E3
    E3 -->|"service probe results"| S
    S -->|"current tailnet IPv4 query (tailscale ip -4, from the rebind script)"| E5
    E5 -->|"current tailnet IPv4 address"| S
    S -->|"release build: build the lampy-single Docker image (build.ps1)"| E6
    E6 -->|"built lampy-single Docker image"| S
    E7 -->|"released kitcosby/lampy-single:latest image, reused when present (build.ps1)"| S
    S -->|"docker export of the image filesystem as lampy-wsl.tar (WSL distro tarball)"| E6
    S -->|"wrap request: tarball plus install scripts into Lampy-Setup.exe"| E8
    E8 -->|"Lampy-Setup.exe"| S
```

## 2. Level-1 data flow diagram

```mermaid
flowchart
    E1["End user on Windows"]
    E2["GitHub (Releases, API, raw content)"]
    E3["Windows OS (WSL, Task Scheduler)"]
    E4["kitcosby/bible-project repository"]
    E5["Tailscale CLI on the target machine"]
    P1("1.0 Check pre-flight requirements")
    P2("2.0 Fetch chunk manifest")
    P3("3.0 Download, verify, and reassemble image")
    P4("4.0 Import lampy WSL distro")
    P5("5.0 Configure services inside WSL")
    P6("6.0 Register boot task")
    P7("7.0 Start and verify services")
    P8("8.0 Uninstall Lampy")
    P9("9.0 Build database from source (v2)")
    P10("10.0 Set up forum database (v2)")
    P11("11.0 Refresh Bible website (v2)")
    P12("12.0 Register optional pre-sign-in boot tasks (v2)")
    D1[("D1 Download cache")]
    D2[("D2 Lampy WSL distro")]
    D3[("D3 Locked-down secrets files in distro")]
    D4[("D4 Windows install-directory artifacts (run-hidden.vbs, rebind-portproxy.cmd)")]
    E1 -->|"install request with parameters"| P1
    P1 -->|"WSL availability probe"| E3
    E3 -->|"WSL availability"| P1
    P1 -->|"fatal error message"| E1
    P1 -->|"WSL enablement command (dism)"| E3
    P1 -->|"pre-flight OK with parameters and skip flags"| P2
    P2 -->|"release tag and manifest requests"| E2
    E2 -->|"release tag and manifest.json"| P2
    P2 -->|"manifest copy"| D1
    P2 -->|"chunk descriptors or SKIP"| P3
    P3 -->|"chunk download requests (HTTP Range resume)"| E2
    E2 -->|"chunk bytes"| P3
    D1 -->|"partial chunk lengths (resume inventory)"| P3
    P3 -->|"chunk files"| D1
    P3 -->|"reassembled tarball"| D1
    P3 -->|"install.log entries"| D1
    P3 -->|"verified tarball or SKIP"| P4
    P4 -->|"distro list query"| E3
    E3 -->|"distro registration state"| P4
    P4 -->|"data-deletion warning"| E1
    E1 -->|"YES confirmation"| P4
    P4 -->|"wsl --import and wsl --unregister commands"| E3
    P4 -->|"imported distro"| D2
    P4 -->|"imported or existing distro"| P5
    P5 -->|"boot-file version check"| D2
    D2 -->|"existing boot-file version"| P5
    P5 -->|"wsl-envfix.py invocation (BOOT_VERSION 3, flock-guarded boot script)"| D2
    P5 -->|"password prompts"| E1
    E1 -->|"typed passwords"| P5
    P5 -->|"generated passwords (shown once)"| E1
    P5 -->|"supervisor config updates and ALTER ROLE"| D2
    P5 -->|"configured distro"| P6
    P6 -->|"task registration commands"| E3
    E3 -->|"task registration state"| P6
    P6 -->|"task registration notice"| E1
    P6 -->|"boot task and distro handle"| P7
    P7 -->|"lampy-boot.sh start (flock-guarded)"| D2
    P7 -->|"probe commands (pg_isready, curl)"| D2
    D2 -->|"probe results"| P7
    P7 -->|"ready URLs"| E1
    P7 -->|"service-check failure (exit 1)"| E1
    P4 -->|"imported distro with staged sources"| P9
    P9 -->|"build-database.sh fetch when not bundled"| E2
    E2 -->|"build-database.sh script"| P9
    P9 -->|"compiled PostgreSQL and extensions, initialized cluster"| D2
    P9 -->|"built database stack"| P10
    P10 -->|"setup-forum-v2.py fetch when not bundled"| E2
    E2 -->|"setup-forum-v2.py script"| P10
    P10 -->|"forum role, schema, supervisor program, and split pgai workers (pgai-worker-rtheory, pgai-worker-bible)"| D2
    P10 -->|"forum secrets (600, root only)"| D3
    P5 -->|"service password (typed twice, v2)"| D3
    P10 -->|"forum configured"| P11
    P11 -->|"Bible website file requests"| E4
    E4 -->|"app_v2.py and papyrus-tile.png files"| P11
    P11 -->|"refreshed website files in /opt/bible/website"| D2
    P11 -->|"configured distro"| P6
    P11 -->|"configured distro"| P12
    E1 -->|"boot-task opt-in (-WithBootTasks switch or interactive yes)"| P12
    P12 -->|"lampy-stack-start.sh fetch when not bundled"| E2
    E2 -->|"lampy-stack-start.sh script"| P12
    P12 -->|"lampy-stack-start.sh installed at /usr/local/bin in the distro"| D2
    P12 -->|"run-hidden.vbs and rebind-portproxy.cmd files"| D4
    P12 -->|"LampyStackBoot and LampyNetRebind registration commands (S4U principal, at startup; NetRebind delayed 2 minutes)"| E3
    E3 -->|"pre-sign-in task registration state"| P12
    D4 -->|"rebind-portproxy.cmd executed at boot by the LampyNetRebind task"| E3
    E3 -->|"current tailnet IPv4 query (tailscale ip -4, from the rebind script)"| E5
    E5 -->|"current tailnet IPv4 address"| E3
    P12 -->|"pre-sign-in boot tasks registered (or skipped) notice"| E1
    E1 -->|"uninstall request"| P8
    P8 -->|"uninstall warning"| E1
    E1 -->|"YES confirmation"| P8
    P8 -->|"task command-line check"| E3
    E3 -->|"task command line"| P8
    P8 -->|"stop and unregister task (only if -d DistroName matches)"| E3
    P8 -->|"LampyStackBoot and LampyNetRebind stop and unregister commands (whenever present)"| E3
    P8 -->|"wsl --unregister command"| E3
    P8 -->|"install directory removal"| D1
    P8 -->|"install directory removal"| D4
    P8 -->|"uninstall progress"| E1
```

## 3. Entity–relationship diagram

No persistent application data model was observed: the repo has no schema, migration, model file, or config table — only scripts, manifests, and NSIS definitions. The only structured data definition in the repo is the chunk manifest, a download descriptor. This ERD describes that file's structure, not a managed data model. Runtime state (the WSL virtual disk, the scheduled tasks — now including the optional LampyStackBoot and LampyNetRebind pre-sign-in tasks) lives in Windows/WSL, outside the repo.

```mermaid
erDiagram
    MANIFEST {
        string base_url
        string version PK
    }
    CHUNK {
        string file PK
        string manifest_version FK
        string sha256
        int size
    }
    TARBALL {
        string name PK
        string manifest_version FK
        int derived_size
    }
    MANIFEST ||--o{ CHUNK : lists
    MANIFEST ||--|| TARBALL : describes
```

## Grounding notes

- OBSERVED (install.ps1, repo main HEAD `237e12d` v1.1.10): runs per-user with no elevation (line 11: "Runs per-user (no elevation needed)"); elevation is only for the one-time WSL feature enablement. Pre-flight fails fast on OS floor (Windows 11 = Major 10 build 22000+, floor not exact match) and on missing virtualization (VT-x/AMD-V or hypervisor); if WSL is missing and the user is not admin it throws asking for one admin re-run, else it enables WSL via dism and exits 2 (reboot, re-run).
- OBSERVED (install.ps1): repair mode (`-InstallMode repair`) with the distro already registered sets `$tarball = "SKIP"` and skips the image download entirely (Kit-verified test G009); fresh mode (`G007`) starts the download; import skips when the distro is registered in repair mode, and a fresh install over an existing distro asks `YES (all caps)` before `wsl --unregister` — it never silently destroys a distro (the v1.1.2 wipe is named in a comment as the bug this guards).
- OBSERVED (install.ps1): manifest discovery tries, in order, the public GitHub releases API for the latest tag, `raw.githubusercontent.com/<tag>/manifest.json`, the cached `<DownloadDir>/manifest.json`, then the `-FallbackManifest` bundle; aborts when all fail.
- OBSERVED (install.ps1): chunk download uses `System.Net.HttpWebRequest` with `AddRange` resume (deliberately not HttpClient — v1.1.1 comment: some machines cannot load that assembly), 3 attempts per chunk, 10 s between retries, progress every 15 s; a legacy `C:\Lampy\download` one-time migration shim moves matching chunks to the new download dir.
- OBSERVED (install.ps1): verification checks every chunk's byte size, then SHA256; a bad chunk is deleted and re-downloaded once, and a second failure aborts ("Good chunks are NEVER deleted"); the tarball is reassembled by concatenating chunks in manifest order and re-validated by size and SHA256 before use.
- OBSERVED (install.ps1): step 3 runs `wsl-envfix.py` (piped to `python3` inside the distro) only when the distro's `LAMPY_BOOT_VERSION` is below the script's `BOOT_VERSION`; passwords are collected with `Read-Host -AsSecureString` (postgres, forum, code-server; empty = generate random unambiguous or disable code-server), applied via `set-passwords.py` over stdin as base64 JSON (never logged or on a command line), and synced to PostgreSQL roles with `ALTER ROLE` via stdin psql; generated passwords are printed once. **The code-server part of this v1 password model is superseded for the current system by the 2026-12-19 grounding bullet below: code-server now runs `--auth none` with no password (Kit ruling 2026-12-18).**
- OBSERVED (install.ps1): step 4 registers the scheduled task `Lampy` running `wsl.exe -d <DistroName> -u root /usr/local/bin/lampy-boot.sh keepalive`, with `-Force` on re-register (fix for step-4 re-run failure); elevated runs register at-startup as SYSTEM, per-user runs register at-logon as the installing user.
- OBSERVED (install.ps1): step 5 shuts down any old supervisord, runs `lampy-boot.sh`, waits 60 s, then probes PostgreSQL (`pg_isready`), Apache `/`, forum `/app/`, Ollama `/api/tags`, and code-server `/` (only when enabled) — each up to 3 attempts 15 s apart, verified **from inside WSL** (comment: Windows→WSL localhost forwarding is unreliable, verified broken on Toetop 2026-09-28 — never `Invoke-WebRequest http://localhost/` from Windows); exits 1 when any check fails; prints the ready URLs.
- OBSERVED (uninstall.ps1): per-user, asks `YES (all caps)` before deleting; removes the scheduled task only when its action's command line matches `-d <DistroName>` (the v1.1.10 task-safety fix — a task for a different distro is left alone; Kit-verified test G011); then `wsl --unregister`, then removes the install dir.
- OBSERVED (manifest.json): `base_url` `https://github.com/cosbykit-afk/lampy-installer/releases/download/v1.0.0`, `data_release` `v1.0.0`, 7 chunks `lampy-public.tar.part-aa`..`part-ag` (each with `name`, `sha256`, `size`; six are 1,887,436,800 bytes, the last 228,433,920), and `tarball` `{name: lampy-public.tar, sha256: f6f71015…, size: 11553054720}` (11,553,054,720 bytes ≈ 11.6 GB decimal / 10.8 GiB). `lampy-public.tar.full.sha256` carries the same tarball hash.
- OBSERVED (lampy-slim.nsi): the current wrapper — `PRODUCT_VERSION "1.1.10"`, `RequestExecutionLevel user`, `InstallDir $LOCALAPPDATA\Lampy`, permanent `DOWNLOAD_DIR $LOCALAPPDATA\Lampy\download`; bundles exactly `install.ps1`, `uninstall.ps1`, `manifest.json`, `wsl-envfix.py`, `set-passwords.py`; detects an existing virtual disk and offers Yes=Reinstall / No=Repair / Cancel; runs install.ps1 via `nsExec::ExecToLog` with `-InstallMode`; writes per-user Start Menu shortcuts and an HKCU uninstall registry entry. The older `lampy.nsi` (PRODUCT_VERSION 1.0.0, `RequestExecutionLevel admin`, 30 GB single-file payload) is superseded.
- OBSERVED (verify-bundle.py): build-time guard that parses install.ps1/uninstall.ps1 for every `Join-Path $PSScriptRoot "<name>"` reference and asserts each file is in the staging dir and the NSIS `File` list — the check that would have caught v1.1.1 shipping without `wsl-envfix.py`.
- OBSERVED (set-passwords.py): reads JSON from the `__CONFIG_B64__` placeholder (base64, filled by install.ps1 before piping over stdin); writes each password as exactly one `environment=` line in its supervisor program section.
- OBSERVED (code-server credential posture, ground truth 2026-12-18, SAD-LAMPY-001 §4.10): code-server on the live stack runs `--auth none` by Kit's ruling — the password was removed and the env file that held it shredded; tailnet membership is the credential (the IDE is exposed tailnet-only via Tailscale Serve :8443). This supersedes the installer's v1-era code-server password collection/generation described in the `install.ps1` and `set-passwords.py` bullets above: those describe the v1 scripts as written, not a credential flow of the current system, and no code-server password flow is drawn in the DFD for the current system. The postgres and forum password flows are unaffected.
- OBSERVED (wsl-envfix.py): `BOOT_VERSION = 2`; idempotent WSL adaptations (postgres PATH/PGDATA, supervisor RPC sections, boot script); password-related environment is owned by set-passwords.py, not this script. **Superseded in part by the 2026-11-07 bullet below: BOOT_VERSION is now 3.**
- INFERRED: the DFD groups the scripts' linear numbered phases into processes; the grouping is my synthesis. Install parameters (`InstallDir`, `DistroName`, `TarballPath`, `ReleaseTag`, `DownloadDir`, `InstallMode`, `FallbackManifest`, `WithBootTasks`) are the process inputs.
- INFERRED: the "End user on Windows" runs the NSIS `Lampy-Setup.exe` GUI or the raw scripts; the NSIS choice dialog maps to `-InstallMode fresh|repair|reinstall`.
- OBSERVED (`install-v2.ps1` header, commits e89bbf74 / c51d82bf / dfb0f202, 2026-10-05/06): v2.0 flow in 11 steps — secure typed-twice password prompt (no default, no bypass flag; the well-known weak default is rejected), WSL2 enablement, download of 14 chunks from GitHub Releases (`kitcosby/lampy-installer`), chunk-hash and assembled-tarball verification, distro import, `build-database.sh` database build, cluster init and extensions, forum setup (step 7b), password stored in the locked file `/root/.lampy-secrets` (600), supervisord configuration (postgres via `pg_ctl`), boot Scheduled Task registration, and service verification. Idempotent, per-user.
- OBSERVED (`manifest.json` at HEAD, v2.0.0): `{base_url: https://github.com/kitcosby/lampy-installer/releases/download/v2.0.0, version: v2.0.0, chunks: 14 entries}` — each chunk uses the `file` key (`lampy-new.tar.part-aa` … `part-an`, 943,718,400 bytes each except the last at 827,123,712) with `sha256` and `size`; there is NO `tarball` block — install-v2 derives the tarball name (`lampy-new.tar`) and size from the chunk list (Option B parser, commit dfb0f202). This supersedes the v1 manifest shape (7 chunks, `name` key, explicit tarball block) described in the older bullet above.
- OBSERVED (`build-database.sh`, commit abc51f75, 2026-10-07): client-side from-source build with no network, apt, or Docker — compiles PostgreSQL 16.10, TimescaleDB 2.17.2, pgvector 0.8.0, and pgvectorscale 0.9.1 (plus staged pgai 0.12.1 sources) from `/opt/stage/` and `/opt/extensions/` inside the imported image, installs to `/usr/local/pgsql/`, and initializes PGDATA at `/var/lib/postgresql/data/`. install-v2 fetches this script from the repo at the manifest tag when it is not bundled alongside (commit c2f082e2).
- OBSERVED (`setup-forum-v2.py`, commit 9dd7832f, 2026-10-07): called by install-v2 after the database build — patches `/etc/supervisor/conf.d/lampy.conf` (supervisorctl sections and `[program:forum]` when missing), creates the `forum` PostgreSQL role with a generated password, loads `/opt/forum/schema.sql`, generates `FORUM_SECRET_KEY`, and writes secrets to `/root/.lampy-forum-secrets` (600, root only). Idempotent.
- OBSERVED (`install-v2.ps1` step 2b, commits 9dd7832f / be5b24b8, 2026-10-07/10): on fresh installs the installer refreshes the Bible website from `https://raw.githubusercontent.com/kitcosby/bible-project/master/website` — it downloads `app_v2.py` and `papyrus-tile.png` and copies them into `/opt/bible/website/` in the distro (an earlier draft comment named the old account; the code URL is `kitcosby/bible-project`). This is a new cross-repository flow: lampy-installer → bible-project.
- OBSERVED (local git log at 237e12d; GitHub API): v1.1.4 (NSIS window output via nsExec, service-check retries), v1.1.5 (supervisord daemon mode, idempotent boot script), v1.1.6 (quoted-password detector — repair prompts on Toetop), v1.1.7 (NSIS window output, retries), v1.1.8 (boot-file version check in repair), v1.1.9 (remove redundant mkdir), `-Force` on `Register-ScheduledTask` (step-4 re-run fix), and v1.1.10 (`237e12d`): repair skips download, uninstall task-safety. The local commits 3cedb56–237e12d (v1.1.4–v1.1.10) are absent from GitHub main; note GitHub main (`2845fb5d`) is a divergent branch that carries its own v1.1.5/v1.1.6/v1.1.9-labeled commits, so the two mains will not fast-forward. Resolving the code divergence (merge vs force-push) is Kit's decision; this doc describes the local v1.1.10 code.
- OBSERVED (`install-v2.ps1` at HEAD 52df03a9, step 10 header and the pre-sign-in block, commits bae48852 / 3b8410c6 / 451917a9, 2026-11-03): step 10 registers the logon boot task as before; the pre-sign-in tasks `LampyStackBoot` and `LampyNetRebind` (added 2026-11-02) are an OPTIONAL update (Kit 2026-11-03) registered only with `-WithBootTasks` or an interactive yes at the prompt. Both tasks use a shared principal (installing user, S4U logon, highest available, hidden, IgnoreNew). `LampyStackBoot` triggers at startup and runs `wscript.exe run-hidden.vbs`, which launches `wsl.exe -d <DistroName> -u root /usr/local/bin/lampy-stack-start.sh` with no console window. `LampyNetRebind` triggers at startup with a 2-minute delay and runs `rebind-portproxy.cmd` (written to the install directory): it reads the current tailnet IPv4 from `tailscale.exe ip -4` (exits quietly if none) and re-applies the portproxy rule (delete + add, listen port 80 on the tailnet address, connect 127.0.0.1 port 80) because IP Helper does not reliably bind the listener at boot. `lampy-stack-start.sh` is copied into the distro (fetched from the repo at the release tag when not bundled). Definitions were captured from the live tasks verified on the 2026-11-01 cold-start test.
- OBSERVED (`lampy-stack-start.sh` at HEAD): starts PostgreSQL first — `pg_ctl -D /var/lib/postgresql/data status` check, and only if not running, `pg_ctl start` with the log at `/var/lib/postgresql/data/server.log` (stand-down: an already-running PostgreSQL is left alone) — then `exec /usr/local/bin/lampy-boot.sh keepalive`, whose supervisord keepalive holds the WSL distro open. PostgreSQL is client-side (not a supervisord program).
- OBSERVED (`uninstall.ps1` at HEAD): the companion boot tasks `LampyStackBoot` and `LampyNetRebind` are removed whenever present, without the distro-name command-line check used for the main task (their action arguments contain no distro name — it lives inside `run-hidden.vbs` — and their names are Lampy-specific).
- OBSERVED (`wsl-envfix.py` at HEAD): `BOOT_VERSION = 3`; the `lampy-boot.sh` template it writes wraps the supervisorctl status check-and-start in `( flock -w 30 200 || exit 1; ... ) 200>/var/run/lampy-boot.lock`, and the daemonized supervisord closes the lock fd (`200>&-`) so it does not hold the lock for its lifetime — the v3 flock guard against two overlapping boot runs both starting supervisord (live incident 2026-09-29, commit 52df03a9).
- OBSERVED (`setup-forum-v2.py` at HEAD, commit 42d76ce3): the forum setup now replaces a legacy single `[program:pgai-worker]` supervisor section with the two split workers `[program:pgai-worker-rtheory]` and `[program:pgai-worker-bible]` — "rtheory and bible embed separately; definitions as on the live stack".
- OBSERVED (`build.ps1` at repo root): the release-build entry point — its header synopsis reads "Build pipeline: Docker image -> WSL distro tarball -> Lampy-Setup.exe" and "Everything from code, no manual steps"; its four steps are (1) build the `lampy-single` Docker image or reuse the released `kitcosby/lampy-single:latest`, (2) `docker create`/`docker export` the container filesystem to `lampy-wsl.tar`, (3) stage `install.ps1` and `uninstall.ps1`, and (4) wrap into `Lampy-Setup.exe` via NSIS (`lampy.nsi`, `makensis` when present). `BUILD.md` documents the build pipeline steps as manual PowerShell commands and does not name `build.ps1`; the slimming and chunk-splitting steps it describes are not performed by `build.ps1`.

## Relationship to the other repo

lampy-installer creates the WSL distro that lampy-admin runs inside of. Its release build is also the principal consumer of lampy-single: `build.ps1` builds or reuses the released `kitcosby/lampy-single:latest` Docker image, exports its filesystem to `lampy-wsl.tar`, and wraps it into `Lampy-Setup.exe` via NSIS (Docker image -> WSL distro tarball -> Lampy-Setup.exe). Since v2.0.0 it also fetches the current Bible website files (`app_v2.py`, `papyrus-tile.png`) from the bible-project repository on fresh installs, so a fresh Lampy install serves the current bible-project website without a separate Bible refresh step. The installer delivers the full Lampy stack including the forum app whose database the console reads and writes. The lampy-admin repo contains `Refresh-WslPortForwards.ps1`, a Windows-side script that complements the installer's port setup by refreshing WSL port forwards; the console's windowstools tab serves that same file and refreshes those forwards over SSH. The console updates itself from the lampy-admin GitHub releases, independent of any installer release.
