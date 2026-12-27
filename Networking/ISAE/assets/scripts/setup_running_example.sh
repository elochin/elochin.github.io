#!/usr/bin/env bash
# Topologie de l'exemple compagnon (running example) avec Linux network namespaces
#   h1 (10.0.0.10/24) --[10 Mbit/s, 20 ms]-- r1 --[100 Mbit/s, 5 ms]-- r2 --[100 Mbit/s, 1 ms]-- h2 (10.0.2.10/24)
# Usage : sudo bash setup_running_example.sh
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Exécuter en root (sudo)." >&2
  exit 1
fi

for ns in h1 r1 r2 h2; do
  ip netns del "$ns" 2>/dev/null || true
done

ip netns add h1
ip netns add r1
ip netns add r2
ip netns add h2

# Création des paires veth
ip link add veth-h1-r1 type veth peer name veth-r1-h1
ip link add veth-r1-r2 type veth peer name veth-r2-r1
ip link add veth-r2-h2 type veth peer name veth-h2-r2

# Rattachement aux namespaces
ip link set veth-h1-r1 netns h1
ip link set veth-r1-h1 netns r1
ip link set veth-r1-r2 netns r1
ip link set veth-r2-r1 netns r2
ip link set veth-r2-h2 netns r2
ip link set veth-h2-r2 netns h2

# Interfaces loopback
for ns in h1 r1 r2 h2; do
  ip -n "$ns" link set lo up
done

# Adressage IPv4 + IPv6 (préfixe de documentation RFC 3849)
ip -n h1 addr add 10.0.0.10/24 dev veth-h1-r1
ip -n h1 addr add 2001:db8:0::10/64 dev veth-h1-r1
ip -n h1 link set veth-h1-r1 up

ip -n r1 addr add 10.0.0.1/24 dev veth-r1-h1
ip -n r1 addr add 2001:db8:0::1/64 dev veth-r1-h1
ip -n r1 link set veth-r1-h1 up

ip -n r1 addr add 10.0.1.1/24 dev veth-r1-r2
ip -n r1 addr add 2001:db8:1::1/64 dev veth-r1-r2
ip -n r1 link set veth-r1-r2 up

ip -n r2 addr add 10.0.1.2/24 dev veth-r2-r1
ip -n r2 addr add 2001:db8:1::2/64 dev veth-r2-r1
ip -n r2 link set veth-r2-r1 up

ip -n r2 addr add 10.0.2.1/24 dev veth-r2-h2
ip -n r2 addr add 2001:db8:2::1/64 dev veth-r2-h2
ip -n r2 link set veth-r2-h2 up

ip -n h2 addr add 10.0.2.10/24 dev veth-h2-r2
ip -n h2 addr add 2001:db8:2::10/64 dev veth-h2-r2
ip -n h2 link set veth-h2-r2 up

# Activation du routage IPv4/IPv6 sur r1 et r2
for r in r1 r2; do
  ip netns exec "$r" sysctl -qw net.ipv4.ip_forward=1
  ip netns exec "$r" sysctl -qw net.ipv6.conf.all.forwarding=1
  ip netns exec "$r" sysctl -qw net.ipv4.icmp_ratelimit=0
done

# Routes statiques (IPv4 & IPv6)
ip -n h1 route add default via 10.0.0.1
ip -n h1 -6 route add default via 2001:db8:0::1

ip -n r1 route add 10.0.2.0/24 via 10.0.1.2
ip -n r1 -6 route add 2001:db8:2::/64 via 2001:db8:1::2

ip -n r2 route add 10.0.0.0/24 via 10.0.1.1
ip -n r2 -6 route add 2001:db8:0::/64 via 2001:db8:1::1

ip -n h2 route add default via 10.0.2.1
ip -n h2 -6 route add default via 2001:db8:2::1

# Émulation débit + délai (bidirectionnel) avec tc netem
ip netns exec h1 tc qdisc add dev veth-h1-r1 root netem rate 10mbit delay 20ms
ip netns exec r1 tc qdisc add dev veth-r1-h1 root netem rate 10mbit delay 20ms
ip netns exec r1 tc qdisc add dev veth-r1-r2 root netem rate 100mbit delay 5ms
ip netns exec r2 tc qdisc add dev veth-r2-r1 root netem rate 100mbit delay 5ms
ip netns exec r2 tc qdisc add dev veth-r2-h2 root netem rate 100mbit delay 1ms
ip netns exec h2 tc qdisc add dev veth-h2-r2 root netem rate 100mbit delay 1ms

echo "Topologie prête ! Test rapide :"
echo "  sudo ip netns exec h1 ping -c 3 10.0.2.10"
echo "  sudo ip netns exec h1 ping -6 -c 3 2001:db8:2::10"
echo "  sudo ip netns exec h1 traceroute -n 10.0.2.10"
