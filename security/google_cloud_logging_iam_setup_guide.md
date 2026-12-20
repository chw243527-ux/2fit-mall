# NEXTR Google Cloud Logging IAM 설정 가이드

NEXTR의 Toss 결제 승인 실패와 Firebase Functions 오류 로그를 조회하려면, Google Cloud 프로젝트 `fit-mall`에서 로그를 조회하는 주체에 Cloud Logging 읽기 권한을 부여해야 합니다. 현재 확인된 오류는 HTTP 403 `Permission denied`이며, 로그가 없다는 뜻이 아니라 조회 주체의 IAM 권한이 부족하다는 뜻입니다.

이 문서는 Google Cloud Console에서 설정하는 방법과 `gcloud` 명령으로 설정하는 방법을 함께 설명합니다.

## 1. 먼저 확인할 값

권한을 부여하기 전에 다음 세 값을 확정합니다.

| 항목 | NEXTR 기준값 또는 확인 방법 |
| --- | --- |
| Google Cloud 프로젝트 ID | `fit-mall` |
| 권한을 받을 주체 | Google Cloud Logging MCP 커넥터가 사용하는 Google 계정 또는 서비스 계정 |
| 조회 범위 | 기본 로그 조회는 프로젝트 전체, 최소 범위 운영은 결제 관련 Log View |

가장 중요한 값은 **권한을 받을 주체의 이메일 주소**입니다. MCP가 OAuth 사용자 인증을 사용하는 경우에는 해당 Google 계정에 권한을 부여합니다. MCP가 서비스 계정 인증을 사용하는 경우에는 `...iam.gserviceaccount.com` 형식의 서비스 계정에 권한을 부여합니다. 이 주소를 추측해서 등록하면 안 됩니다.

## 2. 권장 권한 구성

### 기본 구성: `roles/logging.viewer`

Toss 승인 실패와 Firebase Functions 오류를 `_Required` 및 `_Default` 로그 버킷에서 조회하는 목적이라면 다음 역할을 프로젝트 `fit-mall`에 부여합니다.

```text
roles/logging.viewer
```

이 역할은 로그 조회용 역할입니다. 로그 삭제, 로그 sink 수정, 결제 함수 수정, IAM 변경 권한은 포함하지 않습니다.

`roles/logging.viewer`는 기본 로그 조회에 적합하지만 Data Access 감사 로그까지 보여 주지는 않습니다. 또한 사용자 정의 로그 버킷이나 특정 Log View를 별도로 제한해 둔 경우에는 추가 권한이 필요할 수 있습니다.

### Data Access 감사 로그까지 필요한 경우

Data Access 로그를 조회해야 할 때만 다음 역할을 검토합니다.

```text
roles/logging.privateLogViewer
```

이 역할은 민감한 감사 로그를 포함할 수 있으므로, 일반적인 결제 오류 확인에는 먼저 부여하지 않습니다. 운영 담당자 또는 보안 담당자에게 짧은 기간 동안만 부여하는 방식이 적합합니다.

### 사용자 정의 Log View만 허용하는 경우

프로젝트 전체 로그가 아니라 결제 관련 Log View 하나만 노출하려면 다음 방식이 좋습니다.

1. 결제 관련 로그만 포함하는 Log View를 만든다.
2. 해당 View에 `roles/logging.viewAccessor`를 부여한다.
3. 프로젝트 전체에 `roles/logging.viewer`를 부여하지 않는다.

이 구성은 프로젝트 수준의 기본 로그 조회 권한보다 범위가 좁습니다. 다만 MCP가 해당 View를 통해 로그를 검색할 수 있는지 별도로 검증해야 합니다.

## 3. Google Cloud Console에서 설정

프로젝트 관리자 또는 IAM 권한을 가진 담당자가 다음 순서로 진행합니다.

1. [Google Cloud Console](https://console.cloud.google.com/)에 로그인합니다.
2. 프로젝트 선택기에서 `fit-mall`을 선택합니다.
3. **IAM 및 관리자 → IAM**으로 이동합니다.
4. **액세스 권한 부여**를 선택합니다.
5. **새 주 구성원**에 MCP가 사용하는 Google 계정 또는 서비스 계정 이메일을 입력합니다.
6. 역할에서 **Logging → Logs Viewer**를 선택합니다.
7. 저장합니다.
8. MCP 커넥터의 인증을 새로 고치거나 다시 연결합니다.
9. 로그 조회를 다시 시도합니다.

권한이 반영되는 데 시간이 걸릴 수 있습니다. 저장 직후 403이 계속되면 MCP 인증 세션을 갱신한 뒤 다시 시도합니다.

### Console에서 확인할 항목

IAM 화면에서 다음을 확인합니다.

- 프로젝트가 `fit-mall`인지 확인합니다.
- 구성원 이메일이 MCP 인증 주체와 정확히 일치하는지 확인합니다.
- 역할이 `Logs Viewer`인지 확인합니다.
- 조직 정책이나 IAM 조건이 이 권한을 제한하지 않는지 확인합니다.
- 로그가 다른 프로젝트에 저장되고 있지 않은지 확인합니다.

Firebase 프로젝트 ID와 Google Cloud 프로젝트 ID가 다를 수 있습니다. Firebase Console의 프로젝트 설정에서 확인한 프로젝트 ID와 Cloud Logging에서 조회할 프로젝트 ID를 비교해야 합니다.

## 4. `gcloud` 명령으로 설정

### 4.1 현재 로그인 계정 확인

```bash
gcloud auth list
gcloud config get-value project
```

필요하면 프로젝트를 지정합니다.

```bash
gcloud config set project fit-mall
```

### 4.2 사용자 계정에 Logs Viewer 부여

`MCP_USER_EMAIL`을 실제 OAuth 사용자 이메일로 바꿉니다.

```bash
gcloud projects add-iam-policy-binding fit-mall \
  --member="user:MCP_USER_EMAIL" \
  --role="roles/logging.viewer"
```

예시 형식은 다음과 같습니다.

```bash
gcloud projects add-iam-policy-binding fit-mall \
  --member="user:operator@example.com" \
  --role="roles/logging.viewer"
```

### 4.3 서비스 계정에 Logs Viewer 부여

`MCP_SERVICE_ACCOUNT`를 실제 MCP 서비스 계정 이메일로 바꿉니다.

```bash
gcloud projects add-iam-policy-binding fit-mall \
  --member="serviceAccount:MCP_SERVICE_ACCOUNT" \
  --role="roles/logging.viewer"
```

예시 형식은 다음과 같습니다.

```bash
gcloud projects add-iam-policy-binding fit-mall \
  --member="serviceAccount:nextr-logging-reader@fit-mall.iam.gserviceaccount.com" \
  --role="roles/logging.viewer"
```

서비스 계정 키 파일을 새로 만들 필요는 없습니다. 기존 OAuth 또는 Workload Identity 인증 방식을 그대로 사용하고, 해당 인증 주체에 역할만 부여합니다.

### 4.4 권한 부여 결과 확인

```bash
gcloud projects get-iam-policy fit-mall \
  --flatten="bindings[].members" \
  --filter="bindings.role:roles/logging.viewer" \
  --format="table(bindings.role, bindings.members)"
```

특정 주체가 포함되어 있는지 확인합니다.

```bash
gcloud projects get-iam-policy fit-mall \
  --flatten="bindings[].members" \
  --filter="bindings.members:MCP_USER_EMAIL" \
  --format="table(bindings.role, bindings.members)"
```

## 5. 최소 권한을 더 좁히는 방법

운영 결제 오류만 조회하고 싶다면 프로젝트 전체에 `roles/logging.viewer`를 계속 부여하는 대신 Log View를 사용하는 구성을 검토할 수 있습니다.

### 권장 운영 구조

1. 결제 관련 로그만 포함하는 Log View를 만든다.
2. 해당 View의 IAM 정책에 MCP 주체를 등록한다.
3. `roles/logging.viewAccessor`를 부여한다.
4. MCP에서 해당 View를 대상으로 검색한다.
5. 기본 프로젝트 로그에 대한 광범위한 조회 권한을 제거한다.

Log View 조건 예시는 실제 로그 구조를 확인한 뒤 정해야 합니다. Firebase Functions 로그의 `resource.type`, 함수 이름, `severity`, Toss 관련 필드가 환경마다 다를 수 있으므로 먼저 Logs Explorer에서 실제 필드명을 확인합니다.

처음 권한을 복구할 때는 `roles/logging.viewer`로 연결을 정상화하고, MCP 조회가 확인된 뒤 Log View 기반으로 축소하는 순서가 안전합니다.

## 6. 권한 검증 절차

### 6.1 CLI에서 로그 조회

권한을 부여받은 계정으로 다음 명령을 실행합니다.

```bash
gcloud logging read \
  'resource.type="cloud_function"' \
  --project=fit-mall \
  --limit=20 \
  --order=desc \
  --format="table(timestamp,severity,resource.labels.function_name,textPayload)"
```

2세대 Firebase Functions가 Cloud Run 리소스로 표시되는 경우에는 다음 필터도 확인합니다.

```bash
gcloud logging read \
  'resource.type="cloud_run_revision"' \
  --project=fit-mall \
  --limit=20 \
  --order=desc \
  --format="table(timestamp,severity,resource.labels.service_name,textPayload)"
```

최근 24시간의 오류만 확인하려면 다음처럼 시간 조건을 추가합니다.

```bash
gcloud logging read \
  'severity>=ERROR AND timestamp>="2026-12-10T00:00:00Z"' \
  --project=fit-mall \
  --limit=100 \
  --order=desc
```

Toss 승인 오류를 검색할 때는 민감한 카드번호, 인증값, 결제 키를 검색어나 출력 결과에 포함하지 않습니다. 함수명, HTTP 상태 코드, 오류 코드, trace ID처럼 운영에 필요한 비민감 필드만 사용합니다.

### 6.2 Cloud Console에서 확인

1. [Logs Explorer](https://console.cloud.google.com/logs/query?project=fit-mall)를 엽니다.
2. 프로젝트가 `fit-mall`인지 확인합니다.
3. 다음과 같이 오류 필터를 입력합니다.

```text
severity >= ERROR
```

4. Firebase Functions 또는 Cloud Run 리소스 유형을 선택합니다.
5. 결제 승인 함수와 관련된 시간 범위를 지정합니다.
6. 오류가 표시되면 IAM 복구가 완료된 것입니다.

403이 계속되면 다음을 확인합니다.

- MCP가 실제로 사용하는 계정과 권한을 받은 계정이 같은지 확인합니다.
- 로그가 다른 프로젝트에 있는지 확인합니다.
- 사용자 정의 Log View에 접근하는 경우 `roles/logging.viewAccessor`가 있는지 확인합니다.
- Data Access 로그를 읽으려는 경우 `roles/logging.privateLogViewer`가 필요한지 확인합니다.
- 조직 정책이나 IAM 조건이 접근을 제한하는지 확인합니다.
- OAuth 세션 또는 MCP 연결을 갱신합니다.

## 7. IAM 권한을 부여할 수 없는 경우

`gcloud projects add-iam-policy-binding` 실행 자체가 거부되면 현재 로그인한 계정에 IAM 정책 변경 권한이 없는 상태입니다. 이 경우 다음 권한을 가진 프로젝트 관리자에게 요청해야 합니다.

- `resourcemanager.projects.setIamPolicy`

프로젝트 소유자에게 다음 정보를 전달합니다.

```text
프로젝트: fit-mall
대상 주체: <MCP가 사용하는 정확한 Google 계정 또는 서비스 계정 이메일>
요청 역할: roles/logging.viewer
목적: Toss 결제 승인 실패 및 Firebase Functions 오류 로그 조회
범위: 프로젝트 fit-mall
추가 요청: Data Access 로그 권한은 기본 요청에 포함하지 않음
```

권한 변경은 프로젝트 전체의 IAM 정책에 영향을 주므로, 주체 이메일을 확인한 뒤 요청합니다.

## 8. 권한 회수

점검이 끝난 임시 권한은 회수합니다.

```bash
gcloud projects remove-iam-policy-binding fit-mall \
  --member="user:MCP_USER_EMAIL" \
  --role="roles/logging.viewer"
```

서비스 계정에 부여한 경우에는 구성원 유형을 바꿉니다.

```bash
gcloud projects remove-iam-policy-binding fit-mall \
  --member="serviceAccount:MCP_SERVICE_ACCOUNT" \
  --role="roles/logging.viewer"
```

권한 회수 후 MCP의 로그 조회가 실패하는지 확인하면 회수 대상이 정확했는지 검증할 수 있습니다. 운영 모니터링을 계속해야 한다면 프로젝트 전체 권한을 회수하기 전에 제한된 Log View 기반으로 전환합니다.

## 9. NEXTR 운영 적용 체크리스트

- [ ] Firebase 프로젝트 ID와 Google Cloud 프로젝트 ID가 `fit-mall`로 일치하는지 확인
- [ ] MCP가 사용하는 OAuth 사용자 또는 서비스 계정 이메일 확인
- [ ] `roles/logging.viewer`를 해당 주체에 프로젝트 `fit-mall` 범위로 부여
- [ ] Cloud Console Logs Explorer에서 Firebase Functions 오류 조회 확인
- [ ] `gcloud logging read`로 동일한 프로젝트의 로그 조회 확인
- [ ] Toss 승인 실패 검색 시 카드번호와 인증 정보가 출력되지 않는지 확인
- [ ] Data Access 로그가 필요한 경우에만 `roles/logging.privateLogViewer` 검토
- [ ] 장기 운영 시 결제 전용 Log View와 `roles/logging.viewAccessor`로 권한 축소 검토
- [ ] 임시 권한은 점검 종료 후 회수
- [ ] 실제 로그를 확인하기 전까지 결제 오류가 없다고 판단하지 않음

## 공식 문서

- [Cloud Logging roles and permissions](https://docs.cloud.google.com/iam/docs/roles-permissions/logging)
- [Cloud Logging access control](https://docs.cloud.google.com/logging/docs/access-control)
- [gcloud projects add-iam-policy-binding](https://docs.cloud.google.com/sdk/gcloud/reference/projects/add-iam-policy-binding)
