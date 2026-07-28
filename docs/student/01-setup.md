# Setup: Your ASIC Design Environment

This guide takes you from a blank laptop to a working chip-design environment and a
first successful simulation of the Croc SoC. Expect 1–2 hours, most of it download
and compile time. When everything here works, you are ready for
[Lab 1](../../labs/lab1-environment.md).

You need no prior ASIC or EDA experience. You do need basic command-line skills
(`cd`, `ls`, running scripts) and the digital-design background from your previous
courses.

## 1. The toolbox: IIC-OSIC-TOOLS

Building a chip takes a long chain of tools: a simulator (Verilator), a synthesis
tool (Yosys), a place-and-route tool (OpenROAD), a layout editor (KLayout), a
RISC-V cross-compiler, and the *process design kit* (PDK) describing the IHP
SG13G2 130 nm technology we target. Installing all of these natively — with
mutually compatible versions — is a multi-day project and a classic way to lose a
semester.

Instead, we use **IIC-OSIC-TOOLS**, a Docker container maintained by Harald Pretl
at Johannes Kepler University Linz
([github.com/iic-jku/IIC-OSIC-TOOLS](https://github.com/iic-jku/IIC-OSIC-TOOLS)).
It packages over 80 open-source IC design tools on an Ubuntu 24.04 base, with the
IHP SG13G2 PDK pre-installed. You install exactly one thing on your machine:
Docker. Everything else runs inside the container.

### Why we pin one exact version — a lesson in reproducibility

The container is released monthly with tags like `YYYY.MM`. This course — like
the upstream Croc project — uses **exactly one tag**:

```
hpretl/iic-osic-tools:2025.12
```

The pin lives in `croc/docker-compose.yml`; `start_linux.sh` and Croc's CI jobs
read it from there, and the VNC start scripts (`start_vnc.sh`/`.bat`) default to
the same tag `2025.12`. The Croc README is blunt about it: *"The current
supported version is 2025.12, no other version is officially supported."*

This is not bureaucracy; it is your first ASIC lesson. A chip flow is a long
pipeline where tool version differences produce different netlists, different
layouts, and different bugs. "Works on my machine" is unacceptable when the
machine output is a photomask set you pay for. Pinning the container tag means:

- Your simulation results match your teammate's, the instructor's, and CI's.
- A bug report is reproducible — we debug your design, not your tool install.
- The flow that passes today still passes at tapeout time.

Corollary: **never** run `docker pull hpretl/iic-osic-tools:latest` or edit the
tag. If the course ever migrates, it happens as a reviewed change to the pinned
tag in croc (`docker-compose.yml` and the VNC scripts' default) for everyone at
once.

## 2. Host requirements

| Resource | Minimum | Recommended | Notes |
|---|---|---|---|
| Disk (free) | 30 GB | 50–80 GB | The image alone is ~4.5 GB to download; upstream requires at least 20 GB free after extraction. Budget the rest for waveform dumps, synthesis/PnR outputs, and Docker's own bookkeeping over the semester. |
| RAM | 8 GB | 16 GB | Verilator builds and OpenROAD runs are the heavy users. |
| CPU | any x86_64 or ARM64 | 4+ cores | More cores mainly speed up the Verilator build and place-and-route. |

Per operating system:

- **Linux** — the best-supported host; the Croc flow is tested upstream on Ubuntu
  and RHEL. Any mainstream distro with Docker Engine works.
- **macOS (Intel and Apple Silicon)** — supported via Docker Desktop and VNC mode.
  Since release 2025.01 the image is multi-arch (native `amd64` **and** `arm64`),
  so Apple Silicon Macs run it natively without emulation.
- **Windows** — supported via Docker Desktop (WSL 2 backend) and VNC mode, using
  the `.bat` start script from PowerShell.

## 3. Install Docker

Follow the official guides — do not improvise:

- **Linux**: install [Docker Engine](https://docs.docker.com/engine/install/) for
  your distro. Then grant your user non-root access, as described in the
  [post-install guide](https://docs.docker.com/engine/install/linux-postinstall/#manage-docker-as-a-non-root-user)
  (in short: add yourself to the `docker` group and log out/in). The course
  scripts assume you can run `docker` without `sudo`.
- **macOS / Windows**: install
  [Docker Desktop](https://docs.docker.com/desktop/) and start it. On Windows,
  Docker Desktop will set up its WSL 2 backend; accept that.

Sanity check in a terminal (PowerShell on Windows):

```sh
docker --version
docker run --rm hello-world
```

If `hello-world` prints its greeting, Docker works. Do **not** pre-download the
course image — the start scripts pull the pinned tag automatically on first use.

## 4. Clone the course repository

The course repo contains our documentation, labs, and the Croc SoC as a git
submodule (which itself has submodules, including the IHP open PDK). Clone with
submodules in one go:

```sh
git clone --recurse-submodules <repo-url>
cd rappersvil_asic
```

If you forgot the flag, or a submodule looks empty later, fix it from the `croc`
directory:

```sh
cd croc
git submodule update --init --recursive
```

Windows users without git can use
[GitHub Desktop](https://desktop.github.com/download/), which handles submodules
on clone.

> **Note:** the `artistic` submodule inside croc uses an SSH URL and may fail to
> fetch if you have no GitHub SSH key. That is fine — it is chip-art tooling you
> do not need. If it blocks you, initialize only the PDK:
> `git submodule update --init --recursive ihp13/pdk` (run inside `croc/`).

## 5. Start the container

All start scripts live in `croc/scripts/`; run them from the `croc` directory
(`start_linux.sh` needs the `docker-compose.yml` there; the VNC scripts locate
the repo from their own path). The first start downloads the ~4.5 GB image —
get coffee.

### Linux: shell mode (recommended on Linux)

```sh
cd croc
./scripts/start_linux.sh
```

This pulls the pinned image and drops you into a shell inside the container
(prompt starts with `osic:`), with the croc repository mounted at
`/fosic/designs/croc` as your working directory and your host X11 display passed
through, so GUI tools (KLayout, the OpenROAD GUI) open as normal windows. The
container runs with your own user/group ID, so files you create belong to you on
the host. Exiting the shell removes the container (`docker compose run --rm`);
your files persist because they live in the mounted repo.

### macOS and Windows (and headless Linux): VNC mode

```sh
# Linux / macOS
cd croc
./scripts/start_vnc.sh
```

```bat
:: Windows (PowerShell or cmd)
cd croc
scripts\start_vnc.bat
```

This starts the container in the background with a full Linux desktop rendered
*inside* it. Two ways to see that desktop:

1. **Browser (easiest):** open `http://localhost` — you get the desktop in a
   browser tab. Password: `abc123`.
2. **VNC viewer:** point any VNC client (TigerVNC, RealVNC, macOS Screen
   Sharing) at `localhost:5901`. Same password.

Inside the desktop, right-click to open the menu and start a terminal. The croc
repository is mounted at `/foss/designs` — run `ls` there and you should see the
familiar croc files. All course commands below are typed in this terminal.

To stop the VNC container, run the start script again: on Linux/macOS it detects
the running container and asks whether to **s**top or stop-and-**r**emove it; on
Windows the `.bat` prints the `docker stop`/`docker rm` commands for you to run.
(Removing is safe — your work lives in the mounted repo, not in the container.)

If ports 80 or 5901 are already taken on your machine, override them:
`WEBSERVER_PORT=8080 VNC_PORT=5902 ./scripts/start_vnc.sh`, then browse to
`http://localhost:8080`.

## 6. Verify the environment

Inside the container (shell mode prompt, or a terminal in the VNC desktop), check
that the key tools respond. Each command should print a version banner and exit
without error:

```sh
yosys --version                   # synthesis
openroad -version                 # place & route
verilator --version               # simulation
klayout -v                        # layout / GDS
bender --version                  # HDL dependency manager
riscv64-unknown-elf-gcc --version # RISC-V cross-compiler for Croc software
```

Also confirm you are in the right place and the PDK submodule is populated:

```sh
cd /fosic/designs/croc     # shell mode (use /foss/designs in VNC mode)
ls rtl/ sw/ verilator/ yosys/ openroad/ klayout/
ls ihp13/pdk/              # must NOT be empty — else redo the submodule step
```

Exact tool version numbers are whatever ships in the `2025.12` image — that is
the point of the pin. You never install or update tools yourself.

## 7. Smoke test: simulate Croc's helloworld

Now run the full software-plus-RTL simulation flow once, end to end. This is the
same loop you will use all semester. Inside the container, from the croc root:

```sh
# 1. Cross-compile the bare-metal software (produces bin/helloworld.hex et al.)
cd sw && make all

# 2. Build the Verilator model of the SoC, then run it with the program
cd ../verilator && ./run_verilator.sh --build --run ../sw/bin/helloworld.hex
```

Step 1 takes seconds. Step 2's build compiles the entire SoC RTL into a fast C++
simulator — several minutes on the first run. Then the testbench starts, loads
`helloworld.hex` into the chip **over a simulated JTAG connection** (JTAG is
currently Croc's only boot mechanism — the same thing you would do to a real
chip on a bench), the CVE2 RISC-V core boots, and the program prints over the
simulated UART. Success looks like this line in the output:

```
Hello World from Croc!
```

The console output is also saved to `verilator/croc.log` (build log:
`verilator/croc_build.log`), and the compiled simulator sits at
`verilator/obj_dir/Vtb_croc_soc` for later `--run`-only invocations. If you see
the greeting: congratulations, you have a working ASIC lab. Continue with
[Lab 1](../../labs/lab1-environment.md), where you explore this flow in depth, and
skim the [TDC spec](../../docs/design/tdc-spec.md) to see where the course is headed.

Every `run_*.sh` script in croc accepts `--help` — use it to orient yourself.

## 8. Troubleshooting FAQ

**`permission denied while trying to connect to the Docker daemon socket` (Linux)**
Your user cannot talk to Docker. Follow the
[non-root setup](https://docs.docker.com/engine/install/linux-postinstall/#manage-docker-as-a-non-root-user):
`sudo usermod -aG docker $USER`, then log out and back in (or reboot). Do not
work around it by running the start scripts with `sudo` — files created in the
repo would then belong to root.

**First start takes forever / pull fails**
The compressed image is ~4.5 GB; on eduroam-class Wi-Fi the first pull can take
a while — that is normal, and it happens only once. If the pull *fails* with a
rate-limit error: Docker Hub limits anonymous pulls (currently 100 per 6-hour
window per IPv4 address), which bites on shared university networks. Create a
free Docker Hub account, run `docker login`, and retry (authenticated free
accounts get 200 pulls per 6 hours).

**`no space left on device`**
Check `docker system df`. Reclaim space with `docker system prune` (removes
stopped containers and dangling images — it will not touch your repo files or
the pinned image while a container based on it exists). Also delete old waveform
dumps (`*.fst`) and `verilator/obj_dir` if you need room; they are regenerable.

**GUI tools fail with `cannot open display` (Linux X11 mode)**
`start_linux.sh` forwards your host X server (`$DISPLAY`, `/tmp/.X11-unix`).
If your session setup does not cooperate (e.g. some Wayland configurations),
do not fight it — use `./scripts/start_vnc.sh` instead. VNC renders the desktop
inside the container and needs nothing from your host display stack. That is
also why VNC is the default recommendation on macOS and Windows.

**Browser shows nothing at `localhost` (VNC mode)**
Give the container ~30 s to boot its desktop, then reload. Check the container
is up with `docker ps`. If another service occupies port 80, restart with
`WEBSERVER_PORT=8080` as shown above. The VNC password is `abc123` unless you
set `VNC_PW`.

**The start script warns about my user ID being below 1000**
`start_vnc.sh` warns because IDs below 1000 can collide with system users inside
the container. On a typical personal machine (first user = UID 1000) you will
never see this; if you do (e.g. a managed university machine), heed the warning
and ask an instructor.

**Apple Silicon / ARM64 notes**
The `2025.12` image has a native `arm64` build — no emulation, near-native speed.
If everything feels absurdly slow, check you are not forcing `amd64` (Docker
Desktop settings or a `--platform` override); the scripts do not set one. Also:
the `vsim/` flow requires commercial Questa and is not in the container on any
architecture — use the Verilator flow, as this course does throughout.

**A submodule directory is empty**
Run `git submodule update --init --recursive` inside `croc/`. If only
`artistic/` fails (SSH URL), ignore it or limit the command to `ihp13/pdk` as in
section 4.

**Something else is broken inside the container**
The upstream [IIC-OSIC-TOOLS](https://github.com/iic-jku/IIC-OSIC-TOOLS) README
covers container-level issues (ports, display, platforms) in more depth. For
course-specific problems, bring your exact command and the log file (e.g.
`verilator/croc.log`) to the lab session.

---

*The Croc SoC is developed by ETH Zurich and the University of Bologna (PULP
project), licensed under the Solderpad Hardware License v0.51 (hardware) and
Apache 2.0 (software). IIC-OSIC-TOOLS is maintained by Harald Pretl (JKU Linz).
This setup guide is original course material of this repository.*
