#!/usr/bin/env bash
# TP Congestion : n2 et n3 (10 Mbit/s, 1 ms) -> r1 (goulot 1 Mbit/s, 10 ms, pfifo limit 10) -> n4
# Usage : sudo bash setup_congestion.sh
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Exécuter en root (sudo)." >&2
  exit 1
fi

for ns in n2 n3 r1 n4; do
  ip netns del "$ns" 2>/dev/null || true
  ip netns add "$ns"
  ip -n "$ns" link set lo up
done

ip link add n2-eth0 type veth peer name r1-eth0
ip link add n3-eth0 type veth peer name r1-eth1
ip link add r1-eth2 type veth peer name n4-eth0

ip link set n2-eth0 netns n2
ip link set n3-eth0 netns n3
ip link set r1-eth0 netns r1
ip link set r1-eth1 netns r1
ip link set r1-eth2 netns r1
ip link set n4-eth0 netns n4

ip -n n2 link set n2-eth0 name eth0
ip -n n3 link set n3-eth0 name eth0
ip -n r1 link set r1-eth0 name eth0
ip -n r1 link set r1-eth1 name eth1
ip -n r1 link set r1-eth2 name eth2
ip -n n4 link set n4-eth0 name eth0

ip -n n2 addr add 10.0.0.10/24 dev eth0
ip -n r1 addr add 10.0.0.1/24 dev eth0
ip -n n3 addr add 10.0.1.10/24 dev eth0
ip -n r1 addr add 10.0.1.1/24 dev eth1
ip -n r1 addr add 10.0.2.1/24 dev eth2
ip -n n4 addr add 10.0.2.10/24 dev eth0

for ns in n2 n3 r1 n4; do ip -n "$ns" link set eth0 up; done
ip -n r1 link set eth1 up
ip -n r1 link set eth2 up

ip netns exec r1 sysctl -qw net.ipv4.ip_forward=1
ip -n n2 route add default via 10.0.0.1
ip -n n3 route add default via 10.0.1.1
ip -n n4 route add default via 10.0.2.1

# Liens d'accès (10 Mbit/s, 1 ms)
ip netns exec n2 tc qdisc add dev eth0 root netem rate 10mbit delay 1ms
ip netns exec r1 tc qdisc add dev eth0 root netem rate 10mbit delay 1ms
ip netns exec n3 tc qdisc add dev eth0 root netem rate 10mbit delay 1ms
ip netns exec r1 tc qdisc add dev eth1 root netem rate 10mbit delay 1ms

# Goulot d'étranglement sur r1:eth2 (1 Mbit/s via TBF, délai 10 ms via netem, file limitée à 10 paquets via pfifo)
ip netns exec r1 tc qdisc add dev eth2 root handle 1: tbf rate 1mbit burst 32kbit latency 200ms
ip netns exec r1 tc qdisc add dev eth2 parent 1:1 handle 10: netem delay 10ms limit 10
ip netns exec n4 tc qdisc add dev eth0 root netem delay 10ms

echo "Topologie congestion prête !"
echo "Démarrez 2 serveurs iperf3 sur n4 (ports 5201 et 5202) :"
echo "  sudo ip netns exec n4 iperf3 -s -p 5201 -i 1 &"
echo "  sudo ip netns exec n4 iperf3 -s -p 5202 -i 1 &"
echo "Puis lancez n2 puis n3 en UDP (ex. 800 kbit/s chacun pour dépasser 1 Mbit/s) :"
echo "  sudo ip netns exec n2 iperf3 -c 10.0.2.10 -p 5201 -u -b 800k -t 30"
echo "  sudo ip netns exec n3 iperf3 -c 10.0.2.10 -p 5202 -u -b 800k -t 20"
echo "Observez les pertes de paquets : sudo ip netns exec r1 tc -s qdisc show dev eth2"
