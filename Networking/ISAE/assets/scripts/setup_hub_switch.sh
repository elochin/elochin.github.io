#!/usr/bin/env bash
# TP ARP : Hub (bridge Linux avec ageing_time 0) vs Switch L2 (ageing_time 300 s)
#   LAN Hub    : n3 (10.0.0.20), n4 (10.0.0.21), n7 (10.0.0.22) sur br-hub
#   LAN Switch : n5 (10.0.1.20), n6 (10.0.1.21), n8 (10.0.1.22) sur br-sw
# Usage : sudo bash setup_hub_switch.sh
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Exécuter en root (sudo)." >&2
  exit 1
fi

for ns in n3 n4 n7 n5 n6 n8; do
  ip netns del "$ns" 2>/dev/null || true
done
for br in br-hub br-sw; do
  ip link del "$br" 2>/dev/null || true
done

# Bridge configuré en HUB (ageing_time 0 => diffusion de toutes les trames unicast/broadcast)
ip link add br-hub type bridge ageing_time 0
ip link set br-hub up

# Bridge configuré en SWITCH (apprentissage MAC actif, durée par défaut 300 s)
ip link add br-sw type bridge ageing_time 30000
ip link set br-sw up

create_node() {
  local ns="$1" ipaddr="$2" br="$3"
  ip netns add "$ns"
  ip -n "$ns" link set lo up
  ip link add "${ns}-eth0" type veth peer name "v-${ns}"
  ip link set "${ns}-eth0" netns "$ns"
  ip -n "$ns" link set "${ns}-eth0" name eth0
  ip -n "$ns" addr add "$ipaddr" dev eth0
  ip -n "$ns" link set eth0 up
  ip link set "v-${ns}" master "$br"
  ip link set "v-${ns}" up
}

# Topologie HUB
create_node n3 10.0.0.20/24 br-hub
create_node n4 10.0.0.21/24 br-hub
create_node n7 10.0.0.22/24 br-hub

# Topologie SWITCH
create_node n5 10.0.1.20/24 br-sw
create_node n6 10.0.1.21/24 br-sw
create_node n8 10.0.1.22/24 br-sw

echo "Topologies Hub (br-hub, ageing_time=0) et Switch (br-sw) prêtes."
echo "Vérifiez la table FDB du switch après un ping : bridge fdb show br br-sw"
echo "Capturez sur n4 (hub) et n6 (switch) pendant un ping n3->n7 et n5->n8."
