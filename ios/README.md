# 피팅룸 iOS — 맥 없이 ARKit 실기기 테스트

유료 Apple Developer · 맥 실물 없이, **무료 Apple ID + Windows + Sideloadly** 로 iPhone에 설치한다.

## 한 줄 요약

1. GitHub Actions가 **서명 없는 IPA**를 만든다.  
2. Windows **Sideloadly**가 무료 Apple ID로 서명해 아이폰에 넣는다.  
3. 약 **7일**마다 Sideloadly로 다시 설치한다.

## 0. 사전 준비 (한 번만)

### 아이폰
1. USB로 Windows PC에 연결, 신뢰 허용.
2. **설정 → 개인정보 보호 및 보안 → 개발자 모드** → 켜기 → 재시동.
3. iOS가 최신인지 확인 (Body Tracking은 A12+ / iPhone 16 Pro OK).

### Windows
1. [Sideloadly](https://sideloadly.io/) 설치.
2. iTunes(Microsoft Store 또는 Apple) 설치 — 없으면 Sideloadly가 기기 인식 못 할 수 있음.
3. Apple ID에 **2단계 인증**이 켜져 있으면 [appleid.apple.com](https://appleid.apple.com) → 앱 암호 → **Sideloadly용 앱 암호** 생성.

### GitHub
- 이 저장소가 GitHub에 있고 Actions가 돌아가야 한다.
- **Public** 저장소면 macOS Actions 분이 넉넉하다. Private면 무료 한도가 빨리 닳는다.

## 1. IPA 받기

1. GitHub 저장소 → **Actions** → **Build iOS IPA (unsigned)**.
2. 초록 체크가 끝나면 해당 run → **Artifacts** → `FittingRoom-unsigned-ipa` 다운로드.
3. zip을 풀면 `FittingRoom-unsigned.ipa`가 나온다.

로컬에서 다시 빌드만 돌리려면 Actions 탭에서 **Run workflow**.

## 2. Sideloadly로 설치

1. Sideloadly 실행, 아이폰이 목록에 보이는지 확인.
2. IPA를 창에 끌어다 놓기.
3. Apple ID 입력 (유료 Developer 아님, 일상용 ID).
4. 앱 암호를 쓰는 경우 비밀번호 칸에 **앱 암호** 입력.
5. **Start** → 완료될 때까지 케이블 유지.
6. 아이폰: **설정 → 일반 → VPN 및 기기 관리** → 해당 개발자 앱 **신뢰**.
7. 홈 화면의 **피팅룸(FittingRoom)** 실행.

## 3. 앱에서 할 일 (ARKit 테스트)

1. 카메라 권한 허용.
2. **폰을 세워 두고 후면 카메라 앞**에 전신이 나오게 선다. (Body Tracking은 후면)
3. “바디 추적 중” + fps가 오르면 성공.
4. **움직임 테스트 고정** → 현재 화면이 바디 메시에 붙는지 확인.
5. 팔을 크게 움직여 웹 워프 때보다 손·팔이 덜 붙는지 본다.

## 실패할 때

| 증상 | 조치 |
| --- | --- |
| Sideloadly가 기기 없음 | 케이블·다른 USB 포트·iTunes 재설치, 잠금 해제 |
| 설치 후 열리면 바로 꺼짐 | 개발자 모드 / 신뢰 확인, 7일 만료면 재설치 |
| “신뢰할 수 없는 엔터프라이즈 개발자” | VPN 및 기기 관리에서 신뢰 |
| Actions 빌드 실패 | Artifacts의 `FittingRoom-build-log` 확인 후 재실행 |
| 바디가 안 잡힘 | 조명·전신 프레임·후면 카메라·거리 2–3m |

## 왜 Unity/웹이 아닌가

- ARKit Body Tracking은 네이티브만 가능.
- Unity도 같은 ARKit을 부르며, 지금 목표는 모션 지연을 줄이는 것이라 RealityKit이 본체.
- 웹 MediaPipe는 레거시.

## 제한 (무료 Apple ID)

- 서명 유효 **약 7일**
- 동시에 사이드로드 앱 개수 제한(보통 3개 전후)
- Push / iCloud 등 유료 전용 capability는 쓰지 않음 (이 앱은 ARKit+카메라만)
