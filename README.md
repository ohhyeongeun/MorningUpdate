# MorningUpdate

[![CI](https://github.com/ohhyeongeun/MorningUpdate/actions/workflows/ci.yml/badge.svg)](https://github.com/ohhyeongeun/MorningUpdate/actions/workflows/ci.yml)

Windows 작업 스케줄러와 함께 사용하는 매일 아침 자동 프로그램 업데이트 PowerShell 모듈(`MorningUpdate`) 및 CLI 도구입니다.

A modular Windows PowerShell 5.1 / 7+ morning auto-updater for `winget`, global `npm`, and CLI tools with externalized JSON config, exponential-backoff retries, structured JSONL logging, Pester v5 tests, and Windows GitHub Actions CI.

## 주요 기능

- **모듈형 아키텍처 (`src/MorningUpdate/MorningUpdate.psm1`)**: 설정 로더, `winget` 파서, 프로세스 보호, 재시도 실행기, 구조화 로거, 만료 로그 정리를 테스트 가능한 함수로 분리
- **외부 설정 분리 (`config.json`)**: 코드 수정 없이 `exclude`, `skipIfRunning`, 추가 CLI 도구(`%ProgramFiles%`, `%USERPROFILE%` 환경변수 자동 확장), 타임아웃, 재시도·로그 보관 기간을 관리
- **지수 백오프 재시도 (`Invoke-CommandWithRetry`)**: 일시적 네트워크·락 오류 발생 시 설정된 횟수(`maxRetries`)만큼 지수 백오프로 자동 재시도
- **구조화 JSONL + 텍스트 이중 로깅**: `logs/update-YYYY-MM-DD_HHmmss.jsonl`(기계 파싱·대시보드 연동용)과 `.log`(사람 가독용) 동시 기록 및 30일 자동 정리
- **실행 중인 앱 보호 (`skipIfRunning`)**: Antigravity, Teams, Windows Terminal, Zoom 등 실행 중인 앱 자동 건너뛰기
- **자동 품질 검증 (CI)**: Windows GitHub Actions에서 `PSScriptAnalyzer` 정적 분석과 `Pester v5` 단위 테스트 자동 실행

## 프로젝트 구조

```text
MorningUpdate/
├── .github/workflows/ci.yml          # Windows PSScriptAnalyzer + Pester v5 CI
├── src/MorningUpdate/
│   ├── MorningUpdate.psd1            # 모듈 매니페스트
│   └── MorningUpdate.psm1            # 핵심 모듈 함수 8종
├── tests/
│   └── MorningUpdate.Tests.ps1       # Pester v5 단위·워크플로 테스트
├── config.json                       # 기본 실행 설정
├── config.example.json               # 설정 템플릿
├── PSScriptAnalyzerSettings.psd1     # 린터 규칙
├── update.ps1                        # 작업 스케줄러용 CLI 진입점
└── SECURITY.md
```

## 사용 방법

### 모의 실행 (Dry Run)

```powershell
powershell -ExecutionPolicy Bypass -File update.ps1 -DryRun
```

### 실제 업데이트 실행

```powershell
powershell -ExecutionPolicy Bypass -File update.ps1
```

### 커스텀 설정 파일 지정

```powershell
powershell -ExecutionPolicy Bypass -File update.ps1 -ConfigPath .\config.local.json
```

## 로컬 테스트 및 정적 점검

```powershell
Invoke-ScriptAnalyzer -Path . -Recurse -Settings ./PSScriptAnalyzerSettings.psd1
Invoke-Pester -Path ./tests -Output Detailed
```

## 라이선스

MIT License — 자세한 내용은 [LICENSE](LICENSE)를 참고하세요.
