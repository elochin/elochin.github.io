#!/usr/bin/env bash
# Script de validation automatisée de toutes les expérimentations ip netns du cours.
# Usage : sudo bash test_all_labs.sh
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Exécuter en root (sudo)." >&2
  exit 1
fi

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PASS=0
FAIL=0
SKIP=0

ok()   { echo "[PASS] $1"; PASS=$((PASS + 1)); }
fail() { echo "[FAIL] $1"; FAIL=$((FAIL + 1)); }
skip() { echo "[SKIP] $1"; SKIP=$((SKIP + 1)); }

cleanup() {
  bash "$DIR/cleanup_netns.sh" >/dev/null 2>&1 || true
}
trap cleanup EXIT

echo "=== 1. Running example (IPv4, IPv6, IP secondaire) ==="
bash "$DIR/setup_running_example.sh" >/dev/null
if ip netns exec h1 ping -c 2 -W 2 10.0.2.10 >/dev/null 2>&1; then ok "running_example ping IPv4"; else fail "running_example ping IPv4"; fi
if ip netns exec h1 ping -6 -c 2 -W 2 2001:db8:2::10 >/dev/null 2>&1; then ok "running_example ping IPv6"; else fail "running_example ping IPv6"; fi
ip -n h1 addr add 192.168.1.10/24 dev veth-h1-r1
if ip -n h1 -br addr | grep -q "192.168.1.10/24"; then ok "IP secondaire sans alias :0"; else fail "IP secondaire"; fi
cleanup

echo "=== 2. Adressage et routage statique ==="
bash "$DIR/setup_adressage.sh" >/dev/null
ip -n h1 addr add 192.168.1.10/24 dev eth0
ip -n h1 route add default via 192.168.1.1
ip -n r1 addr add 192.168.1.1/24 dev eth0
ip -n r1 addr add 192.168.4.1/24 dev eth2
ip -n r1 route add 192.168.3.0/24 via 192.168.4.2
ip -n r2 addr add 192.168.4.2/24 dev eth1
ip -n r2 addr add 192.168.3.1/24 dev eth0
ip -n r2 route add 192.168.1.0/24 via 192.168.4.1
ip -n h5 addr add 192.168.3.10/24 dev eth0
ip -n h5 route add default via 192.168.3.1
if ip netns exec h1 ping -c 2 -W 2 192.168.3.10 >/dev/null 2>&1; then ok "adressage h1 -> h5"; else fail "adressage h1 -> h5"; fi
cleanup

echo "=== 3. ARP : Hub vs Switch ==="
bash "$DIR/setup_hub_switch.sh" >/dev/null
ip netns exec n3 ping -c 1 -W 2 10.0.0.22 >/dev/null 2>&1 || true
ip netns exec n5 ping -c 1 -W 2 10.0.1.22 >/dev/null 2>&1 || true
if bridge fdb show br br-sw | grep -q "master br-sw" && ! bridge fdb show br br-sw | grep -q "permanent"; then
  ok "switch apprentissage MAC (FDB)"
else
  # Vérifie au moins la présence d'entrées dynamiques (non permanent) sur br-sw
  if bridge fdb show br br-sw | grep -qv "permanent"; then ok "switch apprentissage MAC (FDB)"; else fail "switch FDB"; fi
fi
cleanup

echo "=== 4. Boucle de routage et TTL ==="
bash "$DIR/setup_loop_ttl.sh" >/dev/null
OUT_TTL=$(LC_ALL=C ip netns exec h1 ping -c 1 -W 2 192.0.2.1 2>&1 || true)
if echo "$OUT_TTL" | grep -qiE "Time to live exceeded|TTL expired"; then
  ok "boucle TTL -> ICMP Time Exceeded"
else
  echo "$OUT_TTL"
  fail "boucle TTL"
fi
cleanup

echo "=== 5. NAT (sans NAT -> échec, avec NAT -> succès) ==="
bash "$DIR/setup_nat.sh" >/dev/null
if ! ip netns exec client ping -c 1 -W 1 203.0.113.10 >/dev/null 2>&1; then
  ok "NAT désactivé : ping bloqué"
else
  fail "NAT désactivé : ping aurait dû échouer"
fi
if command -v nft >/dev/null 2>&1; then
  ip netns exec nat nft add table ip mynat
  ip netns exec nat nft 'add chain ip mynat postrouting { type nat hook postrouting priority 100 ; }'
  ip netns exec nat nft add rule ip mynat postrouting oifname "eth1" masquerade
elif command -v iptables >/dev/null 2>&1; then
  ip netns exec nat iptables -t nat -A POSTROUTING -o eth1 -j MASQUERADE
fi
if ip netns exec client ping -c 2 -W 2 203.0.113.10 >/dev/null 2>&1; then
  ok "NAT activé : ping réussi"
else
  fail "NAT activé : ping échoué"
fi
cleanup

echo "=== 6. Congestion (tc + iperf3) ==="
if command -v iperf3 >/dev/null 2>&1; then
  bash "$DIR/setup_congestion.sh" >/dev/null
  ip netns exec n4 iperf3 -s -p 5201 -1 >/dev/null 2>&1 &
  ip netns exec n4 iperf3 -s -p 5202 -1 >/dev/null 2>&1 &
  sleep 0.5
  ip netns exec n2 iperf3 -c 10.0.2.10 -p 5201 -u -b 800k -t 3 >/dev/null 2>&1 &
  ip netns exec n3 iperf3 -c 10.0.2.10 -p 5202 -u -b 800k -t 3 >/dev/null 2>&1 &
  wait || true
  if ip netns exec r1 tc -s qdisc show dev eth2 | grep -q "dropped [1-9]"; then
    ok "congestion : paquets dropped > 0 sur r1:eth2"
  else
    fail "congestion : aucune perte détectée"
  fi
  cleanup
else
  skip "congestion (iperf3 non installé)"
fi

echo "========================================="
echo "Résultat : $PASS PASS | $FAIL FAIL | $SKIP SKIP"
[[ $FAIL -eq 0 ]]
