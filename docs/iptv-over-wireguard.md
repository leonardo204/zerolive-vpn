# KT IPTV over WireGuard — OpenWrt 공유기 구현 계획

## 개요

- **목적**: 해외에서 KT IPTV STB(셋톱박스)를 사용하여 한국 IPTV를 시청한다.
- **방식**: VXLAN over WireGuard (L2 터널링)
- **핵심 원리**: WireGuard는 L3 터널이므로 멀티캐스트를 네이티브로 전달할 수 없다. VXLAN으로 L2 프레임을 캡슐화하여 WireGuard 터널 위에 가상 이더넷 세그먼트를 만들고, 해외 공유기에서 STB가 연결된 포트와 브릿지하여 STB가 마치 한국 LAN에 직접 연결된 것처럼 멀티캐스트 트래픽을 수신하게 한다.

---

## 현재 환경

### 한국 서버 구성 (Docker Compose 기반)

| 컨테이너 | 이미지 | 역할 |
|-----------|--------|------|
| wg-easy | ghcr.io/wg-easy/wg-easy:latest | WireGuard VPN 서버 + Web UI |
| smcroute | 커스텀 (debian:bookworm-slim) | KT IPTV 멀티캐스트 라우팅 |
| udpxy | agrrh/udpxy:latest | 멀티캐스트 → HTTP 유니캐스트 변환 (포트 4022) |

- 모든 컨테이너 `network_mode: host`
- smcroute는 wg-easy가 healthy 상태가 된 후 시작

### 네트워크 정보

| 항목 | 값 |
|------|-----|
| 호스트 인터페이스 | `enxb0386cf0cef5` (KT 회선) |
| 공인 IP | `121.161.160.122` |
| WireGuard 포트 | UDP `29510` |
| VPN 서브넷 | `10.8.0.0/24` |
| VPN MTU | `1420` |
| Web UI | TCP `51821` (SSH 터널로만 접근) |
| udpxy | TCP `4022` |

### 현재 등록된 멀티캐스트 채널 (smcroute.conf)

| 채널명 | 멀티캐스트 IP |
|--------|---------------|
| focus Movie 올레 | `233.18.158.159` |
| tv조선2 | `233.15.200.246` |

---

## 아키텍처

### 전체 구성도

```
 [한국 서버 (121.161.160.122)]                    [해외 OpenWrt 공유기]
 ┌─────────────────────────────┐                  ┌─────────────────────────┐
 │                             │                  │                         │
 │  KT 회선 (enxb0386cf0cef5) │                  │   WAN (인터넷)          │
 │       │                     │                  │     │                   │
 │       │ 멀티캐스트          │                  │  WireGuard Client       │
 │       │ 233.x.x.x          │                  │  (wg0: 10.8.0.x)       │
 │       ▼                     │                  │     │                   │
 │  ┌─────────┐                │                  │  ┌──┴──────┐            │
 │  │smcroute │─── mroute ──┐  │                  │  │ vxlan100│            │
 │  └─────────┘             │  │                  │  └──┬──────┘            │
 │                          ▼  │   WireGuard      │     │                   │
 │  ┌──────────┐   ┌────────┐  │   Tunnel (UDP)   │  ┌──┴──────┐            │
 │  │  wg-easy │───│  wg0   │◄─┼──────────────────┼──│  wg0    │            │
 │  └──────────┘   └────────┘  │   10.8.0.0/24    │  └─────────┘            │
 │                    │        │                  │     │                   │
 │              ┌─────┴─────┐  │   VXLAN (VNI=100)│  ┌──┴──────┐            │
 │              │  vxlan100 │◄─┼──────────────────┼──│ br-iptv │            │
 │              └───────────┘  │   over WireGuard │  │(vxlan100│            │
 │                             │                  │  │+ eth0.2)│            │
 │  ┌──────────┐               │                  │  └──┬──────┘            │
 │  │  udpxy   │ (기존 유지)   │                  │     │                   │
 │  └──────────┘               │                  │  LAN 포트 (eth0.2)     │
 │                             │                  │     │                   │
 └─────────────────────────────┘                  └─────┼───────────────────┘
                                                        │
                                                   ┌────┴────┐
                                                   │ KT STB  │
                                                   └─────────┘
```

### 데이터 흐름

```
KT 멀티캐스트 (233.x.x.x)
  → enxb0386cf0cef5 (호스트 인터페이스)
    → smcroute (mroute to vxlan100)
      → vxlan100 (L2 캡슐화, VNI=100)
        → wg0 (WireGuard 암호화)
          ─── 인터넷 ───
        → wg0 (OpenWrt, 복호화)
      → vxlan100 (L2 디캡슐화)
    → br-iptv (브릿지)
  → eth0.2 (STB 전용 LAN 포트)
    → KT STB
```

---

## 필수 요구사항

### 하드웨어

**OpenWrt 공유기 추천 모델**:

| 모델 | RAM | CPU | 포트 | 비고 |
|------|-----|-----|------|------|
| GL.iNet GL-MT6000 (Flint 2) | 1GB | MT7986A 2GHz | 2.5G x2, 1G x4 | 최추천, 성능 충분 |
| GL.iNet GL-MT3000 (Beryl AX) | 512MB | MT7981B 1.3GHz | 1G x2 | 소형, 기본 사용 |
| GL.iNet GL-AXT1800 (Slate AX) | 512MB | IPQ6000 1.2GHz | 1G x3 | 무난한 선택 |
| Xiaomi AX3200 / Redmi AX6S | 256MB | MT7622B | 1G x4 | 저가형, 최소 사양 |

**최소 사양**:
- RAM: 256MB 이상 (512MB 권장)
- CPU: Dual Core 이상 (WireGuard 암호화 + VXLAN 처리)
- LAN 포트: 2개 이상 (일반 LAN + STB 전용)
- OpenWrt 23.05+ 지원

### 소프트웨어 (OpenWrt 패키지)

```bash
opkg update
opkg install \
  kmod-wireguard      \  # WireGuard 커널 모듈
  wireguard-tools     \  # wg, wg-quick 등 유틸리티
  luci-proto-wireguard\  # LuCI Web UI에서 WireGuard 설정
  kmod-vxlan          \  # VXLAN 커널 모듈
  ip-full             \  # ip 명령 전체 (vxlan, bridge 등)
  kmod-bridge          \  # 브릿지 커널 모듈 (보통 기본 포함)
  tcpdump             \  # 디버깅용
  luci-app-firewall      # 방화벽 관리 UI
```

---

## 구현 단계

### Phase 1: 서버 측 VXLAN 설정

`network_mode: host`이므로 모든 네트워크 설정은 호스트 레벨에서 이루어진다. VXLAN 인터페이스도 호스트에서 직접 생성한다.

#### 1-1. VXLAN 인터페이스 생성 스크립트

파일: `/home/zerolive/work/zerolive-vpn/scripts/setup-vxlan.sh`

```bash
#!/bin/bash
# VXLAN 인터페이스 생성 (서버 측)
# 사용법: sudo bash scripts/setup-vxlan.sh <REMOTE_VPN_IP>
# 예시:   sudo bash scripts/setup-vxlan.sh 10.8.0.2

set -e

REMOTE_VPN_IP="${1:?Usage: $0 <REMOTE_VPN_IP> (e.g. 10.8.0.2)}"
VXLAN_ID=100
VXLAN_DEV="vxlan100"
LOCAL_VPN_IP="10.8.0.1"          # WireGuard 서버 IP
VXLAN_MTU=1370                    # 1420 (WG) - 50 (VXLAN 헤더) = 1370

echo "[vxlan] 기존 인터페이스 정리..."
ip link del "${VXLAN_DEV}" 2>/dev/null || true

echo "[vxlan] VXLAN 인터페이스 생성: VNI=${VXLAN_ID}, local=${LOCAL_VPN_IP}, remote=${REMOTE_VPN_IP}"
ip link add "${VXLAN_DEV}" type vxlan \
    id "${VXLAN_ID}" \
    local "${LOCAL_VPN_IP}" \
    remote "${REMOTE_VPN_IP}" \
    dev wg0 \
    dstport 4789 \
    nolearning

ip link set "${VXLAN_DEV}" mtu "${VXLAN_MTU}"
ip link set "${VXLAN_DEV}" up
ip link set "${VXLAN_DEV}" multicast on

echo "[vxlan] 인터페이스 상태:"
ip -d link show "${VXLAN_DEV}"
echo "[vxlan] 완료. smcroute.conf에 vxlan100을 추가하고 smcroute를 재시작하라."
```

#### 1-2. smcroute.conf 수정

기존 `wg0`으로 라우팅하던 것에 `vxlan100`을 추가한다. **기존 udpxy 용 wg0 라우팅은 유지**하면서 vxlan100에도 포워딩한다.

```conf
# SMCRoute configuration for KT IPTV multicast routing
# Routes multicast traffic from enxb0386cf0cef5 (WAN) to:
#   - wg0: udpxy 기반 HTTP 스트리밍 (기존)
#   - vxlan100: VXLAN L2 터널 → STB 직접 수신 (신규)

# --- KT IPTV channels ---

# focus Movie 올레
mgroup from enxb0386cf0cef5 group 233.18.158.159
mroute from enxb0386cf0cef5 group 233.18.158.159 to wg0 vxlan100

# tv조선2
mgroup from enxb0386cf0cef5 group 233.15.200.246
mroute from enxb0386cf0cef5 group 233.15.200.246 to wg0 vxlan100

# --- Add more channels below as needed ---
# mgroup from enxb0386cf0cef5 group <CHANNEL_IP>
# mroute from enxb0386cf0cef5 group <CHANNEL_IP> to wg0 vxlan100
```

> **주의**: `mroute`의 목적지에 여러 인터페이스를 공백으로 구분하여 나열할 수 있다 (`to wg0 vxlan100`).

#### 1-3. smcroute 컨테이너 entrypoint.sh 수정

vxlan100 인터페이스가 생성된 후 smcroute가 시작되어야 한다. entrypoint.sh에 vxlan100 대기 로직을 추가한다.

```bash
#!/bin/sh
set -e

echo "[smcroute] Waiting for wg0 interface..."
while ! ip link show wg0 >/dev/null 2>&1; do
    sleep 2
done
echo "[smcroute] wg0 interface detected"

echo "[smcroute] Waiting for vxlan100 interface..."
while ! ip link show vxlan100 >/dev/null 2>&1; do
    echo "[smcroute] vxlan100 not found, retrying in 5s..."
    sleep 5
done
echo "[smcroute] vxlan100 interface detected"

# Enable multicast on interfaces
ip link set wg0 multicast on
ip link set vxlan100 multicast on
echo "[smcroute] Multicast enabled on wg0, vxlan100"

# TTL adjustment for multicast packets crossing interfaces
iptables -t mangle -A PREROUTING -d 233.0.0.0/8 -p udp -j TTL --ttl-inc 1 2>/dev/null || true

echo "[smcroute] Starting smcrouted..."
exec smcrouted -n -l debug
```

#### 1-4. 서버 시작 순서

```bash
# 1. Docker Compose 시작 (wg-easy + udpxy; smcroute는 vxlan100 대기 상태)
docker compose up -d

# 2. wg-easy가 healthy 될 때까지 대기
docker compose exec wg-easy wg show

# 3. OpenWrt 공유기가 WireGuard에 연결된 후, VXLAN 생성
# (OpenWrt의 VPN IP가 10.8.0.2라고 가정)
sudo bash scripts/setup-vxlan.sh 10.8.0.2

# 4. smcroute가 자동으로 vxlan100을 감지하고 시작됨
docker compose logs -f smcroute
```

---

### Phase 2: OpenWrt 공유기 설정

#### 2-1. WireGuard 클라이언트 설정

`/etc/config/network` 에 추가:

```
# WireGuard VPN 인터페이스
config interface 'wgvpn'
    option proto 'wireguard'
    option private_key '<PRIVATE_KEY>'    # wg genkey로 생성
    list addresses '10.8.0.2/24'
    option mtu '1420'

config wireguard_wgvpn
    option description 'Korea VPN Server'
    option public_key '<SERVER_PUBLIC_KEY>'
    option endpoint_host '121.161.160.122'
    option endpoint_port '29510'
    list allowed_ips '0.0.0.0/0'
    option persistent_keepalive '25'
```

또는 LuCI Web UI에서 설정:
1. Network > Interfaces > Add new interface
2. Protocol: WireGuard VPN
3. Private Key, Peer Public Key, Endpoint 입력
4. Allowed IPs: `0.0.0.0/0` (모든 트래픽 VPN 경유) 또는 필요한 대역만

#### 2-2. VXLAN 인터페이스 설정

`/etc/config/network` 에 추가:

```
# VXLAN 인터페이스 (WireGuard 위에 L2 터널)
config interface 'vxlan100'
    option proto 'vxlan'
    option peeraddr '10.8.0.1'           # 한국 서버 WireGuard IP
    option vid '100'                      # VXLAN Network Identifier
    option port '4789'                    # VXLAN 기본 포트
    option mtu '1370'                     # 1420 - 50
    option tunlink 'wgvpn'               # WireGuard 인터페이스 위에 생성
```

> **참고**: OpenWrt 23.05+에서 `proto vxlan`을 지원한다. 지원하지 않는 버전이면 아래 수동 방식을 사용한다.

**수동 방식** (hotplug 스크립트):

파일: `/etc/hotplug.d/iface/99-vxlan`

```bash
#!/bin/sh
[ "$ACTION" = "ifup" ] && [ "$INTERFACE" = "wgvpn" ] && {
    logger -t vxlan "WireGuard up, creating vxlan100..."
    ip link del vxlan100 2>/dev/null
    ip link add vxlan100 type vxlan \
        id 100 \
        local 10.8.0.2 \
        remote 10.8.0.1 \
        dev wg0 \
        dstport 4789 \
        nolearning
    ip link set vxlan100 mtu 1370
    ip link set vxlan100 up
    ip link set vxlan100 multicast on

    # br-iptv에 추가
    brctl addif br-iptv vxlan100 2>/dev/null || true
    logger -t vxlan "vxlan100 created and added to br-iptv"
}
```

#### 2-3. VLAN 분리 (STB 전용 포트)

STB를 연결할 LAN 포트를 별도 VLAN으로 분리한다. 예: LAN 포트 4번을 STB 전용으로 사용.

`/etc/config/network`:

```
# DSA 기반 (OpenWrt 21.02+)
# STB 전용 VLAN (LAN 포트 4번 = lan4)
config bridge-vlan
    option device 'br-lan'
    option vlan '2'
    list ports 'lan4:u'    # untagged - STB는 VLAN 인식 못함

# STB 전용 인터페이스 (VLAN 2)
config interface 'stb'
    option device 'br-lan.2'
    option proto 'none'    # IP 불필요, 브릿지만 사용
```

> **참고**: 공유기 모델에 따라 포트 이름이 다를 수 있다 (`lan1`~`lan4`, `eth0`~`eth3` 등). `ubus call network.device status` 명령으로 확인한다.

#### 2-4. 브릿지 구성 (vxlan100 + STB 포트)

VXLAN 인터페이스와 STB 포트를 같은 브릿지에 넣어 L2 통신을 가능하게 한다.

`/etc/config/network`:

```
# IPTV 브릿지 (vxlan100 + STB 포트)
config device
    option type 'bridge'
    option name 'br-iptv'
    option mtu '1370'
    list ports 'vxlan100'
    # STB 포트는 VLAN 분리 방식에 따라 추가
    # DSA: list ports 'br-lan.2'
    # 또는 직접: list ports 'lan4'

config interface 'iptv'
    option device 'br-iptv'
    option proto 'none'          # IP 불필요
    option defaultroute '0'
    option delegate '0'
```

> **핵심**: br-iptv는 IP를 가질 필요가 없다. 순수 L2 브릿지로서 VXLAN의 이더넷 프레임을 STB에 전달하는 역할만 한다.

#### 2-5. 방화벽 설정

`/etc/config/firewall`:

```
# IPTV 존 (방화벽 최소화 - L2 브릿지이므로 대부분 바이패스)
config zone
    option name 'iptv'
    list network 'iptv'
    option input 'ACCEPT'
    option output 'ACCEPT'
    option forward 'ACCEPT'

# WireGuard VPN 존
config zone
    option name 'vpn'
    list network 'wgvpn'
    option input 'ACCEPT'
    option output 'ACCEPT'
    option forward 'ACCEPT'

# VPN → WAN 포워딩 (VPN을 통한 인터넷)
config forwarding
    option src 'vpn'
    option dest 'wan'

# VXLAN 포트 허용 (WireGuard 안에서 오므로 vpn 존)
config rule
    option name 'Allow-VXLAN'
    option src 'vpn'
    option proto 'udp'
    option dest_port '4789'
    option target 'ACCEPT'

# 멀티캐스트 허용
config rule
    option name 'Allow-Multicast-IPTV'
    option src 'vpn'
    option proto 'udp'
    option dest_ip '233.0.0.0/8'
    option target 'ACCEPT'
```

#### 2-6. IGMP/멀티캐스트 설정

STB가 IGMP Join을 보내면 br-iptv를 통해 VXLAN으로 전달되어야 한다. OpenWrt에서 IGMP snooping을 적절히 설정한다.

```bash
# br-iptv에서 IGMP snooping 비활성화 (소규모 환경에서는 끄는 것이 안정적)
echo 0 > /sys/devices/virtual/net/br-iptv/bridge/multicast_snooping
```

부팅 시 자동 적용을 위해 `/etc/rc.local`에 추가:

```bash
# IGMP snooping off for IPTV bridge
echo 0 > /sys/devices/virtual/net/br-iptv/bridge/multicast_snooping
exit 0
```

#### 2-7. 부팅 시 자동 시작 종합

모든 설정이 `/etc/config/network`와 `/etc/config/firewall`에 들어가면 부팅 시 자동 적용된다. 추가적으로 hotplug 스크립트로 VXLAN 생성 순서를 보장한다.

최종 `/etc/hotplug.d/iface/99-vxlan`:

```bash
#!/bin/sh

[ "$ACTION" = "ifup" ] && [ "$INTERFACE" = "wgvpn" ] && {
    logger -t vxlan "WireGuard ifup, setting up VXLAN..."

    # VXLAN 생성 (proto vxlan 대신 수동 생성 시)
    ip link del vxlan100 2>/dev/null
    ip link add vxlan100 type vxlan \
        id 100 \
        local 10.8.0.2 \
        remote 10.8.0.1 \
        dev wg0 \
        dstport 4789 \
        nolearning
    ip link set vxlan100 mtu 1370
    ip link set vxlan100 up
    ip link set vxlan100 multicast on

    # 브릿지에 추가
    brctl addif br-iptv vxlan100 2>/dev/null || true

    # IGMP snooping 비활성화
    echo 0 > /sys/devices/virtual/net/br-iptv/bridge/multicast_snooping 2>/dev/null

    logger -t vxlan "VXLAN setup complete"
}

[ "$ACTION" = "ifdown" ] && [ "$INTERFACE" = "wgvpn" ] && {
    logger -t vxlan "WireGuard ifdown, removing VXLAN..."
    ip link del vxlan100 2>/dev/null
    logger -t vxlan "VXLAN removed"
}
```

---

### Phase 3: 테스트 및 검증

#### 3-1. WireGuard 터널 연결 확인

```bash
# OpenWrt에서
wg show
# 출력에 latest handshake, transfer 등이 보여야 한다

ping -c 3 10.8.0.1
# 한국 서버 VPN IP에 ping 가능해야 한다
```

#### 3-2. VXLAN 인터페이스 상태 확인

```bash
# 서버에서
ip -d link show vxlan100
# state UP, vxlan id 100, remote 10.8.0.2 확인

# OpenWrt에서
ip -d link show vxlan100
# state UP, vxlan id 100, remote 10.8.0.1 확인

# 브릿지 상태 확인
brctl show br-iptv
# vxlan100과 STB 포트가 모두 포함되어야 한다
```

#### 3-3. VXLAN L2 연결 테스트

```bash
# 서버에서 vxlan100에 임시 IP 부여하여 테스트
ip addr add 192.168.100.1/24 dev vxlan100

# OpenWrt에서도 임시 IP 부여
ip addr add 192.168.100.2/24 dev br-iptv

# 양쪽에서 ping
ping -c 3 192.168.100.1   # OpenWrt → 서버
ping -c 3 192.168.100.2   # 서버 → OpenWrt

# 테스트 후 IP 제거
ip addr del 192.168.100.1/24 dev vxlan100   # 서버
ip addr del 192.168.100.2/24 dev br-iptv    # OpenWrt
```

#### 3-4. 멀티캐스트 수신 확인

```bash
# 서버에서: smcroute가 vxlan100으로 포워딩하는지 확인
tcpdump -i vxlan100 -n udp dst 233.18.158.159 -c 5

# OpenWrt에서: vxlan100을 통해 멀티캐스트가 들어오는지 확인
tcpdump -i vxlan100 -n udp dst 233.18.158.159 -c 5

# OpenWrt에서: br-iptv에서 멀티캐스트 확인
tcpdump -i br-iptv -n udp dst 233.18.158.159 -c 5

# smcroute 상태 확인 (서버)
docker compose exec smcroute smcroutectl show routes
```

#### 3-5. STB 채널 전환 테스트

1. STB 전원 켜기
2. STB가 DHCP로 IP를 받는지 확인 (필요 시 br-iptv에 DHCP 서버 설정)
3. 채널 목록 로딩 확인
4. 채널 전환 시 화면 출력 확인
5. 채널 전환 시간 측정 (3초 이내가 정상)

> **참고**: STB가 DHCP를 필요로 할 수 있다. 이 경우 OpenWrt에서 br-iptv에 대한 DHCP 서버를 설정하거나, STB에 고정 IP를 수동 설정한다.

---

## MTU 고려사항

각 구간의 MTU를 정확히 설정해야 패킷 분할/드롭을 방지할 수 있다.

```
구간                     오버헤드        유효 MTU
──────────────────────────────────────────────────
인터넷 (이더넷)          -              1500
WireGuard (wg0)          80 (WG 헤더)   1420
VXLAN (vxlan100)         50 (VXLAN 헤더) 1370
br-iptv / STB 포트       -              1370
──────────────────────────────────────────────────
```

| 설정 위치 | 인터페이스 | MTU 값 |
|-----------|-----------|--------|
| 서버 wg-easy | wg0 | 1420 (WG_MTU 환경변수) |
| 서버 VXLAN | vxlan100 | 1370 |
| OpenWrt WireGuard | wg0 | 1420 |
| OpenWrt VXLAN | vxlan100 | 1370 |
| OpenWrt 브릿지 | br-iptv | 1370 |

> **VXLAN 오버헤드 상세**: 이더넷(14) + IP(20) + UDP(8) + VXLAN(8) = 50 바이트

---

## 트러블슈팅

### 일반적인 문제

| 증상 | 원인 | 해결 |
|------|------|------|
| STB 화면 안 나옴 | 멀티캐스트 미수신 | tcpdump로 각 구간 확인 |
| 화면 깨짐/끊김 | MTU 불일치 | 모든 구간 MTU 재확인 |
| 채널 전환 느림 | IGMP Join 지연 | smcroute에서 미리 mgroup 등록 |
| VXLAN 생성 실패 | wg0 미활성 | WireGuard 연결 먼저 확인 |
| smcroute 포워딩 안됨 | vxlan100 multicast off | `ip link set vxlan100 multicast on` |
| STB DHCP 실패 | br-iptv에 DHCP 없음 | dnsmasq 또는 고정 IP 설정 |
| 패킷 드롭 | 방화벽 차단 | iptables -L -v -n 확인 |

### 디버깅 명령어 모음

```bash
# === 서버 측 ===

# WireGuard 상태
wg show

# VXLAN 인터페이스 상태
ip -d link show vxlan100

# smcroute 라우팅 테이블
docker compose exec smcroute smcroutectl show routes

# 멀티캐스트 수신 확인 (KT → 서버)
tcpdump -i enxb0386cf0cef5 -n udp dst 233.18.158.159 -c 5

# VXLAN으로 포워딩 확인
tcpdump -i vxlan100 -n udp dst 233.18.158.159 -c 5

# 커널 멀티캐스트 라우팅 테이블
cat /proc/net/ip_mr_cache

# VXLAN 통계
ip -s link show vxlan100


# === OpenWrt 측 ===

# WireGuard 상태
wg show

# VXLAN 인터페이스 상태
ip -d link show vxlan100

# 브릿지 상태
brctl show br-iptv

# br-iptv의 MAC 테이블 (STB가 보이는지)
brctl showmacs br-iptv

# 멀티캐스트 수신 확인
tcpdump -i vxlan100 -n udp dst 233.18.158.159 -c 5

# STB 포트에서 나가는 패킷
tcpdump -i br-iptv -n -c 20

# IGMP 트래픽 모니터
tcpdump -i br-iptv -n igmp -c 10

# 로그 확인
logread | grep vxlan
```

---

## 대안: udpxy Re-injector 방식

VXLAN이 안정적으로 동작하지 않거나 공유기 성능이 부족한 경우의 대안이다.

### 원리

기존 udpxy가 멀티캐스트를 HTTP 유니캐스트로 변환한다. 이를 해외 공유기에서 HTTP로 수신한 뒤, 다시 멀티캐스트로 변환하여 로컬 LAN에 주입하면 STB가 수신할 수 있다.

### 구현 (socat 기반)

```bash
# OpenWrt에서 실행
# 채널별로 udpxy → 멀티캐스트 변환
# 예: focus Movie 올레 (233.18.158.159:5000)

# HTTP로 스트림 수신 → 멀티캐스트로 재전송
socat -u \
  TCP:10.8.0.1:4022/udp/233.18.158.159:5000 \
  UDP-DATAGRAM:233.18.158.159:5000,bind=:5000,ip-multicast-if=br-iptv,ip-multicast-ttl=5
```

### 장단점

| 항목 | VXLAN 방식 | udpxy Re-injector |
|------|-----------|-------------------|
| 설정 복잡도 | 높음 | 중간 |
| STB 호환성 | 높음 (네이티브 L2) | 낮음 (타이밍/프로토콜 이슈) |
| 채널 전환 | 빠름 (IGMP 네이티브) | 느림 (프로세스 재시작 필요) |
| 대역폭 | 효율적 | 비효율적 (HTTP 오버헤드) |
| 공유기 부하 | 중간 | 높음 (채널당 프로세스) |

> **권장**: VXLAN 방식을 먼저 시도하고, 문제 시 udpxy Re-injector를 대안으로 사용한다.

---

## 주의사항

1. **KT IPTV는 233.x.x.x 대역 사용** — 일반적인 239.x.x.x 멀티캐스트 대역이 아니다. 방화벽 규칙, smcroute 설정 모두 233.0.0.0/8 기준으로 작성해야 한다.

2. **개별 채널 IP만 등록** — smcroute에서 /16이나 /8 대역 전체를 IGMP join하면 KT가 멀티캐스트 전달을 중단한다. 반드시 시청할 채널의 개별 IP만 등록한다.

3. **`network_mode: host` 환경에서의 VXLAN** — 모든 컨테이너가 호스트 네트워크를 공유하므로 VXLAN 인터페이스는 호스트에서 직접 생성한다. 컨테이너 내부에서 별도로 생성할 필요 없이, smcroute 컨테이너가 호스트의 vxlan100을 그대로 사용한다.

4. **서버의 메인 인터페이스를 브릿지에 직접 넣지 말 것** — `enxb0386cf0cef5`를 브릿지에 넣으면 서버의 네트워크 연결이 끊긴다. smcroute를 통해 필요한 멀티캐스트 트래픽만 선택적으로 vxlan100에 포워딩해야 한다.

5. **STB DHCP 요구사항** — KT STB는 부팅 시 DHCP로 IP를 받으려 할 수 있다. br-iptv에 dnsmasq 등으로 DHCP 서버를 구성하거나, STB 설정에서 고정 IP를 지정해야 한다. STB가 KT 인증 서버에 접근해야 하는 경우 추가 라우팅이 필요할 수 있다.

6. **시간대/인증 문제** — KT IPTV STB는 KT 인증 서버와 통신해야 채널 목록을 받아올 수 있다. VPN을 통해 인증 트래픽도 한국 서버를 경유하도록 라우팅을 설정해야 한다.

7. **대역폭 고려** — IPTV HD 채널은 약 8~15Mbps, FHD는 15~25Mbps를 소비한다. 해외 인터넷 회선의 업/다운 속도가 충분한지 확인하고, 한국 서버의 업로드 대역폭도 점검한다.
