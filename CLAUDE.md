# Claude Code 개발 가이드

> 공통 규칙(Agent Delegation, 커밋 정책, Context DB 등)은 글로벌 설정(`~/.claude/CLAUDE.md`)을 따릅니다.
> 글로벌 미설치 시: `curl -fsSL https://raw.githubusercontent.com/leonardo204/dotclaude/main/install.sh | bash`

---

## Slim 정책

이 파일은 **100줄 이하**를 유지한다. 새 지침 추가 시:
1. 매 턴 참조 필요 → 이 파일에 1줄 추가
2. 상세/예시/테이블 → ref-docs/*.md에 작성 후 여기서 참조
3. ref-docs 헤더: `# 제목 — 한 줄 설명` (모델이 첫 줄만 보고 필요 여부 판단)

---

## PROJECT

### 개요

**zerolive-vpn** — KT 회선 한국 서버에 WireGuard VPN 구축 (해외에서 한국 IP 웹서핑 + IPTV 멀티캐스트 시청)

| 항목 | 값 |
|------|-----|
| 기술 스택 | Docker Compose, WireGuard (wg-easy), SMCRoute, udpxy |
| 빌드 방법 | `cp .env.example .env && docker compose up -d` |
| 상태 | 운영 중 |

### 아키텍처

| 컨테이너 | 이미지 | 역할 |
|-----------|--------|------|
| wg-easy | ghcr.io/wg-easy/wg-easy | WireGuard VPN 서버 + Web UI |
| smcroute | 커스텀 (debian:bookworm-slim) | KT IPTV 멀티캐스트 라우팅 |
| udpxy | agrrh/udpxy | 멀티캐스트→HTTP 유니캐스트 변환 (포트 4022) |

- 모든 컨테이너 `network_mode: host`

### 네트워크

| 항목 | 값 |
|------|-----|
| 호스트 인터페이스 | enxb0386cf0cef5 (KT) |
| 공인 IP | 121.161.160.122 |
| VPN 포트 | UDP 29510 |
| VPN 서브넷 | 10.8.0.0/24 |
| Web UI | TCP 51821 |
| udpxy | TCP 4022 |

### 파일 구조

```
docker-compose.yml    - wg-easy + smcroute + udpxy
.env / .env.example   - 환경변수 (WG_HOST, PASSWORD_HASH, NAT규칙)
smcroute/             - 멀티캐스트 라우팅 (Dockerfile, entrypoint.sh, smcroute.conf)
scripts/              - 호스트 방화벽 설정 (init-iptables.sh)
```

### 핵심 교훈 (트러블슈팅)

1. WireGuard는 L3 point-to-point → 멀티캐스트 네이티브 미지원 → udpxy로 HTTP 변환 필요
2. KT IPTV는 **233.x.x.x** 대역 사용 (239.x.x.x 아님)
3. smcroute에서 /16 대역 전체 IGMP join → KT가 멀티캐스트 전달 중단 → **개별 채널 IP만 등록**
4. `network_mode: host` 시 iptables-legacy vs nftables 충돌 → DOCKER-USER 체인에 규칙 추가
5. 컨테이너 내부 인터페이스명(eth0) ≠ 호스트 인터페이스명(enxb0386cf0cef5) 구분 필수

### 상세 문서

- [Context DB](ref-docs/context-db.md) — SQLite 기반 세션/태스크/결정 저장소
- [Context Monitor](ref-docs/context-monitor.md) — HUD + compaction 감지/복구
- [Hooks](ref-docs/hooks.md) — 5개 자동 실행 Hook 상세
- [컨벤션](ref-docs/conventions.md) — 커밋, 주석, 로깅 규칙
- [셋업](ref-docs/setup.md) — 새 환경 초기 설정
- [Agent Delegation](ref-docs/agent-delegation.md) — 에이전트 위임/파이프라인 상세

### 핵심 규칙

- `.env` 파일은 절대 커밋하지 않는다 (비밀번호 해시, 공인 IP 포함)
- 멀티캐스트 채널 추가 시 smcroute.conf에 개별 IP로 등록 (대역 join 금지)
- 모든 컨테이너는 `network_mode: host` — 포트 매핑 대신 호스트 포트 직접 사용

---

*최종 업데이트: 2026-03-31*
