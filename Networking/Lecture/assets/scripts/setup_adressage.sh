#!/usr/bin/env bash
# TP Adressage : 3 LAN (bridges Linux) + 2 routeurs + 6 hôtes (4 sous-réseaux)
# Les interfaces sont créées SANS adresse IP afin que l'étudiant réalise lui-même le plan d'adressage.
# Usage : sudo bash setup_adressage.sh
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Exécuter en root (sudo)." >&2
  exit 1
fi

for ns in h1 h2 h3 h4 h5 h6 r1 r2; do
  ip netns del "$ns" 2>/dev/null || true
done
for br in br1 br2 br3; do
  ip link del "$br" 2>/dev/null || true
done

for ns in h1 h2 h3 h4 h5 h6 r1 r2; do
  ip netns add "$ns"
  ip -n "$ns" link set lo up
done

for br in br1 br2 br3; do
  ip link add "$br" type bridge
  ip link set "$br" up
done

attach_to_bridge() {
  local ns="$1" br="$2" ifname="$3"
  local host_end="${ns}-${ifname}" br_end="b-${ns}-${ifname}"
  ip link add "$host_end" type veth peer name "$br_end"
  ip link set "$host_end" netns "$ns"
  ip -n "$ns" link set "$host_end" name "$ifname"
  ip -n "$ns" link set "$ifname" up
  ip link set "$br_end" master "$br"
  ip link set "$br_end" up
}

# LAN 1 : h1, h2, r1
attach_to_bridge h1 br1 eth0
attach_to_bridge h2 br1 eth0
attach_to_bridge r1 br1 eth0

# LAN 2 : h3, h4, r1
attach_to_bridge h3 br2 eth0
attach_to_bridge h4 br2 eth0
attach_to_bridge r1 br2 eth1

# LAN 3 : h5, h6, r2
attach_to_bridge h5 br3 eth0
attach_to_bridge h6 br3 eth0
attach_to_bridge r2 br3 eth0

# Lien point-à-point r1 <-> r2
ip link add r1-eth2 type veth peer name r2-eth1
ip link set r1-eth2 netns r1
ip link set r2-eth1 netns r2
ip -n r1 link set r1-eth2 name eth2
ip -n r2 link set r2-eth1 name eth1
ip -n r1 link set eth2 up
ip -n r2 link set eth1 up

# Activation du routage sur r1 et r2
for r in r1 r2; do
  ip netns exec "$r" sysctl -qw net.ipv4.ip_forward=1
  ip netns exec "$r" sysctl -qw net.ipv6.conf.all.forwarding=1
done

echo "Topologie nue créée (h1..h6, r1, r2, bridges br1..br3)."
echo "Configurez les adresses IPv4 (192.168.1..4.0/24) et les routes statiques avec :"
echo "  sudo ip -n h1 addr add 192.168.1.10/24 dev eth0"
echo "  sudo ip -n h1 route add default via 192.168.1.1"
