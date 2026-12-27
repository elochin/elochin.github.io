#!/usr/bin/env bash
# TP Boucle de routage et TTL : h1 -> s1 - s2 - s4 - s3 - s1 avec boucle volontaire vers 192.0.2.1
# Usage : sudo bash setup_loop_ttl.sh
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Exécuter en root (sudo)." >&2
  exit 1
fi

for ns in h1 s1 s2 s3 s4; do
  ip netns del "$ns" 2>/dev/null || true
  ip netns add "$ns"
  ip -n "$ns" link set lo up
done

link_pair() {
  local a="$1" ia="$2" ip_a="$3" b="$4" ib="$5" ip_b="$6"
  ip link add "${a}-${b}" type veth peer name "${b}-${a}"
  ip link set "${a}-${b}" netns "$a"
  ip link set "${b}-${a}" netns "$b"
  ip -n "$a" link set "${a}-${b}" name "$ia"
  ip -n "$b" link set "${b}-${a}" name "$ib"
  ip -n "$a" addr add "$ip_a" dev "$ia"
  ip -n "$b" addr add "$ip_b" dev "$ib"
  ip -n "$a" link set "$ia" up
  ip -n "$b" link set "$ib" up
}

# Hôte émetteur connecté à s1 + anneau de 4 routeurs
link_pair h1 eth0 10.0.0.10/24 s1 eth2 10.0.0.1/24
link_pair s1 eth0 10.12.0.1/30 s2 eth0 10.12.0.2/30
link_pair s2 eth1 10.24.0.1/30 s4 eth0 10.24.0.2/30
link_pair s4 eth1 10.34.0.1/30 s3 eth1 10.34.0.2/30
link_pair s3 eth0 10.13.0.1/30 s1 eth1 10.13.0.2/30

# Activation du routage et désactivation de rp_filter (nécessaire pour laisser boucler les paquets)
for r in s1 s2 s3 s4; do
  ip netns exec "$r" sysctl -qw net.ipv4.ip_forward=1
  ip netns exec "$r" sysctl -qw net.ipv4.icmp_ratelimit=0
  ip netns exec "$r" sysctl -qw net.ipv4.conf.all.rp_filter=0
  ip netns exec "$r" sysctl -qw net.ipv4.conf.default.rp_filter=0
  for iface in eth0 eth1 eth2; do
    ip netns exec "$r" sysctl -qw "net.ipv4.conf.${iface}.rp_filter=0" 2>/dev/null || true
  done
done

# Route par défaut sur h1 et routes de retour vers 10.0.0.0/24 (pour recevoir ICMP Time Exceeded)
ip -n h1 route add default via 10.0.0.1
ip -n s2 route add 10.0.0.0/24 via 10.12.0.1
ip -n s3 route add 10.0.0.0/24 via 10.13.0.2
ip -n s4 route add 10.0.0.0/24 via 10.24.0.1

# Boucle de routage volontaire vers le préfixe TEST-NET-1 (192.0.2.0/24, RFC 5737)
ip -n s1 route add 192.0.2.0/24 via 10.12.0.2
ip -n s2 route add 192.0.2.0/24 via 10.24.0.2
ip -n s4 route add 192.0.2.0/24 via 10.34.0.2
ip -n s3 route add 192.0.2.0/24 via 10.13.0.2

echo "Boucle créée ! Testez :"
echo "  sudo ip netns exec h1 ping -c 1 192.0.2.1"
echo "  sudo ip netns exec s1 tcpdump -ni eth0 icmp"
