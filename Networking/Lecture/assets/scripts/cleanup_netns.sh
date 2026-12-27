#!/usr/bin/env bash
# Nettoie tous les namespaces et bridges Linux créés par les TP du cours.
# Usage : sudo bash cleanup_netns.sh
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Exécuter en root (sudo)." >&2
  exit 1
fi

for ns in h1 h2 h3 h4 h5 h6 r1 r2 n2 n3 n4 n5 n6 n7 n8 s1 s2 s3 s4 client nat srv; do
  if ip netns list | grep -qw "$ns"; then
    ip netns del "$ns"
    echo "Supprimé namespace : $ns"
  fi
done

for br in br1 br2 br3 br-hub br-sw; do
  if ip link show "$br" &>/dev/null; then
    ip link del "$br"
    echo "Supprimé bridge : $br"
  fi
done

echo "Nettoyage terminé."
