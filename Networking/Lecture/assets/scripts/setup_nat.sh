#!/usr/bin/env bash
# TP NAT / NAPT avec Linux namespaces (client privé 192.168.1.10 <-> r1 <-> serveur "Internet" 203.0.113.10)
# Usage : sudo bash setup_nat.sh
# Le NAT n'est PAS activé automatiquement pour permettre la comparaison avant/après.
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Exécuter en root (sudo)." >&2
  exit 1
fi

for ns in client nat srv; do
  ip netns del "$ns" 2>/dev/null || true
  ip netns add "$ns"
  ip -n "$ns" link set lo up
done

ip link add c-eth0 type veth peer name n-eth0
ip link add n-eth1 type veth peer name s-eth0
ip link set c-eth0 netns client
ip link set n-eth0 netns nat
ip link set n-eth1 netns nat
ip link set s-eth0 netns srv

ip -n client link set c-eth0 name eth0
ip -n nat link set n-eth0 name eth0
ip -n nat link set n-eth1 name eth1
ip -n srv link set s-eth0 name eth0

# Côté LAN privé (RFC 1918)
ip -n client addr add 192.168.1.10/24 dev eth0
ip -n nat addr add 192.168.1.1/24 dev eth0

# Côté "public" (TEST-NET-3, RFC 5737)
ip -n nat addr add 203.0.113.1/24 dev eth1
ip -n srv addr add 203.0.113.10/24 dev eth0

ip -n client link set eth0 up
ip -n nat link set eth0 up
ip -n nat link set eth1 up
ip -n srv link set eth0 up

ip netns exec nat sysctl -qw net.ipv4.ip_forward=1
ip -n client route add default via 192.168.1.1
# Note : srv ne connaît PAS de route vers 192.168.1.0/24 (comme sur Internet, les RFC 1918 ne sont pas routables !)
ip -n srv route add default via 203.0.113.1
ip -n srv route add blackhole 192.168.0.0/16

echo "Topologie NAT prête (sans NAT activé)."
echo "1. Vérifiez que le ping client -> srv échoue (pas de route retour vers 192.168.1.0/24)."
echo "2. Activez le NAT avec nftables (moderne) :"
echo "     sudo ip netns exec nat nft add table ip mynat"
echo "     sudo ip netns exec nat nft 'add chain ip mynat postrouting { type nat hook postrouting priority 100 ; }'"
echo "     sudo ip netns exec nat nft add rule ip mynat postrouting oifname \"eth1\" masquerade"
echo "   (ou avec iptables : sudo ip netns exec nat iptables -t nat -A POSTROUTING -o eth1 -j MASQUERADE)"
echo "3. Relancez le ping et capturez sur srv (eth0) : vous voyez 203.0.113.1 comme source !"
