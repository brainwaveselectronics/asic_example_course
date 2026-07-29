#!/usr/bin/env bash
# =============================================================================
# ci/run.sh — the single entrypoint for every CI check.
#
# The same script runs on your laptop and on GitHub Actions, inside the same
# pinned container image, so "passes locally" and "passes on CI" mean the same
# thing byte-for-byte.
#
# Usage:
#   ci/run.sh lint     Verilator lint of our RTL (file list: LINT_FILES below)
#   ci/run.sh unit     cocotb unit-test regression (Icarus, Python benches)
#   ci/run.sh sim      Build croc bare-metal software + Verilator smoke sim
#   ci/run.sh synth    Yosys synthesis check (IHP SG13G2)
#
# How it works:
#   * Outside the container, each subcommand re-launches itself inside the
#     IIC-OSIC-TOOLS image via `docker run --rm`. The image:tag is parsed at
#     runtime from croc/docker-compose.yml — the single source of truth for
#     the tool-version pin (currently hpretl/iic-osic-tools:2025.12; croc
#     supports no other version).
#   * Inside the container (detected via /dockerstartup, the directory holding
#     the image's entrypoint script per croc/docker-compose.yml), it runs the
#     tools natively — no docker-in-docker.
#
# Environment overrides:
#   CI_RUN_NATIVE=1    Force native execution on the host. Used by the hosted
#                      GitHub runner for the fast lint smoke check (apt
#                      Verilator instead of the 4.5 GB image). Host tool
#                      versions differ from the container, so treat native
#                      results as a smoke test, not the reference.
#
# The container invocation mirrors croc's own CI helper
# (croc/.github/actions/oseda-cmd/action.yml): same image, same entrypoint,
# same `bash -lc "source ~/.bashrc; <cmd>"` inner shell.
#
# CI structure adapted from Croc (ETH Zurich & University of Bologna); croc's
# CI scripts are Apache-2.0 licensed.
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

# -----------------------------------------------------------------------------
# RTL lint configuration — EDIT THIS LIST as the design grows (Lab 2 onwards).
# Paths are relative to the repo root. List packages before the modules that
# import them (single-pass compile order — the same rule Bender enforces for
# croc's own file lists).
# -----------------------------------------------------------------------------
LINT_FILES=(
  # "rtl/tdc_pkg.sv"          # <- uncomment / extend once rtl/ exists
  # "rtl/tdc_timestamp.sv"
  # "rtl/user_tdc.sv"
)

# Extra Verilator flags for lint. -Wall enables all lint warnings.
LINT_FLAGS=(--lint-only -Wall)

# -----------------------------------------------------------------------------
# Helpers
# -----------------------------------------------------------------------------

die() {
  echo "[CI][ERROR] $*" >&2
  exit 1
}

usage() {
  cat <<EOF
Usage: ci/run.sh <subcommand>

Subcommands:
  lint    Verilator lint of our RTL (edit LINT_FILES in this script)
  unit    Run the cocotb unit-test regression (Icarus)
  sim     Build croc software and run the Verilator smoke simulation
  synth   Run the Yosys synthesis check

Runs inside the pinned IIC-OSIC-TOOLS container (from croc/docker-compose.yml)
unless already inside it, or unless CI_RUN_NATIVE=1 is set.
EOF
}

# The IIC-OSIC-TOOLS image ships its startup machinery in /dockerstartup:
# croc/docker-compose.yml sets the container entrypoint to
# /dockerstartup/scripts/ui_startup.sh. That directory does not exist on a
# normal host, so its presence tells us we are already inside the container.
in_oseda_container() {
  [[ -d /dockerstartup ]]
}

# Parse the pinned image:tag out of croc/docker-compose.yml so the pin lives
# in exactly one place (croc's own CI does the same via `docker compose config`).
pinned_image() {
  local compose="${REPO_ROOT}/croc/docker-compose.yml"
  [[ -f "${compose}" ]] || die "croc submodule not initialized (missing ${compose}).
Run: git submodule update --init --recursive"
  local image
  image="$(sed -nE 's/^[[:space:]]*image:[[:space:]]*//p' "${compose}" | head -n 1)"
  [[ -n "${image}" ]] || die "could not parse an image: line from ${compose}"
  printf '%s\n' "${image}"
}

check_croc_checkout() {
  [[ -f "${REPO_ROOT}/croc/Bender.yml" ]] \
    || die "croc submodule not initialized. Run: git submodule update --init --recursive"
}

check_pdk_checkout() {
  # Synthesis needs the IHP SG13G2 PDK, a nested submodule of croc
  # (croc/ihp13/pdk, discovered by croc/env.sh).
  [[ -d "${REPO_ROOT}/croc/ihp13/pdk/ihp-sg13g2" ]] \
    || die "IHP PDK submodule not initialized (croc/ihp13/pdk).
Run: git submodule update --init --recursive"
}

# Re-launch this script inside the pinned container.
run_in_container() {
  local subcmd="$1"
  command -v docker >/dev/null 2>&1 \
    || die "docker not found. Install it first — see labs/lab1-environment.md"

  local image
  image="$(pinned_image)"
  echo "[CI] Pinned container image: ${image}"
  echo "[CI] Re-running '${subcmd}' inside the container ..."

  # This mirrors croc's docker-compose.yml and oseda-cmd action:
  #  * repo mounted at /foss/designs — the mount point the upstream
  #    IIC-OSIC-TOOLS start scripts use (see croc/scripts/start_vnc.sh)
  #  * run as the host user so build outputs are owned by you, not root
  #    (compose does the same with user: "${UID}:${GID}")
  #  * the image's ui_startup.sh entrypoint with `--skip` gives a plain shell
  #    instead of a VNC desktop (compose: `command: --skip bash`), and
  #    `bash -lc "source ~/.bashrc; ..."` matches croc's oseda-cmd action so
  #    the tool environment is identical to croc's own CI.
  docker run --rm \
    --user "$(id -u):$(id -g)" \
    -e UID="$(id -u)" -e GID="$(id -g)" \
    -v "${REPO_ROOT}:/foss/designs" \
    -w /foss/designs \
    --entrypoint /dockerstartup/scripts/ui_startup.sh \
    "${image}" \
    --skip bash -lc "source ~/.bashrc; /foss/designs/ci/run.sh ${subcmd}"
}

# -----------------------------------------------------------------------------
# Subcommands (these run where the tools are: in the container, or natively
# when CI_RUN_NATIVE=1)
# -----------------------------------------------------------------------------

cmd_lint() {
  if [[ ${#LINT_FILES[@]} -eq 0 ]]; then
    echo "[CI][lint] No RTL files registered for lint yet."
    echo "[CI][lint] Once rtl/ exists (Lab 2), add the files to LINT_FILES at the top of ci/run.sh."
    echo "[CI][lint] Nothing to lint — passing."
    return 0
  fi

  command -v verilator >/dev/null 2>&1 || die "verilator not found"
  echo "[CI][lint] $(verilator --version)"
  cd "${REPO_ROOT}"
  for f in "${LINT_FILES[@]}"; do
    [[ -f "${f}" ]] || die "lint file listed but not found: ${f}"
  done
  verilator "${LINT_FLAGS[@]}" "${LINT_FILES[@]}"
  echo "[CI][lint] Lint clean."
}

cmd_unit() {
  check_croc_checkout
  local cocotb_dir="${REPO_ROOT}/croc/rtl/user_domain/cocotb"
  if [[ ! -d "${cocotb_dir}" ]]; then
    echo "[CI][unit] No cocotb benches yet (${cocotb_dir} missing) — passing."
    return 0
  fi
  command -v iverilog >/dev/null 2>&1 || die "iverilog not found (cocotb track runs on Icarus)"
  command -v cocotb-config >/dev/null 2>&1 || die "cocotb not found"
  echo "[CI][unit] cocotb $(cocotb-config --version) on $(iverilog -V 2>/dev/null | head -n1)"
  make -C "${cocotb_dir}" regression
}

cmd_sim() {
  check_croc_checkout

  echo "[CI][sim] Building croc bare-metal software (croc/sw) ..."
  make -C "${REPO_ROOT}/croc/sw" all

  echo "[CI][sim] Building the Verilator model (croc/verilator) ..."
  cd "${REPO_ROOT}/croc/verilator"
  ./run_verilator.sh --build

  echo "[CI][sim] Running helloworld smoke simulation ..."
  ./run_verilator.sh --run ../sw/bin/helloworld.hex

  # Same pass criterion as croc's own CI (croc/.github/scripts/run_sim_flow.sh):
  # the UART must print the hello message into the simulation log.
  if grep -q "\[UART\] Hello World from Croc!" croc.log; then
    echo "[CI][sim] PASS — expected UART output found in croc/verilator/croc.log"
  else
    die "expected UART output '[UART] Hello World from Croc!' not found in croc/verilator/croc.log"
  fi
}

cmd_synth() {
  check_croc_checkout
  check_pdk_checkout

  echo "[CI][synth] Running Yosys synthesis (croc/yosys) ..."
  cd "${REPO_ROOT}/croc/yosys"
  ./run_synthesis.sh --synth

  # Same summary croc's CI prints (croc/.github/scripts/run_synth_flow.sh).
  echo "[CI][synth] Area report tail (croc/yosys/reports/croc_area.rpt):"
  tail -n 40 reports/croc_area.rpt
  echo "[CI][synth] PASS — synthesis completed"
}

# -----------------------------------------------------------------------------
# Dispatch
# -----------------------------------------------------------------------------

main() {
  local subcmd="${1:-}"
  case "${subcmd}" in
    lint|unit|sim|synth) ;;
    -h|--help|help|"")
      usage
      [[ -n "${subcmd}" ]] && exit 0 || exit 2
      ;;
    *)
      usage
      die "unknown subcommand: ${subcmd}"
      ;;
  esac

  if in_oseda_container; then
    echo "[CI] Detected IIC-OSIC-TOOLS container — running natively."
    "cmd_${subcmd}"
  elif [[ "${CI_RUN_NATIVE:-0}" == "1" ]]; then
    echo "[CI] CI_RUN_NATIVE=1 — running on the host."
    if [[ "${subcmd}" != "lint" ]]; then
      echo "[CI][WARNING] '${subcmd}' outside the container is unsupported territory:"
      echo "[CI][WARNING] croc only supports the pinned IIC-OSIC-TOOLS image. Results may differ."
    fi
    "cmd_${subcmd}"
  else
    run_in_container "${subcmd}"
  fi
}

main "$@"
