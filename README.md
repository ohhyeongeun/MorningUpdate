# MorningUpdate

Windows 작업 스케줄러와 함께 사용하는 매일 아침 자동 프로그램 업데이트 PowerShell 스크립트입니다.

## 주요 기능

- **winget 패키지 자동 업그레이드**: 설치된 winget 패키지를 조용히(`--silent`) 최신화
- **실행 중인 앱 보호 (`$SkipIfRunning`)**: 작업 중 강제 종료될 수 있는 앱(Antigravity, Teams, Windows Terminal, Zoom 등)은 실행 중일 때 자동 건너뛰기
- **제외 목록 지원 (`$Exclude`)**: 자동 업데이트에서 제외할 winget ID 지정 가능
- **npm 전역 패키지 & Claude Code 업데이트**: `npm update -g` 및 `claude update` 자동 실행
- **로그 자동 기록 및 정리**: `logs/update-YYYY-MM-DD_HHmmss.log`에 실행 로그를 남기고 30일 지난 로그는 자동 삭제

## 사용 방법

### 모의 실행 (Dry Run)

실제 변경 없이 업데이트 대상만 확인합니다.

```powershell
powershell -ExecutionPolicy Bypass -File update.ps1 -DryRun
```

### 실제 업데이트 실행

```powershell
powershell -ExecutionPolicy Bypass -File update.ps1
```

### 커스터마이징

`update.ps1` 상단의 `$Exclude` 배열과 `$SkipIfRunning` 해시테이블에 원하는 winget ID와 프로세스 이름을 추가/수정할 수 있습니다.

## 라이선스

MIT License — 자세한 내용은 [LICENSE](LICENSE)를 참고하세요.
