# zerolive-vpn

KT 회선 한국 서버에 구축하는 WireGuard VPN. 해외에서 한국 IP로 웹서핑하고, KT IPTV 멀티캐스트 채널을 HTTP 스트림으로 시청할 수 있습니다.

## 주요 기능

- **WireGuard VPN** — wg-easy Web UI로 피어 관리
- **한국 IP 웹서핑** — 모든 트래픽을 한국 서버로 터널링
- **KT IPTV 시청** — 멀티캐스트(233.x.x.x) → HTTP 유니캐스트 변환 후 VPN 너머로 전달

## 구성

| 컨테이너 | 이미지 | 역할 |
|---|---|---|
| wg-easy | `ghcr.io/wg-easy/wg-easy` | WireGuard 서버 + Web UI |
| smcroute | 커스텀 (`debian:bookworm-slim`) | IPTV 멀티캐스트 IGMP join / 라우팅 |
| udpxy | `agrrh/udpxy` | 멀티캐스트 → HTTP 유니캐스트 게이트웨이 |

모든 컨테이너는 `network_mode: host`로 실행됩니다.

## 네트워크

| 항목 | 값 |
|---|---|
| VPN 포트 | UDP `29510` |
| VPN 서브넷 | `10.8.0.0/24` |
| Web UI | TCP `51821` |
| udpxy | TCP `4022` |

## 사전 요구사항

- Docker + Docker Compose
- 공인 IP 또는 DDNS 도메인 (KT 회선 권장)
- 호스트 커널 모듈: `wireguard`, 멀티캐스트 라우팅 지원

## 빠른 시작

```bash
# 1. 환경변수 설정
cp .env.example .env
# .env 편집:
#   - WG_HOST: 공인 IP 또는 도메인
#   - PASSWORD_HASH: 아래 명령으로 생성
#   - WG_POST_UP/DOWN의 eth0를 실제 인터페이스명으로 변경 (`ip route | grep default`)

# 2. Web UI 비밀번호 해시 생성
docker run -it ghcr.io/wg-easy/wg-easy wgpw 'YOUR_PASSWORD'

# 3. 호스트 iptables 초기화 (필요 시)
sudo bash scripts/init-iptables.sh

# 4. 기동
docker compose up -d
```

Web UI: `http://<서버IP>:51821`

## KT IPTV 시청

udpxy가 멀티캐스트를 HTTP로 변환합니다. VPN 연결 후 플레이어에서 다음 URL을 엽니다.

```
http://<VPN서버IP>:4022/udp/<채널멀티캐스트IP>:<포트>
```

예: `http://10.8.0.1:4022/udp/233.18.145.1:5000`

채널 목록은 `smcroute/smcroute.conf`에 개별 IP로 등록되어 있어야 합니다. **대역(/16 등) join은 KT가 트래픽 전달을 중단시키므로 금지합니다.**

## 파일 구조

```
docker-compose.yml      wg-easy + smcroute + udpxy
.env.example            환경변수 템플릿
smcroute/               Dockerfile, entrypoint.sh, smcroute.conf
scripts/init-iptables.sh  호스트 방화벽 초기화
docs/                   IPTV over WireGuard 상세 설계 문서
ref-docs/               Claude Code 개발 가이드 참조 문서
```

## 트러블슈팅 교훈

1. **WireGuard는 L3 point-to-point** — 멀티캐스트 네이티브 미지원. udpxy로 HTTP 변환 필수.
2. **KT IPTV 대역은 233.x.x.x** — 239.x.x.x가 아닙니다.
3. **멀티캐스트는 개별 채널 IP만 등록** — /16 대역 전체 join 시 KT가 전달 중단.
4. **iptables-legacy vs nftables 충돌** — `network_mode: host`에서는 `iptables-nft`로 `DOCKER-USER` 체인에 규칙 추가해야 합니다.
5. **인터페이스명 구분** — 컨테이너 내부(`eth0`) ≠ 호스트(`enxb0386cf0cef5` 등).

## 보안

- `.env` 파일은 절대 커밋하지 마세요 (비밀번호 해시, 공인 IP 포함).
- `.env.example`만 저장소에 포함됩니다.

## 참고 문서

- [docs/iptv-over-wireguard.md](docs/iptv-over-wireguard.md) — KT IPTV over WireGuard 구현 상세
- [CLAUDE.md](CLAUDE.md) — 개발 가이드 (Claude Code 사용 시)
