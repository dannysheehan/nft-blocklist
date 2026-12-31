#!/usr/bin/env bash
# Print one validated box per line. This script never inspects or starts VMs.
set -euo pipefail
target=${2:-all}
# These are selectable suites. Scheduling is left to the caller.
weekly=(ubuntu2404 debian13 rocky9 fedora45)
release=(ubuntu2204 ubuntu2404 ubuntu2604 debian12 debian13 rocky9 rocky10
         alma8 alma9 alma10 al2023 fedora44 fedora45)
monthly=(leap156)
case "$1" in
  libvirt|orbstack|talos)
    weekly+=(leap161)
    release+=(leap161)
    monthly+=(debian14)
    ;;
  virtualbox) ;;
  *) echo "Use libvirt, virtualbox, talos or orbstack" >&2; exit 1 ;;
esac
all=("${release[@]}" "${monthly[@]}")
case "$target" in
  all) BOXES=("${all[@]}") ;;
  weekly) BOXES=("${weekly[@]}") ;;
  release) BOXES=("${release[@]}") ;;
  monthly) BOXES=("${monthly[@]}") ;;
  *)
    if [[ ! $target =~ ^[a-z0-9]+$ || " ${all[*]} " != *" $target "* ]]; then
      echo "Choose all, weekly, release, monthly or one of: ${all[*]}" >&2
      exit 1
    fi
    BOXES=("$target")
    ;;
esac

printf '%s\n' "${BOXES[@]}"
