#!/usr/bin/env python3
"""인증 메일(supabase/templates/*.html)과 제목(supabase/config.jsonc)에 ko/en/vi 밖의 언어 칸을 더한다.

각 `{{ else if eq $l "vi" }}…{{ else }}` 앞에 아래 표의 언어 칸을 끼운다. 이미 들어 있으면 건너뛴다.
영어 문장을 키로 찾으므로, 영어 문구를 바꾸면 이 표도 같이 고친다.
    python3 tool/email_langs.py
"""
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
LANGS = ['zh', 'ja', 'th', 'id', 'ru', 'es', 'pt', 'tr', 'fr']
NE = '{{ .NewEmail }}'

T = {
    'MoneyBook': ['MoneyBook'] * 9,
    'Sign-in code': ['登录验证码', 'ログインコード', 'รหัสเข้าสู่ระบบ', 'Kode masuk', 'Код для входа', 'Código de inicio de sesión', 'Código de acesso', 'Giriş kodu', 'Code de connexion'],
    'Enter this 6-digit code in the app or on the website. It works for 1 hour.': [
        '请在应用或网站中输入这 6 位验证码。1 小时内有效。',
        'アプリまたはウェブサイトにこの6桁のコードを入力してください。1時間有効です。',
        'ใส่รหัส 6 หลักนี้ในแอปหรือบนเว็บไซต์ ใช้ได้ภายใน 1 ชั่วโมง',
        'Masukkan kode 6 digit ini di aplikasi atau situs web. Berlaku selama 1 jam.',
        'Введите этот 6-значный код в приложении или на сайте. Он действует 1 час.',
        'Introduce este código de 6 dígitos en la app o en el sitio web. Es válido durante 1 hora.',
        'Digite este código de 6 dígitos no app ou no site. Ele vale por 1 hora.',
        'Bu 6 haneli kodu uygulamaya veya web sitesine gir. 1 saat geçerlidir.',
        "Saisissez ce code à 6 chiffres dans l'application ou sur le site. Il est valable 1 heure.",
    ],
    'Sign in': ['登录', 'ログイン', 'เข้าสู่ระบบ', 'Masuk', 'Войти', 'Iniciar sesión', 'Entrar', 'Giriş yap', 'Se connecter'],
    "If you didn't ask for this, you can ignore it.": [
        '如果这不是你本人的请求，可以忽略这封邮件。',
        'お心当たりがない場合は、このメールを無視してください。',
        'ถ้าคุณไม่ได้ขอ ไม่ต้องสนใจอีเมลนี้',
        'Jika Anda tidak memintanya, abaikan email ini.',
        'Если вы этого не запрашивали, просто проигнорируйте письмо.',
        'Si no lo has pedido tú, puedes ignorar este correo.',
        'Se você não pediu isso, pode ignorar este e-mail.',
        'Bunu sen istemediysen bu e-postayı yok sayabilirsin.',
        "Si vous n'êtes pas à l'origine de cette demande, ignorez cet e-mail.",
    ],
    'Confirm email change': ['确认更改邮箱', 'メールアドレス変更の確認', 'ยืนยันการเปลี่ยนอีเมล', 'Konfirmasi perubahan email', 'Подтверждение смены e-mail', 'Confirma el cambio de correo', 'Confirme a troca de e-mail', 'E-posta değişikliğini onayla', "Confirmation du changement d'e-mail"],
    f'To change your sign-in email to {NE}, enter this 6-digit code or tap the button below. It works for 1 hour.': [
        f'要将登录邮箱改为 {NE}，请输入这 6 位验证码或点击下方按钮。1 小时内有效。',
        f'ログイン用メールアドレスを {NE} に変更するには、この6桁のコードを入力するか、下のボタンを押してください。1時間有効です。',
        f'หากต้องการเปลี่ยนอีเมลเข้าสู่ระบบเป็น {NE} ให้ใส่รหัส 6 หลักนี้หรือแตะปุ่มด้านล่าง ใช้ได้ภายใน 1 ชั่วโมง',
        f'Untuk mengganti email masuk menjadi {NE}, masukkan kode 6 digit ini atau ketuk tombol di bawah. Berlaku selama 1 jam.',
        f'Чтобы сменить e-mail для входа на {NE}, введите этот 6-значный код или нажмите кнопку ниже. Код действует 1 час.',
        f'Para cambiar tu correo de inicio de sesión a {NE}, introduce este código de 6 dígitos o pulsa el botón de abajo. Es válido durante 1 hora.',
        f'Para trocar seu e-mail de acesso para {NE}, digite este código de 6 dígitos ou toque no botão abaixo. Ele vale por 1 hora.',
        f'Giriş e-postanı {NE} olarak değiştirmek için bu 6 haneli kodu gir ya da aşağıdaki düğmeye dokun. 1 saat geçerlidir.',
        f'Pour remplacer votre e-mail de connexion par {NE}, saisissez ce code à 6 chiffres ou appuyez sur le bouton ci-dessous. Il est valable 1 heure.',
    ],
    'Confirm': ['确认', '確認する', 'ยืนยัน', 'Konfirmasi', 'Подтвердить', 'Confirmar', 'Confirmar', 'Onayla', 'Confirmer'],
    'Invitation': ['邀请', '招待', 'คำเชิญ', 'Undangan', 'Приглашение', 'Invitación', 'Convite', 'Davet', 'Invitation'],
    "You've been invited to MoneyBook. Tap the button below to finish signing up.": [
        '你收到了 MoneyBook 的邀请。点击下方按钮完成注册。',
        'MoneyBookに招待されました。下のボタンを押して登録を完了してください。',
        'คุณได้รับเชิญให้ใช้ MoneyBook แตะปุ่มด้านล่างเพื่อสมัครให้เสร็จ',
        'Anda diundang ke MoneyBook. Ketuk tombol di bawah untuk menyelesaikan pendaftaran.',
        'Вас пригласили в MoneyBook. Нажмите кнопку ниже, чтобы завершить регистрацию.',
        'Te han invitado a MoneyBook. Pulsa el botón de abajo para terminar de registrarte.',
        'Você foi convidado para o MoneyBook. Toque no botão abaixo para concluir o cadastro.',
        "MoneyBook'a davet edildin. Kaydı tamamlamak için aşağıdaki düğmeye dokun.",
        'Vous êtes invité à rejoindre MoneyBook. Appuyez sur le bouton ci-dessous pour terminer votre inscription.',
    ],
    'Accept invitation': ['接受邀请', '招待を受ける', 'ตอบรับคำเชิญ', 'Terima undangan', 'Принять приглашение', 'Aceptar invitación', 'Aceitar convite', 'Daveti kabul et', "Accepter l'invitation"],
    'Account recovery code': ['账号恢复验证码', 'アカウント復旧コード', 'รหัสกู้คืนบัญชี', 'Kode pemulihan akun', 'Код восстановления аккаунта', 'Código de recuperación de cuenta', 'Código de recuperação da conta', 'Hesap kurtarma kodu', 'Code de récupération du compte'],
    'You asked to recover your account. Enter this 6-digit code in the app or on the website. It works for 1 hour.': [
        '你申请了恢复账号。请在应用或网站中输入这 6 位验证码。1 小时内有效。',
        'アカウントの復旧がリクエストされました。アプリまたはウェブサイトにこの6桁のコードを入力してください。1時間有効です。',
        'คุณขอกู้คืนบัญชี ใส่รหัส 6 หลักนี้ในแอปหรือบนเว็บไซต์ ใช้ได้ภายใน 1 ชั่วโมง',
        'Anda meminta pemulihan akun. Masukkan kode 6 digit ini di aplikasi atau situs web. Berlaku selama 1 jam.',
        'Вы запросили восстановление аккаунта. Введите этот 6-значный код в приложении или на сайте. Он действует 1 час.',
        'Has pedido recuperar tu cuenta. Introduce este código de 6 dígitos en la app o en el sitio web. Es válido durante 1 hora.',
        'Você pediu para recuperar sua conta. Digite este código de 6 dígitos no app ou no site. Ele vale por 1 hora.',
        'Hesabını kurtarmak istedin. Bu 6 haneli kodu uygulamaya veya web sitesine gir. 1 saat geçerlidir.',
        "Vous avez demandé à récupérer votre compte. Saisissez ce code à 6 chiffres dans l'application ou sur le site. Il est valable 1 heure.",
    ],
    'Recover account': ['恢复账号', 'アカウントを復旧', 'กู้คืนบัญชี', 'Pulihkan akun', 'Восстановить аккаунт', 'Recuperar cuenta', 'Recuperar conta', 'Hesabı kurtar', 'Récupérer le compte'],
    'Verification code': ['身份验证码', '本人確認コード', 'รหัสยืนยันตัวตน', 'Kode verifikasi', 'Код подтверждения', 'Código de verificación', 'Código de verificação', 'Doğrulama kodu', 'Code de vérification'],
    'Before an important change we need to check it is you. Enter this 6-digit code.': [
        '进行重要更改前，需要确认是你本人。请输入这 6 位验证码。',
        '重要な変更の前に、ご本人であることを確認します。この6桁のコードを入力してください。',
        'ก่อนการเปลี่ยนแปลงสำคัญ เราต้องยืนยันว่าเป็นคุณ ใส่รหัส 6 หลักนี้',
        'Sebelum perubahan penting, kami perlu memastikan ini memang Anda. Masukkan kode 6 digit ini.',
        'Перед важным изменением нужно убедиться, что это вы. Введите этот 6-значный код.',
        'Antes de un cambio importante tenemos que comprobar que eres tú. Introduce este código de 6 dígitos.',
        'Antes de uma alteração importante, precisamos confirmar que é você. Digite este código de 6 dígitos.',
        'Önemli bir değişiklikten önce bunun sen olduğunu doğrulamamız gerekiyor. Bu 6 haneli kodu gir.',
        "Avant une modification importante, nous devons vérifier qu'il s'agit bien de vous. Saisissez ce code à 6 chiffres.",
    ],
    # 메일 제목(config.jsonc)
    'MoneyBook sign-in code': ['MoneyBook 登录验证码', 'MoneyBook ログインコード', 'รหัสเข้าสู่ระบบ MoneyBook', 'Kode masuk MoneyBook', 'Код для входа в MoneyBook', 'Código de inicio de sesión de MoneyBook', 'Código de acesso do MoneyBook', 'MoneyBook giriş kodu', 'Code de connexion MoneyBook'],
    'Confirm your new MoneyBook email': ['确认 MoneyBook 新邮箱', 'MoneyBookの新しいメールアドレスの確認', 'ยืนยันอีเมลใหม่สำหรับ MoneyBook', 'Konfirmasi email baru MoneyBook', 'Подтвердите новый e-mail для MoneyBook', 'Confirma tu nuevo correo de MoneyBook', 'Confirme seu novo e-mail do MoneyBook', 'Yeni MoneyBook e-postanı onayla', 'Confirmez votre nouvel e-mail MoneyBook'],
    'MoneyBook account recovery code': ['MoneyBook 账号恢复验证码', 'MoneyBook アカウント復旧コード', 'รหัสกู้คืนบัญชี MoneyBook', 'Kode pemulihan akun MoneyBook', 'Код восстановления аккаунта MoneyBook', 'Código de recuperación de cuenta de MoneyBook', 'Código de recuperação da conta MoneyBook', 'MoneyBook hesap kurtarma kodu', 'Code de récupération du compte MoneyBook'],
    "You're invited to MoneyBook": ['你收到了 MoneyBook 的邀请', 'MoneyBookへの招待', 'คุณได้รับเชิญให้ใช้ MoneyBook', 'Anda diundang ke MoneyBook', 'Приглашение в MoneyBook', 'Te han invitado a MoneyBook', 'Você foi convidado para o MoneyBook', "MoneyBook'a davet edildin", 'Invitation à MoneyBook'],
    'MoneyBook verification code': ['MoneyBook 身份验证码', 'MoneyBook 本人確認コード', 'รหัสยืนยันตัวตน MoneyBook', 'Kode verifikasi MoneyBook', 'Код подтверждения MoneyBook', 'Código de verificación de MoneyBook', 'Código de verificação do MoneyBook', 'MoneyBook doğrulama kodu', 'Code de vérification MoneyBook'],
}
for k, v in T.items():
    assert len(v) == len(LANGS), k
    for s in v:
        assert ('{{' in s) == ('{{' in k), (k, s)


def add_branches(text, quote):
    """`{{ else if eq $l "en" }}EN{{ else if eq $l "vi" }}VI{{ else }}` 에 언어 칸을 더한다. quote: 템플릿 안 따옴표(html " / jsonc \\")."""
    q = re.escape(quote)
    pat = re.compile(r'\{\{ else if eq \$l ' + q + r'en' + q + r' \}\}(.*?)\{\{ else if eq \$l ' + q + r'vi' + q + r' \}\}(.*?)\{\{ else \}\}', re.S)

    def repl(m):
        en, vi = m.group(1), m.group(2)
        if '{{ else if eq $l ' + quote + 'zh' + quote in m.group(0):
            return m.group(0)
        inner = re.fullmatch(r'(<p[^>]*>)(.*)(</p>)', en, re.S)
        key = inner.group(2) if inner else en
        if quote != '"':
            key = key.replace('\\"', '"')
        if key not in T:
            raise SystemExit(f'번역 표에 없음: {key!r}')
        out = m.group(0)[:-len('{{ else }}')]
        for lang, s in zip(LANGS, T[key]):
            body = f'{inner.group(1)}{s}{inner.group(3)}' if inner else s
            if quote != '"':
                body = body.replace('"', '\\"')
            out += '{{ else if eq $l ' + quote + lang + quote + ' }}' + body
        return out + '{{ else }}'

    return pat.sub(repl, text)


for f in sorted((ROOT / 'supabase/templates').glob('*.html')):
    s = f.read_text(encoding='utf-8')
    s2 = add_branches(s, '"')
    # <html lang>: 새 언어는 그 언어 코드로
    s2 = s2.replace('{{ else if eq $l "vi" }}vi{{ else }}ko{{ end }}',
                    '{{ else if eq $l "vi" }}vi' + ''.join('{{ else if eq $l "%s" }}%s' % (l, l) for l in LANGS) + '{{ else }}ko{{ end }}')
    if s2 != s:
        f.write_text(s2, encoding='utf-8')
        print('고침', f.name)

cfg = ROOT / 'supabase/config.jsonc'
s = cfg.read_text(encoding='utf-8')
s2 = add_branches(s, '\\"')
if s2 != s:
    cfg.write_text(s2, encoding='utf-8')
    print('고침 config.jsonc')
