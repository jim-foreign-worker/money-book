#!/usr/bin/env python3
"""Apple 로그인(Sign in with Apple) 클라이언트 시크릿을 만든다.

Supabase 의 Apple 로그인은 .p8 키로 서명한 JWT 를 "secret" 으로 쓴다. Apple 규칙상 최대 6개월만 유효해서
만료 전에 다시 만들어 넣어야 한다(docs/SERVER_SETUP.md 의 갱신일 참고).

    python3 tool/apple_client_secret.py ~/안전한곳/AuthKey_K27H7M3UH5.p8

- 결과(JWT)는 표준 출력에만 쓴다. 만료일은 표준 오류로 알린다.
- .p8 파일과 결과는 비밀값이다: 저장소·채팅·로그에 남기지 않는다.
- 파이썬 기본 모듈과 openssl 만 쓴다(추가 설치 없음).
"""
import base64
import json
import subprocess
import os
import sys
import time
from datetime import datetime, timezone

TEAM_ID = 'BDKHSJ35T5'
KEY_ID = 'K27H7M3UH5'
SERVICES_ID = 'com.moneybookplus.app.signin'
LIFETIME = 180 * 24 * 3600  # Apple 한도는 15777000초(약 6개월). 여유를 두고 180일.


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b'=').decode()


def der_to_raw(der: bytes) -> bytes:
    """openssl 이 주는 DER ECDSA 서명(SEQUENCE{r, s})을 JWT 용 r||s(각 32바이트)로 바꾼다."""
    # assert 는 python -O 에서 빠지므로 쓰지 않는다: 틀린 서명으로 만든 시크릿은 서버에서야 실패한다.
    if len(der) < 8 or der[0] != 0x30:
        sys.exit('ECDSA 서명 형식이 아닙니다(.p8 키 파일이 맞는지 확인하세요)')
    i = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7F)
    parts = []
    for _ in range(2):
        if i + 1 >= len(der) or der[i] != 0x02:
            sys.exit('ECDSA 서명 형식이 아닙니다(.p8 키 파일이 맞는지 확인하세요)')
        n = der[i + 1]
        parts.append(int.from_bytes(der[i + 2:i + 2 + n], 'big').to_bytes(32, 'big'))
        i += 2 + n
    return b''.join(parts)


def main() -> None:
    if len(sys.argv) != 2:
        sys.exit('사용법: python3 tool/apple_client_secret.py <AuthKey_….p8 경로>')
    # 터미널에 파일을 끌어다 놓으면 '…' 따옴표나 ~ 가 붙어 들어온다.
    key_path = os.path.expanduser(sys.argv[1].strip().strip('\'"'))
    now = int(time.time())
    header = {'alg': 'ES256', 'kid': KEY_ID, 'typ': 'JWT'}
    claims = {'iss': TEAM_ID, 'iat': now, 'exp': now + LIFETIME, 'aud': 'https://appleid.apple.com', 'sub': SERVICES_ID}
    signing_input = f"{b64url(json.dumps(header, separators=(',', ':')).encode())}.{b64url(json.dumps(claims, separators=(',', ':')).encode())}"
    der = subprocess.run(['openssl', 'dgst', '-sha256', '-sign', key_path], input=signing_input.encode(),
                         capture_output=True, check=True).stdout
    print(f'{signing_input}.{b64url(der_to_raw(der))}')
    expires = datetime.fromtimestamp(now + LIFETIME, timezone.utc).strftime('%Y-%m-%d')
    print(f'만료: {expires} (그 전에 다시 만들어 넣으세요)', file=sys.stderr)


if __name__ == '__main__':
    main()
