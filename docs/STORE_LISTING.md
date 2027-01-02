# 스토어 등록 문구 초안 (App Store · Google Play)

홈페이지(website/src/strings.json)와 같은 말을 쓴다. 홈페이지 문구를 고치면 여기도 맞춘다.
글자 수 제한은 아래 각 칸에 적었다(`tool` 없이 python 으로 셌다. 고친 뒤 다시 셀 것).

> 첫 출시에는 유료 구독(머니북 Plus)이 없다. 구독을 넣는 버전에서 "무료/유료" 문장과 개인정보 답변(구매 내역)을 고친다.

---

## 1. 이름·부제

| 칸 | 제한 | ko | en | vi |
|---|---|---|---|---|
| 앱 이름 (App Store·Play 공통) | 30자 | 머니북 플러스 - 똑똑한 가계부 | MoneyBook Plus - Smart Budget | MoneyBook Plus - Sổ thu chi |
| 부제 (App Store) | 30자 | 한 줄 입력, 카드 문자로 쉬운 기록 | Family & couple expense log | Nhập 1 dòng, dán tin nhắn thẻ |
| 간단한 설명 (Play) | 80자 | 부부·가족이 함께 쓰는 똑똑한 가계부. "커피 4,000원" 한 줄이면 끝, 카드 문자도 한 번에. | Budget app for couples & families. Type "Coffee 4.50" and done. Scan receipts. | Sổ thu chi cho vợ chồng, gia đình. Gõ "Cà phê 30.000đ" là xong, dán tin nhắn NH. |

- 2026-12-14: 한국어 이름을 "머니북 플러스 - 똑똑한 가계부"로 정하고 App Store Connect 운영 앱을 이 이름으로 만들었다. 부제·간단한 설명·홍보 문구·키워드·설명 첫 세 줄도 ASO 기준(부부·가족·공유 키워드, 이름과 부제 단어는 키워드에서 뺌)으로 바꿨다. 같은 날 나머지 11개 언어의 이름·부제·간단한 설명도 맞췄다(이름은 "MoneyBook Plus + 그 나라 가계부 검색어", 부제·간단한 설명은 부부·가족 공유와 한 줄 입력). 카드 문자는 한국·베트남 형식만 읽으므로 ko·vi 에만 넣었다. 홍보 문구·키워드·설명 본문은 언어별로 예전 안 그대로이니 출시 전에 원어민 검수 때 같이 본다.

## 2. 홍보 문구 (App Store, 170자, 심사 없이 바꿀 수 있음)

- ko: 내 돈은 나답게, 우리 돈은 함께. 혼자 쓰는 가계부로 시작해 필요할 때 가족을 초대하세요. 한 줄 입력과 카드 문자 붙여넣기로 기록은 1초. 가계부 내용은 광고에 쓰지 않습니다.
- en: Your money, your way. Shared money, together. Start with a budget that's just yours, and invite family, kids or friends when you need to. Your records never feed ads.
- vi: Tiền riêng theo ý mình, tiền chung cùng nhau. Bắt đầu với sổ của riêng bạn, mời gia đình, con cái hay bạn bè khi cần. Không dùng dữ liệu của bạn cho quảng cáo.

## 3. 키워드 (App Store, 100자, 쉼표로, 띄어쓰기 없이, 앱 이름에 든 단어는 빼도 됨)

- ko: 부부,가족,공유,커플,신혼,용돈기입장,자녀,지출,예산,영수증,환율,여행경비,어플,금전출납부,엑셀,저축,고정지출
- en: budget,expense,tracker,family,kids,allowance,shared,receipt,currency,travel,money,spending,couple
- vi: chi tiêu,ngân sách,tiền tiêu vặt,gia đình,con cái,hóa đơn,tỷ giá,du lịch,quản lý tiền,sổ thu chi

## 4. 설명 (4000자)

### ko

부부·가족이 함께 쓰는 가계부, 머니북 플러스.
"커피 4,000원" 한 줄이면 기록 끝. 카드·은행 문자는 여러 건을 한 번에 붙여 넣으세요.
내 개인 계좌는 나만, 우리 집 가계부는 함께. 2027년 6월까지 모든 기능 무료.

머니북은 혼자 쓰는 내 가계부로 시작합니다. 필요할 때 가족·연인·자녀를 초대해 함께 쓰는 가계부를 따로 만들고, 내 개인 계좌는 나만 볼 수 있게 둡니다. 한 사람이 여러 가계부를 오가며 씁니다.

■ 혼자서도, 함께라도
· 자녀와 함께: 아이가 직접 용돈을 기록하고, 부모는 아이의 소비 습관을 함께 봅니다. 아이 화면에는 부모가 볼 수 있다는 사실이 항상 표시됩니다.
· 가족과 함께: 부부가 각자 쓴 카드와 현금이 한 가계부에 모입니다.
· 여행 통장: 여행 경비를 같이 기록하고, 여러 나라 돈도 그날 환율로 합칩니다.

■ 기록은 빠르게, 정리는 저절로
· 한 줄로 입력: "커피 4,000원"처럼 적기만 하면 금액과 내용이 채워집니다.
· 카드·은행 문자 붙여넣기: 승인·취소·입출금 문자를 여러 건 한꺼번에 붙여 넣으면 계좌를 찾아 기록하고 중복은 뺍니다.
· 영수증 사진: 날짜·금액·가게를 읽어 채웁니다. 글자는 기기 안에서 읽습니다.
· 여러 통화: 원화·달러·동 등 계좌마다 통화를 두고, 통계는 거래한 날의 환율로 합칩니다.
· 예산과 통계: 분류별 예산을 넘으면 알려 주고, 월간·연간 리포트로 어디에 썼는지 보여 줍니다.
· 고정 지출: 보험료·월세·용돈처럼 매달 나가는 돈은 한 번만 등록하세요.
· 사진 첨부: 거래마다 사진을 10장까지 남깁니다.
· 엑셀로 옮기기: 쓰던 가계부를 엑셀·CSV로 가져오고, 언제든 내보냅니다.

■ 우리 집 돈 이야기는 우리끼리
· 맞춤 광고 없음. 가계부 내용을 광고에 쓰지 않고, 자녀 화면에는 광고가 없습니다.
· 가계부는 초대한 사람만 봅니다. 개인 계좌는 가족에게도 숨길 수 있습니다.
· 로그인 없이 이 기기에서만 쓸 수도 있습니다.

■ 어디서나 같은 가계부
한 계정으로 휴대폰과 태블릿에서 같은 가계부를 씁니다. 가족이 적은 내역도 바로 함께 보입니다.

한국어·영어·베트남어·중국어(간체)·일본어·태국어·인도네시아어·러시아어·스페인어·포르투갈어·튀르키예어·프랑스어를 지원하며, 카드·은행 문자는 한국과 베트남 형식만 읽습니다.

개인정보 처리방침: https://studio417.com/ko/moneybook/privacy/
이용약관: https://studio417.com/ko/terms/

### en

Your money, your way. Shared money, together.

MoneyBook starts as a budget that is just yours. When you need to, invite family, a partner or your kids into a separate shared budget — and keep your personal accounts for your eyes only. One person can switch between several budgets.

■ On your own, or together
· With your kids: kids record their own allowance, and parents see their spending habits too. The child's screen always shows that parents can see it.
· With your family: both partners' cards and cash add up in one budget.
· Trip money: log trip expenses together, and money in different currencies is added up at that day's rate.

■ Fast to record, organized for you
· One-line entry: type "coffee 4,000" and the amount and note are filled in.
· Paste card and bank texts: paste many approval, cancellation or transfer texts at once — accounts are matched and duplicates are skipped.
· Scan receipts: the date, total and store are filled in. Text is read on your device.
· Many currencies: give each account its own currency, and totals use the rate of the day you spent.
· Budgets and reports: get a warning when a category goes over budget, and see where it went in monthly and yearly reports.
· Recurring bills: set up monthly money like insurance, rent or allowance once.
· Photos: keep up to 10 photos per entry.
· Excel in and out: bring your old records in from Excel or CSV, and export any time.

■ Your money stays between you
· No personalized ads. Your records are never used for ads, and kids' screens show none.
· Only people you invite can see a budget. Personal accounts can be hidden even from family.
· You can also use it on this device only, without signing in.

■ The same budget everywhere
One account, the same budget on your phone and tablet. What your family adds shows up for everyone right away.

Available in Korean, English, Vietnamese, Simplified Chinese, Japanese, Thai, Indonesian, Russian, Spanish, Portuguese, Turkish and French. Card and bank texts are read only in Korean and Vietnamese formats.

Privacy policy: https://studio417.com/moneybook/privacy/
Terms: https://studio417.com/terms/

### vi

Tiền riêng theo ý mình, tiền chung cùng nhau.

MoneyBook bắt đầu với sổ chi tiêu của riêng bạn. Khi cần, hãy mời gia đình, người thương hay con cái vào một sổ chung riêng — còn tài khoản cá nhân thì chỉ mình bạn xem. Một người có thể dùng nhiều sổ.

■ Một mình hay cùng nhau
· Cùng con cái: con tự ghi tiền tiêu vặt, bố mẹ cùng xem thói quen chi tiêu của con. Màn hình của con luôn cho biết bố mẹ có thể xem.
· Cùng gia đình: thẻ và tiền mặt của cả hai vợ chồng gộp vào một sổ.
· Quỹ du lịch: cùng ghi chi phí chuyến đi, tiền nhiều nước được cộng theo tỷ giá đúng ngày.

■ Ghi nhanh, tự sắp xếp
· Nhập một dòng: chỉ cần gõ "cà phê 50.000đ", số tiền và nội dung được điền sẵn.
· Dán tin nhắn thẻ, ngân hàng: dán nhiều tin nhắn giao dịch cùng lúc — tự tìm tài khoản và bỏ trùng.
· Chụp hóa đơn: tự điền ngày, số tiền, cửa hàng. Chữ được đọc ngay trên máy.
· Nhiều loại tiền: mỗi tài khoản một loại tiền, thống kê theo tỷ giá ngày giao dịch.
· Ngân sách và thống kê: báo khi vượt ngân sách theo danh mục, báo cáo tháng và năm.
· Chi phí cố định: bảo hiểm, tiền nhà, tiền tiêu vặt — chỉ cần đăng ký một lần.
· Đính kèm ảnh: lưu đến 10 ảnh mỗi giao dịch.
· Nhập, xuất Excel: nhập sổ cũ từ Excel, CSV và xuất bất cứ lúc nào.

■ Chuyện tiền nhà mình, chỉ nhà mình biết
· Không quảng cáo cá nhân hóa. Không dùng dữ liệu của bạn cho quảng cáo, màn hình của trẻ không có quảng cáo.
· Chỉ người được mời mới xem được sổ. Tài khoản cá nhân có thể ẩn cả với gia đình.
· Có thể dùng chỉ trên máy này mà không cần đăng nhập.

■ Cùng một sổ ở mọi nơi
Một tài khoản, cùng một sổ trên điện thoại và máy tính bảng. Khoản gia đình ghi cũng hiện ngay cho mọi người.

Hỗ trợ tiếng Hàn, Anh, Việt, Trung giản thể, Nhật, Thái, Indonesia, Nga, Tây Ban Nha, Bồ Đào Nha, Thổ Nhĩ Kỳ và Pháp. Chỉ đọc được tin nhắn thẻ, ngân hàng định dạng Hàn Quốc và Việt Nam.

Chính sách quyền riêng tư: https://studio417.com/moneybook/privacy/
Điều khoản: https://studio417.com/terms/


## 4-1. 중국어(간체)·일본어·태국어 (2026-12-12 추가)

> 번역은 Claude 초안이다. 출시 전에 원어민 검토를 받는다. 약관·방침 주소는 아직 영어판(/en/)이다.
> 글자 수는 python len() 으로 셌다. 위 1~4와 같은 순서.

### 중국어(간체) (zh)

字数用 python len() 统计。

#### 1. App 名称（App Store·Google Play，≤30） — 21 字

MoneyBook Plus - 智能记账

#### 2. 副标题（App Store，≤30） — 14 字

夫妻家庭共享账本，一句话记账

#### 3. 简短说明（Google Play，≤80） — 38 字

夫妻、家人一起用的智能记账本。输入“咖啡 25元”即可记账，还能拍小票识别。

#### 4. 推广文本（App Store，≤170） — 59 字

我的钱，我做主；我们的钱，一起管。先从只属于你的账本开始，需要时再邀请家人、孩子或朋友。账本内容绝不用于广告。

#### 5. 关键词（App Store，≤100，逗号分隔、无空格、不含名称中的词） — 54 字

账本,零花钱,孩子,夫妻,情侣,共享,支出,收支,预算,小票,短信,汇率,旅行,资产,理财,存钱,省钱,开销,信用卡,Excel

#### 6. 完整说明（≤4000）— 848 字

自己的钱，按自己的方式；大家的钱，一起管。

MoneyBook 从只属于你的账本开始。需要时，邀请家人、伴侣或孩子另建一个共用账本，你的个人账户依然只有你能看到。一个人可以在多个账本之间切换。

■ 一个人也行，一起也行
· 和孩子一起：孩子自己记零花钱，父母一起看孩子的消费习惯。孩子的界面上会一直显示父母可以查看。
· 和家人一起：夫妻各自刷的卡、花的现金都汇总到一个账本里。
· 旅行账本：一起记录旅行花费，不同国家的货币也按当天汇率合计。

■ 记账快，整理自动
· 一行就能记：输入“咖啡 25元”，金额和内容自动填好。
· 粘贴刷卡和银行短信：把多条消费、撤销、收支短信一次粘贴进来，自动匹配账户记账，并去掉重复。（支持韩国和越南银行卡·银行短信格式）
· 拍小票记账：自动识别日期、金额和商家。文字识别在设备上完成。
· 多币种：每个账户可设不同币种，统计时按交易当天的汇率合计。
· 预算与统计：分类预算超出时提醒你，月度、年度报表让你看清钱花在哪儿。
· 固定收支：保险费、房租、零花钱这类每月固定的钱，只需设置一次。
· 添加照片：每笔交易最多保存 10 张照片。
· 用 Excel 导入导出：以前的账本可以用 Excel、CSV 导入，也能随时导出。

■ 家里的钱，只在家里说
· 不使用个性化广告。账本内容不会用于广告，孩子的界面没有广告。
· 只有你邀请的人才能看到账本。个人账户甚至可以对家人隐藏。
· 也可以不登录，只在这台设备上使用。

■ 随时随地，同一个账本
一个账号，手机和平板上都是同一个账本。家人记下的账目也会马上同步给大家。

支持简体中文、韩语、英语、越南语、日语、泰语、印尼语、俄语、西班牙语、葡萄牙语、土耳其语和法语。银行卡和银行短信仅识别韩国和越南的格式。

隐私政策（英文）：https://studio417.com/moneybook/privacy/
用户协议（英文）：https://studio417.com/terms/

### 일본어 (ja)

文字数は python の len() で数えた値。

#### 1. アプリ名 (App Store・Play 共通) — 24/30字

MoneyBook Plus - かしこい家計簿

#### 1. サブタイトル (App Store) — 18/30字

夫婦・家族で共有、1行でかんたん記録

#### 1. 簡単な説明 (Google Play) — 44/80字

夫婦・家族で使える家計簿。「コーヒー 500円」と1行入力でOK、レシート撮影でも記録。

#### 2. プロモーションテキスト (App Store) — 82/170字

自分のお金は自分らしく、みんなのお金はみんなで。まずは自分だけの家計簿から始めて、必要なときに家族・子ども・友だちを招待しましょう。家計簿の内容は広告に使いません。

#### 3. キーワード (App Store) — 67/100字

お小遣い,おこづかい帳,子供,子ども,夫婦,カップル,共有,支出,予算,レシート,外貨,為替,旅行,資産管理,家計管理,収支,貯金,節約,Excel

#### 4. 説明 — 1090/4000字

自分のお金は自分らしく、みんなのお金はみんなで。

MoneyBookは、自分だけの家計簿から始まります。必要なときに家族・パートナー・子どもを招待して共有の家計簿を別に作り、個人口座は自分だけが見られるようにしておけます。ひとりで複数の家計簿を切り替えて使えます。

■ ひとりでも、みんなでも
· 子どもと一緒に:子どもが自分でお小遣いを記録し、親も子どものお金の使い方を一緒に見られます。子どもの画面には、親が見られることが常に表示されます。
· 家族と一緒に:夫婦それぞれのカードと現金が、ひとつの家計簿にまとまります。
· 旅行の財布:旅行の費用を一緒に記録し、いろいろな国の通貨もその日のレートで合計します。

■ 記録はすばやく、整理は自動で
· 1行で入力:「コーヒー 500円」のように書くだけで、金額と内容が入力されます。
· カード・銀行のSMSを貼り付け:承認・取消・入出金のSMSを複数まとめて貼り付けると、口座を見つけて記録し、重複は除外します。(韓国・ベトナムのカード会社・銀行のSMS形式に対応)
· レシートの写真:日付・金額・お店を読み取って入力します。文字は端末内で読み取ります。
· 払い戻し予定:あとで戻ってくる支出に印を付けておき、戻ってきたらリストから削除して残高を合わせます。
· 複数の通貨:ウォン・ドル・ドン・円など口座ごとに通貨を設定でき、統計は取引した日のレートで合計します。
· 予算と統計:カテゴリ別の予算を超えるとお知らせし、月間・年間レポートで何に使ったかを表示します。
· 固定費:保険料・家賃・お小遣いなど、毎月出ていくお金は一度登録するだけ。
· 写真を添付:取引ごとに写真を10枚まで残せます。
· Excelで移行:これまでの家計簿をExcel・CSVで取り込み、いつでも書き出せます。

■ わが家のお金の話は、わが家だけで
· パーソナライズ広告なし。家計簿の内容を広告に使わず、子どもの画面には広告がありません。
· 家計簿は招待した人だけが見られます。個人口座は家族にも非表示にできます。
· ログインせずに、この端末だけで使うこともできます。

■ どこでも同じ家計簿
ひとつのアカウントで、スマートフォンでもタブレットでも同じ家計簿を使えます。家族が記録した内容もすぐにみんなに表示されます。

日本語・韓国語・英語・ベトナム語・中国語（簡体字）・タイ語・インドネシア語・ロシア語・スペイン語・ポルトガル語・トルコ語・フランス語に対応しています。カード・銀行のSMSは、韓国とベトナムの形式のみ読み取ります。

プライバシーポリシー(英語):https://studio417.com/moneybook/privacy/
利用規約(英語):https://studio417.com/terms/

### 태국어 (th)

Character counts measured with Python `len()` (Unicode code points; Thai combining vowels/tone marks count as characters).

#### 1. Name · subtitle · short description

| Field | Limit | Count | th |
|---|---|---|---|
| App name (App Store · Play) | 30 | 26 | MoneyBook Plus - จดรายจ่าย |
| Subtitle (App Store) | 30 | 27 | จด 1 บรรทัด แชร์กับครอบครัว |
| Short description (Play) | 80 | 79 | บัญชีรายจ่ายสำหรับคู่รักและครอบครัว พิมพ์ "กาแฟ 60 บาท" ก็บันทึกได้ สแกนใบเสร็จ |

#### 2. Promotional text (App Store, 170) — 146/170

เงินของฉัน ในแบบของฉัน เงินของเรา ดูแลด้วยกัน เริ่มจากบัญชีของคุณเอง แล้วเชิญครอบครัว ลูก หรือเพื่อนเมื่อต้องการ ข้อมูลของคุณไม่ถูกนำไปใช้กับโฆษณา

#### 3. Keywords (App Store, 100) — 98/100

รายรับรายจ่าย,จดรายรับ,จดเงิน,งบประมาณ,ค่าขนม,ลูก,คู่รัก,แชร์,ใบเสร็จ,ค่าเงิน,เที่ยว,ค่าใช้จ่าย

#### 4. Full description (4000) — 1916/4000

เงินของฉัน ในแบบของฉัน เงินของเรา ดูแลด้วยกัน

MoneyBook เริ่มจากบัญชีรายรับรายจ่ายของคุณเอง เมื่อต้องการ ค่อยเชิญครอบครัว คู่รัก หรือลูกมาใช้บัญชีร่วมกันแยกต่างหาก ส่วนกระเป๋าเงินส่วนตัวยังเห็นแค่คุณคนเดียว คนหนึ่งสลับใช้ได้หลายบัญชี

■ คนเดียวก็ได้ ด้วยกันก็ดี
· ใช้กับลูก: ลูกจดเงินค่าขนมเอง พ่อแม่ก็เห็นนิสัยการใช้เงินของลูกด้วย หน้าจอของลูกจะบอกเสมอว่าพ่อแม่ดูได้
· ใช้กับครอบครัว: บัตรและเงินสดที่สามีภรรยาต่างคนต่างใช้ มารวมอยู่ในบัญชีเดียว
· กระเป๋าเงินทริป: จดค่าใช้จ่ายทริปด้วยกัน เงินหลายสกุลก็รวมให้ด้วยอัตราแลกเปลี่ยนของวันนั้น

■ จดเร็ว จัดระเบียบให้เอง
· กรอกบรรทัดเดียว: แค่พิมพ์ "กาแฟ 60 บาท" ก็กรอกจำนวนเงินและรายละเอียดให้
· วางข้อความจากบัตรและธนาคาร: วางข้อความอนุมัติ ยกเลิก และเงินเข้า-ออกหลายข้อความพร้อมกัน ระบบจะหากระเป๋าเงินให้ บันทึก และตัดรายการซ้ำออก (รองรับรูปแบบข้อความของเกาหลีและเวียดนาม)
· สแกนใบเสร็จ: อ่านวันที่ ยอดเงิน และร้านค้าให้ ตัวอักษรอ่านภายในอุปกรณ์ของคุณ
· หลายสกุลเงิน: ตั้งสกุลเงินให้แต่ละกระเป๋าเงิน และสถิติจะรวมด้วยอัตราของวันที่ใช้จ่าย
· งบประมาณและสถิติ: เตือนเมื่อใช้เกินงบตามหมวดหมู่ และมีรายงานรายเดือนและรายปีให้เห็นว่าใช้ไปกับอะไร
· รายการประจำ: เงินที่จ่ายทุกเดือน เช่น ค่าประกัน ค่าเช่า ค่าขนมลูก ตั้งไว้ครั้งเดียวพอ
· แนบรูป: เก็บรูปได้สูงสุด 10 รูปต่อรายการ
· ย้ายข้อมูลด้วย Excel: นำเข้าบัญชีเดิมจาก Excel หรือ CSV และส่งออกได้ทุกเมื่อ

■ เรื่องเงินในบ้าน รู้กันแค่ในบ้าน
· ไม่มีโฆษณาแบบปรับตามบุคคล ไม่นำข้อมูลบัญชีไปใช้กับโฆษณา และหน้าจอของลูกไม่มีโฆษณา
· เฉพาะคนที่คุณเชิญเท่านั้นที่เห็นบัญชี กระเป๋าเงินส่วนตัวซ่อนได้แม้แต่จากครอบครัว
· ใช้แค่ในอุปกรณ์นี้โดยไม่ต้องเข้าสู่ระบบก็ได้

■ บัญชีเดียวกันในทุกที่
ใช้บัญชีรายรับรายจ่ายเดียวกันทั้งบนโทรศัพท์และแท็บเล็ตด้วยบัญชีผู้ใช้เดียว รายการที่ครอบครัวจดไว้ก็แสดงให้ทุกคนเห็นทันที

รองรับภาษาไทย เกาหลี อังกฤษ เวียดนาม จีน (ตัวย่อ) ญี่ปุ่น อินโดนีเซีย รัสเซีย สเปน โปรตุเกส ตุรกี และฝรั่งเศส ส่วนข้อความจากบัตรและธนาคาร อ่านได้เฉพาะรูปแบบของเกาหลีและเวียดนาม

นโยบายความเป็นส่วนตัว: https://studio417.com/moneybook/privacy/
ข้อกำหนดการใช้งาน: https://studio417.com/terms/

---

## 4-2. 인도네시아어·러시아어·스페인어·포르투갈어·튀르키예어·프랑스어 (2026-12-12 추가)

번역 초안 뒤 언어별 검토를 한 번 거쳤습니다. 출시 전 원어민 확인을 권합니다. 개인정보·약관 링크는 영어 페이지(/en/)를 씁니다.

### 인도네시아어 (id)

Panjang dihitung dengan Python `len()`.

#### Name
(29/30)

MoneyBook Plus: Atur Keuangan

#### Subtitle
(25/30)

Untuk pasangan & keluarga

#### Short description
(79/80)

Catatan keuangan pasangan & keluarga. Ketik "Kopi Rp25.000", langsung tercatat.

#### Promo text
(169/170)

Uangku, caraku. Uang kita, bersama. Mulai dengan buku keuangan pribadi, lalu undang keluarga, anak, atau teman saat perlu. Catatan Anda tidak pernah dipakai untuk iklan.

#### Keywords
(97/100)

pengeluaran,anggaran,budget,catatan keuangan,uang saku,pemasukan,tabungan,struk,kurs,dompet,utang

#### Description
(2460/4000)

Uangku, caraku. Uang kita, bersama.

MoneyBook dimulai sebagai buku keuangan milik Anda sendiri. Saat perlu, undang keluarga, pasangan, atau anak ke buku keuangan bersama yang terpisah — dompet pribadi Anda tetap hanya terlihat oleh Anda. Satu orang bisa berpindah di antara beberapa buku keuangan.

■ Sendiri atau bersama
· Bersama anak: anak mencatat uang sakunya sendiri, dan orang tua ikut melihat kebiasaan belanjanya. Layar anak selalu menunjukkan bahwa orang tua bisa melihatnya.
· Bersama keluarga: kartu dan uang tunai suami dan istri terkumpul di satu buku keuangan.
· Kas liburan: catat biaya liburan bersama, dan pengeluaran dalam berbagai mata uang dijumlahkan dengan kurs hari itu.

■ Cepat dicatat, rapi dengan sendirinya
· Input satu baris: cukup ketik "kopi Rp25.000", jumlah dan keterangannya langsung terisi.
· Tempel SMS kartu dan bank: tempel banyak SMS persetujuan, pembatalan, atau mutasi sekaligus — dompetnya dicocokkan dan duplikatnya dilewati. Saat ini hanya format SMS bank dan kartu Korea dan Vietnam yang bisa dibaca; SMS bank Indonesia belum didukung.
· Foto struk: tanggal, total, dan nama toko langsung terisi. Teks dibaca di perangkat Anda.
· Banyak mata uang: atur mata uang untuk tiap dompet, dan total dihitung dengan kurs pada hari transaksi.
· Anggaran dan laporan: dapat peringatan saat kategori melebihi anggaran, dan lihat ke mana uang pergi lewat laporan bulanan dan tahunan.
· Transaksi rutin: daftarkan sekali saja uang yang keluar tiap bulan, seperti asuransi, sewa, atau uang saku.
· Foto: simpan hingga 10 foto per transaksi.
· Pindah lewat Excel: bawa catatan lama dari Excel atau CSV, dan ekspor kapan saja.

■ Urusan uang keluarga tetap di keluarga
· Tanpa iklan yang dipersonalisasi. Catatan Anda tidak pernah dipakai untuk iklan, dan layar anak tanpa iklan.
· Hanya orang yang Anda undang yang bisa melihat buku keuangan. Dompet pribadi bisa disembunyikan, bahkan dari keluarga.
· Anda juga bisa memakainya di perangkat ini saja, tanpa masuk akun.

■ Buku keuangan yang sama di mana saja
Satu akun, buku keuangan yang sama di ponsel dan tablet. Catatan dari keluarga langsung terlihat oleh semua.

Tersedia dalam bahasa Korea, Inggris, Vietnam, Tionghoa Sederhana, Jepang, Thai, Indonesia, Rusia, Spanyol, Portugis, Turki, dan Prancis. SMS kartu dan bank yang bisa dibaca hanya format Korea dan Vietnam.

Kebijakan privasi: https://studio417.com/moneybook/privacy/
Ketentuan: https://studio417.com/terms/

### 러시아어 (ru)

Длина посчитана через python len(). Ссылки на политику и условия пока ведут на английскую версию (/en/).

#### Name
28/30

MoneyBook Plus: умный бюджет

#### Subtitle
29/30 (App Store)

Общий бюджет для пары и семьи

#### Short description
77/80 (Google Play)

Учёт расходов для пары и семьи. Напишите «кофе 250 ₽» — и готово. Скан чеков.

#### Promo text
162/170 (App Store)

Свои деньги — по-своему, общие — вместе. Начните с личной книги учёта и приглашайте семью, детей или друзей, когда нужно. Ваши записи не используются для рекламы.

#### Keywords
96/100 (App Store)

расходы,доходы,учет,финансы,деньги,дети,карманные,чек,валюта,траты,кошелек,копилка,бухгалтерия

#### Description
2321/4000

Свои деньги — по-своему, общие — вместе.

MoneyBook начинается с книги учёта только для вас. Когда нужно, пригласите семью, партнёра или детей в отдельную общую книгу — а личные счета останутся видны только вам. Один человек может вести несколько книг и переключаться между ними.

■ Самостоятельно или вместе
· С детьми: дети сами записывают карманные деньги, а родители видят, как они их тратят. На экране ребёнка всегда написано, что родители это видят.
· С семьёй: карты и наличные обоих супругов собираются в одной книге.
· Деньги на поездку: записывайте траты вместе, а деньги в разных валютах сложатся по курсу того дня.

■ Записывать быстро, порядок — сам собой
· Ввод одной строкой: напишите "кофе 300 ₽" — сумма и описание заполнятся сами.
· Вставка SMS от карт и банков: вставьте сразу много SMS о покупках, отменах и переводах — счета подберутся, а дубли пропустятся. Важно: распознаются только SMS корейских и вьетнамских банков и карт; SMS российских и других банков СНГ не поддерживаются.
· Сканирование чеков: дата, сумма и магазин заполнятся сами. Текст распознаётся на устройстве.
· Много валют: у каждого счёта своя валюта, а итоги считаются по курсу дня операции.
· Бюджеты и отчёты: предупреждение, когда категория выходит за бюджет, и месячные и годовые отчёты о том, куда ушли деньги.
· Регулярные платежи: страховку, аренду или карманные деньги достаточно настроить один раз.
· Фото: до 10 фото к каждой операции.
· Импорт и экспорт Excel: перенесите старые записи из Excel или CSV и экспортируйте в любой момент.

■ Ваши деньги — только между вами
· В бесплатной версии есть реклама, но не персонализированная. Ваши записи не используются для рекламы, а на экранах детей рекламы нет.
· Книгу видят только приглашённые вами люди. Личные счета можно скрыть даже от семьи.
· Можно пользоваться и без входа — только на этом устройстве.

■ Одна книга везде
Один аккаунт — одна книга на телефоне и планшете. Записи членов семьи сразу видны всем.

Языки: корейский, английский, вьетнамский, китайский (упрощённый), японский, тайский, индонезийский, русский, испанский, португальский, турецкий и французский. SMS от карт и банков распознаются только в корейском и вьетнамском форматах.

Политика конфиденциальности: https://studio417.com/moneybook/privacy/
Условия использования: https://studio417.com/terms/

### 스페인어 (es)

Character counts measured with Python `len()`.

#### Name

(App Store · Google Play, ≤30) — 28 chars

MoneyBook Plus - Presupuesto

#### Subtitle

(App Store, ≤30) — 29 chars

Gastos en pareja y en familia

#### Short description

(Google Play, ≤80) — 78 chars

Gastos en pareja y en familia. Escribe "café 3,50 €" y listo. Escanea tickets.

#### Promo text

(App Store, ≤170) — 169 chars

Tu dinero, a tu manera. El dinero común, juntos. Empieza con un libro solo tuyo e invita a familia, hijos o amigos cuando quieras. Tus datos nunca se usan para anuncios.

#### Keywords

(App Store, ≤100) — 99 chars

presupuesto,gastos,ahorro,finanzas,hijos,paga,mesada,pareja,hogar,pagos,recibos,divisas,viaje,dinero

#### Description

(≤4000) — 2498 chars

Tu dinero, a tu manera. El dinero común, juntos.

MoneyBook empieza como un libro de cuentas solo tuyo. Cuando lo necesites, invita a tu familia, tu pareja o tus hijos a un libro compartido aparte, y deja tus cuentas personales solo para ti. Una misma persona puede pasar de un libro a otro.

■ Por tu cuenta o en compañía
· Con tus hijos: los niños anotan su propio dinero de bolsillo y los padres también ven sus hábitos de gasto. La pantalla del niño siempre indica que sus padres pueden verla.
· En familia: las tarjetas y el efectivo de los dos se suman en un mismo libro de cuentas.
· Bote de viaje: anoten juntos los gastos del viaje; el dinero en distintas monedas se suma al cambio de ese día.

■ Anota rápido, se organiza solo
· Una sola línea: escribe "café 3 €" y el importe y la descripción se rellenan solos.
· Pega SMS de tarjeta y banco: pega a la vez varios SMS de aprobación, anulación o movimientos bancarios; se asigna la cuenta y se omiten los duplicados. Solo se leen SMS de bancos y tarjetas de Corea y Vietnam.
· Escanea recibos: se rellenan la fecha, el total y la tienda. El texto se lee en tu dispositivo.
· Varias monedas: cada cuenta con su propia moneda, y los totales usan el cambio del día del gasto.
· Presupuestos e informes: te avisa cuando una categoría supera su presupuesto y te muestra en qué se fue el dinero con informes mensuales y anuales.
· Movimientos recurrentes: registra una sola vez lo que sale cada mes, como el seguro, el alquiler o el dinero de bolsillo.
· Fotos: guarda hasta 10 fotos por movimiento.
· Excel de ida y vuelta: trae tus registros anteriores desde Excel o CSV y exporta cuando quieras.

■ El dinero de tu casa queda en casa
· Sin anuncios personalizados. Tus registros nunca se usan para publicidad y las pantallas de los niños no muestran anuncios.
· Solo las personas que invitas pueden ver un libro de cuentas. Las cuentas personales se pueden ocultar incluso a la familia.
· También puedes usarlo solo en este dispositivo, sin iniciar sesión.

■ El mismo libro de cuentas en todas partes
Una cuenta, el mismo libro en el teléfono y la tableta. Lo que anota tu familia aparece al instante para todos.

Disponible en coreano, inglés, vietnamita, chino simplificado, japonés, tailandés, indonesio, ruso, español, portugués, turco y francés. Los SMS de tarjetas y bancos solo se leen en los formatos de Corea y Vietnam.

Política de privacidad: https://studio417.com/moneybook/privacy/
Términos: https://studio417.com/terms/

### 포르투갈어(브라질) (pt)

Lengths counted with python len().

#### Name

(26 / 30)

MoneyBook Plus - Orçamento

#### Subtitle

(28 / 30)

Gastos do casal e da família

#### Short description

(73 / 80)

Controle de gastos do casal e da família. Digite "café R$ 8,50" e pronto.

#### Promo text

(169 / 170)

Seu dinheiro, do seu jeito. O de todos, juntos. Comece com um livro-caixa só seu e convide família, filhos ou amigos quando precisar. Seus registros nunca viram anúncio.

#### Keywords

(98 / 100)

orçamento,gastos,despesas,controle,mesada,filhos,casal,planilha,recibo,câmbio,viagem,poupança

#### Description

(2489 / 4000)

Seu dinheiro, do seu jeito. O dinheiro de todos, juntos.

O MoneyBook começa como um livro-caixa só seu. Quando precisar, convide sua família, parceiro(a) ou filhos para um livro-caixa compartilhado à parte — e deixe suas contas pessoais visíveis só para você. Uma pessoa pode alternar entre vários livros-caixa.

■ Sozinho ou junto
· Com as crianças: as crianças registram a própria mesada, e os pais também acompanham os hábitos de consumo delas. A tela da criança sempre mostra que os pais podem ver.
· Com a família: os cartões e o dinheiro do casal se somam em um só livro-caixa.
· Dinheiro da viagem: registrem juntos os gastos da viagem; valores em moedas diferentes são somados pela cotação do dia.

■ Rápido de registrar, organizado para você
· Registro em uma linha: digite "café R$ 8" e o valor e a descrição são preenchidos.
· Cole SMS do cartão e do banco: cole várias mensagens de compra, cancelamento ou transferência de uma vez — as contas são identificadas e duplicados ignorados. (Somente mensagens de bancos e cartões da Coreia e do Vietnã; SMS de bancos brasileiros ainda não são lidos.)
· Escaneie recibos: a data, o total e a loja são preenchidos. O texto é lido no seu dispositivo.
· Várias moedas: dê a cada conta a sua moeda, e os totais usam a cotação do dia do gasto.
· Orçamentos e relatórios: receba um aviso quando uma categoria passar do orçamento e veja para onde foi o dinheiro nos relatórios mensais e anuais.
· Lançamentos recorrentes: cadastre uma vez só o dinheiro de todo mês, como seguro, aluguel ou mesada.
· Fotos: guarde até 10 fotos por lançamento.
· Excel de ida e volta: traga seus registros antigos do Excel ou CSV e exporte quando quiser.

■ Seu dinheiro fica entre vocês
· Sem anúncios personalizados. Seus registros nunca são usados para anúncios, e as telas das crianças não têm anúncios.
· Só quem você convidar vê um livro-caixa. As contas pessoais podem ficar ocultas até da família.
· Você também pode usar só neste dispositivo, sem entrar em uma conta.

■ O mesmo livro-caixa em todo lugar
Uma conta, o mesmo livro-caixa no celular e no tablet. O que sua família anota aparece na hora para todos.

Disponível em coreano, inglês, vietnamita, chinês simplificado, japonês, tailandês, indonésio, russo, espanhol, português, turco e francês. O app lê SMS de cartão e banco apenas nos formatos da Coreia e do Vietnã.

Política de privacidade: https://studio417.com/moneybook/privacy/
Termos de uso: https://studio417.com/terms/

### 튀르키예어 (tr)

Karakter sayıları python len() ile sayıldı.

#### Name
(29/30)

MoneyBook Plus - Akıllı Bütçe

#### Subtitle
(27/30)

Çift ve aile harcama takibi

#### Short description
(74/80)

Çiftler ve aileler için bütçe. "kahve 60 TL" yaz, kaydedilsin. Fişi tarat.

#### Promo text
(169/170)

Kendi paran, kendi tarzınla; ortak para, hep birlikte. Kendi defterinle başla, gerekince aileni, çocuklarını ya da arkadaşlarını davet et. Kayıtlar reklamda kullanılmaz.

#### Keywords
(100/100)

harcama,gider,gelir,harçlık,çocuk,ortak,fiş,döviz,kur,tatil,birikim,tasarruf,ev,cüzdan,defter,masraf

#### Description
(2402/4000)

Kendi paran, kendi tarzınla. Ortak para, hep birlikte.

MoneyBook, yalnızca sana ait bir bütçe defteriyle başlar. Gerektiğinde aileni, partnerini veya çocuklarını ayrı bir ortak deftere davet et — kişisel hesaplarını ise yalnızca sen görürsün. Bir kişi birden çok bütçe defteri arasında geçiş yapabilir.

■ Tek başına ya da birlikte
· Çocuklarınla: Çocuklar harçlıklarını kendileri kaydeder, ebeveynler de harcama alışkanlıklarını görür. Çocuğun ekranında ebeveynlerin görebildiği her zaman yazar.
· Ailenle: İki eşin kartları ve nakdi tek bir defterde toplanır.
· Tatil bütçesi: Tatil harcamalarını birlikte kaydedin; farklı para birimleri o günün kuruyla toplanır.

■ Hızlı kaydet, düzeni sana bırak
· Tek satırda giriş: "kahve 60 TL" yaz; tutar ve açıklama kendiliğinden dolar.
· Kart ve banka SMS'lerini yapıştır: Onay, iptal veya transfer SMS'lerini toplu yapıştır — hesaplar eşleştirilir, tekrarlar atlanır. (Şu an yalnızca Kore ve Vietnam kart/banka SMS formatları okunur; Türk bankalarının SMS'leri desteklenmez.)
· Fiş tara: Tarih, toplam ve mağaza dolar. Metin cihazında okunur.
· İade bekleniyor: Geri alacağın harcamayı işaretle; iade gelince listeden silerek bakiyeni eşitle.
· Çok sayıda para birimi: Her hesaba kendi para birimini ver — lira, dolar, euro — toplamlar harcadığın günün kuruyla hesaplanır.
· Bütçeler ve raporlar: Bir kategori bütçeyi aşınca uyarı al; paranın nereye gittiğini aylık ve yıllık raporlarda gör.
· Düzenli ödemeler: Sigorta, kira, harçlık gibi her ay çıkan parayı bir kez ayarla.
· Fotoğraflar: İşlem başına 10 fotoğrafa kadar sakla.
· Excel ile içe ve dışa aktar: Eski kayıtlarını Excel veya CSV'den getir, istediğin zaman dışa aktar.

■ Paranız sizin aranızda kalır
· Kişiselleştirilmiş reklam yok. Kayıtların asla reklam için kullanılmaz ve çocuk ekranlarında reklam gösterilmez.
· Bir bütçe defterini yalnızca davet ettiğin kişiler görebilir. Kişisel hesaplar aileden bile gizlenebilir.
· Giriş yapmadan yalnızca bu cihazda da kullanabilirsin.

■ Her yerde aynı bütçe defteri
Tek kullanıcı hesabıyla telefonda ve tablette aynı bütçe defteri. Ailenin eklediği kayıtlar herkese anında görünür.

Desteklenen diller: Korece, İngilizce, Vietnamca, Basitleştirilmiş Çince, Japonca, Tayca, Endonezce, Rusça, İspanyolca, Portekizce, Türkçe ve Fransızca. Kart ve banka SMS'lerinde yalnızca Kore ve Vietnam formatları okunur.

Gizlilik Politikası (İngilizce): https://studio417.com/moneybook/privacy/
Kullanım Koşulları (İngilizce): https://studio417.com/terms/

### 프랑스어 (fr)

Longueurs comptées avec python len().

#### Name

(29/30)

MoneyBook Plus - Budget malin

#### Subtitle

(29/30)

Dépenses en couple et famille

#### Short description

(79/80)

Budget à deux ou en famille. Tapez « café 3,50 € » et c'est noté. Scan tickets.

#### Promo text

(166/170)

Votre argent, à votre façon. L'argent commun, ensemble. Commencez seul, puis invitez famille, enfants ou amis au besoin. Vos données ne servent jamais à la publicité.

#### Keywords

(94/100)

dépenses,comptes,argent de poche,enfants,couple,partage,ticket,devises,voyage,épargne,finances

#### Description

(2714/4000)

Votre argent, à votre façon. L'argent commun, ensemble.

MoneyBook commence comme un carnet de comptes rien qu'à vous. Au besoin, invitez votre famille, votre partenaire ou vos enfants dans un carnet partagé distinct, tout en gardant vos comptes personnels pour vous seul. Une même personne peut passer d'un carnet à l'autre.

■ Seul ou ensemble
· Avec vos enfants : les enfants notent eux-mêmes leur argent de poche, et les parents voient aussi leurs habitudes de dépense. L'écran de l'enfant indique toujours que ses parents peuvent le voir.
· En famille : les cartes et les espèces des deux conjoints s'additionnent dans un seul carnet.
· Voyages : notez ensemble les dépenses du voyage ; les montants en devises différentes sont additionnés au taux du jour.

■ Saisie rapide, classement automatique
· Saisie en une ligne : tapez « café 3 € » et le montant et le libellé sont remplis.
· SMS de carte et de banque : collez d'un coup plusieurs SMS d'autorisation, d'annulation ou de mouvement bancaire ; les comptes sont reconnus et les doublons ignorés. Seuls les SMS de banques et de cartes coréennes et vietnamiennes sont lus pour l'instant (les SMS des banques françaises ou d'autres pays ne sont pas pris en charge).
· Scan de tickets : la date, le total et le magasin sont remplis. Le texte est lu sur votre appareil.
· Remboursement attendu : marquez une dépense qui vous sera remboursée, puis supprimez-la de la liste une fois le remboursement reçu pour que votre solde soit juste.
· Plusieurs devises : donnez à chaque compte sa devise ; les totaux utilisent le taux du jour de la dépense.
· Budgets et bilans : soyez averti quand une catégorie dépasse son budget, et voyez où est passé l'argent dans les bilans mensuels et annuels.
· Opérations récurrentes : enregistrez une seule fois les dépenses mensuelles, comme l'assurance, le loyer ou l'argent de poche.
· Photos : jusqu'à 10 photos par opération.
· Import et export Excel : importez vos anciennes données depuis Excel ou CSV, et exportez à tout moment.

■ Votre argent reste entre vous
· Pas de publicité personnalisée. Vos données ne servent jamais à la publicité, et les écrans des enfants n'en affichent aucune.
· Seules les personnes que vous invitez voient un carnet. Les comptes personnels peuvent être cachés même à la famille.
· Vous pouvez aussi l'utiliser sur un seul appareil, sans vous connecter.

■ Le même carnet partout
Un seul compte, le même carnet sur téléphone et tablette. Ce que votre famille note apparaît aussitôt pour tous.

Disponible en coréen, anglais, vietnamien, chinois simplifié, japonais, thaï, indonésien, russe, espagnol, portugais, turc et français. Seuls les SMS de carte et de banque aux formats coréen et vietnamien sont lus.

Politique de confidentialité : https://studio417.com/moneybook/privacy/
Conditions d'utilisation : https://studio417.com/terms/

## 4-3. 1.0.1 업데이트 내용 (2026-12-17, ja·tr·fr)

### ja

· 払い戻し予定:あとで戻ってくる支出に印を付けておき、戻ってきたらリストから削除して残高を合わせられます。
· カードSMS自動入力の説明に、手順がひと目でわかるイラストを追加しました。
· 細かな修正と改善。

### tr

· İade bekleniyor: Geri alacağın harcamayı işaretle; iade gelince listeden silerek bakiyeni eşitle.
· Kart SMS'i otomatik girişi açıklamasına adımları gösteren çizimler eklendi.
· Küçük düzeltmeler ve iyileştirmeler.

### fr

· Remboursement attendu : marquez une dépense qui vous sera remboursée, puis supprimez-la une fois remboursée pour que votre solde soit juste.
· Saisie automatique des SMS de carte : l'aide montre désormais chaque étape en images.
· Petites corrections et améliorations.

## 4-4. 언어별 개인정보 처리방침 주소 (2026-12-28 새 주소로 변경)

**App Store 는 1.0.5 제출(2027-01-02)에 새 주소를 넣었다(통과하면 반영).** ⚠️ **Google Play 는 아직 반영 전.** 이 문서의 설명문과 아래 주소는 새 주소지만, 스토어에는 아직 예전 주소(`moneybookplus.com`)가 들어 있다. 새 빌드가 스토어에 배포된 뒤 사용자 승인을 받고 바꾼다(다른 스토어에서 심사 중이면 그 심사가 끝난 뒤). 예전 페이지는 배포된 앱과 스토어가 쓰므로 지우지 않는다.

처리방침·약관·고객 지원·데이터 삭제 문서의 원본은 `studio417-homepage` 저장소에만 있다(2026-12-28 확정). 이 저장소에서 문서를 따로 만들거나 고치지 않고, 앱과 다르면 문구·실제 동작·근거·제안 문구를 정리해 사용자에게 준다.

- 한국어: `https://studio417.com/ko/moneybook/privacy/`
- 그 밖의 언어(영어, 베트남어, 스페인어 2개, 인도네시아어, 일본어, 튀르키예어, 프랑스어): `https://studio417.com/moneybook/privacy/`
- 그 언어의 페이지가 없으면 영어로 연결한다. 2026-12-28 기준으로 한국어·영어만 있다. 새 언어 페이지가 생기면 그 주소로 바꾼다.

## 4-5. 1.0.4 업데이트 내용 (2026-12-28 준비, 아직 스토어에 넣지 않음)

App Store 는 1.0.2, Android 는 1.0.2(3) 뒤의 변경이다. es 는 es-ES·es-MX 에 함께 쓴다. Play 는 언어마다 500자까지다. Android 첫 심사본에 없던 1.0.2 변경(초기화 등)이 있으면 제출 전에 확인해 더한다.

### ko

· 빠른 입력: 자산·분류를 이름으로 찾고, 전에 쓴 내용과 분류가 자동완성됩니다. 저장하고 바로 이어서 적을 수 있습니다.
· 해외 결제: 원화 카드로 외화를 결제하면 외화 금액을 함께 적고, 나중에 카드사 청구 금액으로 확정할 수 있습니다.
· 새 거래에 자주 쓰는 계좌가 통화별로 자동 선택됩니다.
· 거래 입력 화면을 다듬었습니다. 날짜가 더 크게 보이고, 키보드 위에서 통화를 바꿀 수 있습니다.
· 오래 안 쓴 자산을 모아 보고 한 번에 숨길 수 있습니다.
· 첨부 사진에서 촬영 위치와 기기 정보를 지웁니다.
· 자잘한 오류를 고치고 다듬었습니다.

### en

· Faster entry: search accounts and categories, autocomplete, and save and add another.
· Foreign payments: record the amount in the other currency, then confirm it with what your card company bills.
· New transactions pick the account you use most for that currency.
· Cleaner entry screen: a larger date, and a currency switcher above the keyboard.
· See accounts you haven't used in a while and hide them together.
· Location and device details are removed from attached photos.

### vi

· Nhập nhanh hơn: tìm tài khoản, danh mục theo tên, tự gợi ý nội dung, lưu và nhập tiếp.
· Thanh toán ngoại tệ: ghi cả số tiền ngoại tệ, rồi chốt lại theo số tiền thẻ thực thu.
· Giao dịch mới tự chọn tài khoản bạn hay dùng nhất theo từng loại tiền.
· Màn hình nhập gọn hơn: ngày lớn hơn, đổi loại tiền ngay trên bàn phím.
· Xem các tài khoản lâu không dùng và ẩn cùng lúc.
· Xóa vị trí chụp và thông tin thiết bị khỏi ảnh đính kèm.
· Sửa một số lỗi nhỏ và cải thiện.

### zh

· 记账更快：可按名称查找账户和分类，自动补全内容，保存后继续记账。
· 外币支付：可同时记录外币金额，之后再按发卡行的实际账单金额确认。
· 新建交易时，会按币种自动选择您最常用的账户。
· 优化了记账界面：日期更醒目，可在键盘上方切换币种。
· 可集中查看长期未使用的账户并一次隐藏。
· 会清除附件照片中的拍摄位置和设备信息。
· 修复了一些小问题并进行了改进。

### ja

· 入力をすばやく：口座と分類を名前で検索、内容を自動補完、保存して続けて入力できます。
· 海外決済：外貨の金額も一緒に記録し、あとでカード会社の請求額で確定できます。
· 新しい取引では、通貨ごとによく使う口座が自動で選ばれます。
· 入力画面を見やすくしました。日付が大きくなり、キーボードの上で通貨を切り替えられます。
· しばらく使っていない口座をまとめて確認し、一度に非表示にできます。
· 添付写真から撮影場所と端末の情報を削除します。
· 細かな修正と改善。

### th

· บันทึกเร็วขึ้น: ค้นหากระเป๋าเงินและหมวดหมู่ เติมข้อความอัตโนมัติ และบันทึกต่อเนื่องได้
· การชำระเงินต่างประเทศ: บันทึกยอดเงินสกุลต่างประเทศไว้ด้วย แล้วยืนยันภายหลังตามยอดที่บัตรเรียกเก็บจริง
· รายการใหม่จะเลือกกระเป๋าเงินที่ใช้บ่อยที่สุดตามสกุลเงินให้อัตโนมัติ
· หน้าบันทึกดูง่ายขึ้น วันที่ใหญ่ขึ้น และเปลี่ยนสกุลเงินเหนือแป้นพิมพ์ได้
· ดูกระเป๋าเงินที่ไม่ได้ใช้นานและซ่อนพร้อมกันได้
· ลบตำแหน่งที่ถ่ายและข้อมูลอุปกรณ์ออกจากรูปที่แนบ
· แก้ไขข้อผิดพลาดเล็กน้อยและปรับปรุง

### id

· Lebih cepat: cari akun dan kategori, isi otomatis, simpan lalu tambah lagi.
· Pembayaran valas: catat juga jumlah dalam mata uang asing, lalu pastikan dengan jumlah yang ditagih kartu.
· Transaksi baru otomatis memilih dompet yang paling sering dipakai untuk mata uang itu.
· Layar input lebih rapi: tanggal lebih besar, dan mata uang bisa diganti di atas keyboard.
· Lihat dompet yang lama tidak dipakai dan sembunyikan sekaligus.
· Lokasi dan info perangkat dihapus dari foto lampiran.

### ru

· Быстрый ввод: поиск счетов и категорий, автоподстановка, запись подряд.
· Платежи в валюте: записывайте сумму в валюте, а потом подтверждайте её суммой, которую списал банк.
· Для новой операции сразу выбирается счёт, которым вы чаще пользуетесь в этой валюте.
· Удобнее ввод: дата крупнее, а валюту можно сменить над клавиатурой.
· Счета, которыми вы давно не пользовались, можно скрыть все сразу.
· Из прикреплённых фото удаляются место съёмки и данные устройства.

### es

· Registro más rápido: busca cuentas y categorías, autocompletado y varios seguidos.
· Pagos en divisas: anota también el importe en la otra moneda y confírmalo con lo que te cobre la tarjeta.
· Los movimientos nuevos eligen la cuenta que más usas en cada moneda.
· Registro más claro: fecha más grande y cambio de moneda sobre el teclado.
· Consulta las cuentas que llevas tiempo sin usar y ocúltalas a la vez.
· Se eliminan la ubicación y los datos del dispositivo de las fotos adjuntas.

### pt

· Registro mais rápido: busque contas e categorias, autocompletar e vários seguidos.
· Pagamentos em moeda estrangeira: anote também o valor na outra moeda e confirme com o que o cartão cobrar.
· Novas transações já escolhem a conta que você mais usa em cada moeda.
· Registro mais claro: data maior e troca de moeda acima do teclado.
· Veja as contas que você não usa há tempos e oculte todas de uma vez.
· A localização e os dados do aparelho são removidos das fotos anexadas.

### tr

· Daha hızlı giriş: hesap ve kategori arama, otomatik tamamlama, art arda kayıt.
· Döviz ödemeleri: yabancı para tutarını da kaydet, sonra kartına yansıyan tutarla kesinleştir.
· Yeni işlemlerde her para birimi için en çok kullandığın hesap otomatik seçilir.
· Daha sade giriş ekranı: tarih daha büyük, para birimini klavyenin üstünden değiştirebilirsin.
· Uzun süredir kullanmadığın hesapları görüp tek seferde gizleyebilirsin.
· Ekli fotoğraflardan konum ve cihaz bilgileri silinir.

### fr

· Saisie rapide : recherche de comptes et catégories, saisie auto, ajout en série.
· Paiements en devises : notez aussi le montant en devise, puis confirmez-le avec le montant débité.
· Les nouvelles opérations choisissent le compte que vous utilisez le plus pour chaque devise.
· Repérez les comptes inutilisés depuis longtemps et masquez-les en une fois.
· Le lieu de prise de vue et les données de l'appareil sont retirés des photos jointes.
· Petites corrections et améliorations.

## 4-6. 1.0.5 업데이트 내용 (2027-01-02 App Store 제출)

App Store 에는 아래 줄 뒤에 4-5 를 이어 붙였다(1.0.2 다음 버전이라 1.0.3·1.0.4 변경도 포함). zh·th·ru·pt 는 App Store 에 없어 만들지 않았다. Play 에 낼 때 500자에 맞춰 줄이고 나머지 언어를 더한다.

### ko

· 앱을 열면 바로 입력 화면이 나옵니다. 금액을 적고 분류를 그림에서 고르면 끝입니다.
· 설정에서 테마 색을 11가지 중에 고를 수 있습니다.
· 영수증을 읽은 뒤 사진을 저장할지 고를 수 있습니다.
· 설정에 「문의하기」를 추가했습니다.

### en

· The app now opens on the entry screen: type an amount, tap a category, done.
· Pick from 11 theme colors in Settings.
· Choose whether to keep the photo after scanning a receipt.
· New "Contact us" in Settings.

### vi

· Mở ứng dụng là vào ngay màn hình nhập: gõ số tiền, chạm danh mục là xong.
· Chọn 1 trong 11 màu giao diện trong Cài đặt.
· Chọn có lưu ảnh hay không sau khi quét hóa đơn.
· Thêm mục liên hệ trong Cài đặt.

### ja

· アプリを開くとすぐに入力画面が表示されます。金額を入れて分類をタップするだけです。
· 設定でテーマカラーを11色から選べます。
· レシートを読み取ったあと、写真を保存するかどうかを選べます。
· 設定にお問い合わせを追加しました。

### id

· Aplikasi kini langsung membuka layar input: ketik jumlah, ketuk kategori, selesai.
· Pilih dari 11 warna tema di Pengaturan.
· Pilih apakah foto disimpan setelah memindai struk.
· Menu hubungi kami yang baru di Pengaturan.

### es

· La app se abre en la pantalla de registro: escribe el importe, toca una categoría y listo.
· Elige entre 11 colores de tema en Ajustes.
· Decide si guardas la foto después de escanear un recibo.
· Nueva opción de contacto en Ajustes.

### tr

· Uygulama artık doğrudan giriş ekranıyla açılıyor: tutarı yaz, kategoriye dokun, tamam.
· Ayarlar'da 11 tema renginden birini seç.
· Fiş taradıktan sonra fotoğrafın saklanıp saklanmayacağını seç.
· Ayarlar'a iletişim seçeneği eklendi.

### fr

· L'application s'ouvre directement sur l'écran de saisie : entrez le montant, touchez une catégorie, c'est tout.
· Choisissez parmi 11 couleurs de thème dans Réglages.
· Choisissez de garder ou non la photo après avoir scanné un reçu.
· Nouvelle option de contact dans Réglages.

## 5. 개인정보 답변

앱에 넣은 PrivacyInfo.xcprivacy 와 같아야 한다. 추적(tracking) 없음, 분석 SDK 없음.
사용 통계(2026-12-12~): 우리 서버(Supabase)로 직접 모은다(`lib/services/analytics.dart`, `analytics_events`). 무작위 기기 id 만, 계정·이메일·금액·메모 없음, 13개월 뒤 삭제, 설정에서 끌 수 있음, 자녀 계정은 안 보냄.
광고: Google AdMob 배너, 비맞춤 광고만(휴대폰, 자녀 화면·데스크톱 제외, 관리자가 끈 계정 제외). 광고 ID 를 읽지 않고(Android AD_ID 권한 제거, iOS 는 ATT 를 묻지 않음) 추적하지 않는다.
아래 광고 항목은 제출 직전에 Google 의 공개 안내(AdMob 「Apple 개인정보 보호 라벨」, 「Google Play 데이터 보안 섹션」 도움말)와 다시 대조한다.

### App Store 「앱 개인정보 보호」

| 데이터 | 수집 | 사용자와 연결 | 추적 | 목적 |
|---|---|---|---|---|
| 연락처 정보 › 이메일 주소 | 예 (로그인할 때만) | 예 | 아니요 | 앱 기능 |
| 연락처 정보 › 이름 (Google·Apple 로그인이 주는 이름, 가족에게 보이는 이름) | 예 | 예 | 아니요 | 앱 기능 |
| 식별자 › 사용자 ID | 예 | 예 | 아니요 | 앱 기능 |
| 금융 정보 › 기타 금융 정보 (거래·계좌 기록) | 예 | 예 | 아니요 | 앱 기능 |
| 사용자 콘텐츠 › 사진 또는 비디오 (거래에 붙인 사진, 동기화를 켰을 때) | 예 | 예 | 아니요 | 앱 기능 |
| 위치 › 대략적인 위치 (광고 SDK 가 IP 로) | 예 | 아니요 | 아니요 | 타사 광고 |
| 식별자 › 기기 ID (광고 SDK, IDFA 아님) | 예 | 아니요 | 아니요 | 타사 광고 |
| 사용 데이터 › 제품 상호 작용, 광고 데이터 (광고 노출·클릭) | 예 | 아니요 | 아니요 | 타사 광고 |
| 진단 › 성능 데이터 (광고 SDK) | 예 | 아니요 | 아니요 | 타사 광고 |
| 사용 데이터 › 제품 상호 작용 (사용 통계, 우리 서버) | 예 | 아니요 | 아니요 | 분석 |

App Store Connect 에 위 10개 그대로 입력함(2026-12-14). 앱은 12-17 에 출시됐다.
그 밖(정확한 위치, 연락처, 검색 기록, 구매 내역 등): 수집 안 함. 「추적」 질문은 모두 아니요(비맞춤 광고, ATT 없음).
※ 로그인 없이 쓰면 가계부 데이터는 서버로 가지 않는다(광고 SDK 가 위 광고용 정보만 보낸다). 영수증 글자 인식은 기기 안에서 한다.

### Google Play 「데이터 보안」

- 수집: 개인 정보(이메일 주소, 사용자 ID), 금융 정보(기타 금융 정보), 사진 및 동영상(사진).
- 광고 SDK(AdMob)가 수집·공유: 대략적인 위치(IP), 앱 활동(앱 상호작용), 앱 정보 및 성능(비정상 종료 로그, 진단), 기기 또는 기타 ID(광고 ID 는 아님, 앱 세트 ID 등). 목적: 광고 또는 마케팅, 사기 방지·보안, 분석.
- 공유(제3자에게 넘김): 위 광고 데이터를 Google 과. 가계부 데이터는 공유 없음. (Supabase·PowerSync 는 우리를 대신해 처리하는 서비스 제공업체라 '공유'가 아니다.)
- 사용 통계(우리 서버): 앱 활동 › 앱 상호작용. 수집만(공유 아님), 목적: 분석. 선택 사항(설정에서 끌 수 있음). 사용자 ID 와 잇지 않는다.
- 목적: 앱 기능, 계정 관리, 분석(사용 통계), 광고(광고 SDK 항목만).
- 「광고 포함」: **예**.
- 선택 사항인가: 이메일·사용자 ID 는 계정을 만들 때 필수, 로그인 없이 쓰면 수집 안 함. 사진은 선택.
- 전송 중 암호화: 예.
- 삭제 요청: 예 — 앱 안 설정 › 계정 삭제, 웹 https://studio417.com/ko/delete/#money (영어 https://studio417.com/delete/#money, 아직 반영 전)

## 6. 연령 등급

- 앱 안 연령 규칙: 가입은 만 14세 이상, 만 14세 미만은 부모가 보낸 자녀 초대 코드로만 가입(로그인 화면).
- App Store: 질문 모두 "없음"(제공 기능 › 광고만 "예") → **4+**. 2026-12-14 App Store Connect 에 저장(대한민국 전체이용가 표시). 콘텐츠 권한: "예, 타사 콘텐츠(광고·환율)가 있고 권한 있음". 가격 무료, 판매 174개 나라(중국 본토 제외: ICP 등록 필요). 카테고리 "어린이용"으로 넣지 않는다(Kids Category 아님).
- Google Play 콘텐츠 등급 설문: 폭력·성적 내용·도박·약물 없음, 사용자끼리 소통: **초대한 사람과 가계부를 함께 봄**(대화 기능은 없음) → 전체이용가 예상.
- Google Play 타깃 연령층: **첫 출시는 13세 이상**(2026-12-24 결정, PLAY_STORE.md §4). 아래는 나중에 13세 미만을 넣을 때의 확인 목록이다(12-10 에는 13세 미만 포함으로 정했었다). 13세 미만이 들어가면 **가족 정책(Families)** 이 적용된다.
  제출 전에 확인할 것:
  - [x] 개인정보 처리방침에 아동 데이터 처리(무엇을, 왜, 부모 동의 방식, 삭제 방법)를 적는다. → 방침 6절 「만 14세 미만 아동」.
  - [ ] 아동 개인정보는 부모 동의 후에만 받는다: 만 14세 미만은 부모가 보낸 자녀 초대 코드로만 가입(지금 구조). 부모 동의 방식으로 충분한지 정책 문구와 대조.
  - [ ] 쓰는 SDK 가 가족 정책에 맞는지: Supabase·PowerSync(우리 서버 대신 처리), ML Kit 글자 인식(기기 안), 로컬 알림, **Google AdMob(가족 정책 자체 인증 광고 SDK 목록에 있음, 제출 전 목록 재확인)**. 외부 분석 SDK 는 없다(사용 통계는 우리 서버로 직접 보내고, 자녀 계정은 보내지 않는다).
  - [ ] 광고: 비맞춤만, 광고 등급 G(전체), 자녀 계정 화면에는 광고 없음. 로그인하지 않고 쓰는 사람(나이 모름)에게도 같은 비맞춤·G 광고를 보인다(2026-12-11 결정, 나중에 바꿀 수 있음). 심사에서 지적되면 아동용 처리(tagForChildDirectedTreatment)나 로그인 전 광고 끄기를 검토.
  - [x] 기기 식별자(광고 ID)를 받지 않는다: AndroidManifest 에서 AD_ID 권한을 `tools:node="remove"` 로 뺐다(광고 SDK 가 넣는 것까지).
  - [x] 홈페이지에 `app-ads.txt` 를 올린다. → `website/build.py` 가 만들어 올린다(게시자 ID 가 바뀌면 거기서 고친다).
  - [x] Play Console 「타깃층 및 콘텐츠」 설문: 13세 이상으로 저장(12-24).
  - [ ] 가족 정책 선언서(13세 미만을 넣을 때만).
  - App Store 는 따로 고를 칸이 없다. "어린이용(Kids) 카테고리"에는 넣지 않는다(넣으면 별도 규정).
- 카테고리: 금융(Finance). 보조 카테고리(App Store): 생산성.

## 7. 심사 메모 (App Review Information)

로그인 정보 칸에 아래를 넣는다. 코드는 운영 서버에 새로 정한 값(문서·저장소에 적지 않는다, SERVER_SETUP.md 3-1).

- ko(참고용) / en(실제 제출):

```
Sign-in (the account is created on first sign-in):
1. Enter the email below and tap "Email me a sign-in code"
   (or "Agree and get sign-up code" if shown).
2. Ignore the email. Type the review code below into "Sign-in code" and tap "Sign in".
Email: <운영 REVIEW_EMAIL>
Code: <운영 REVIEW_CODE>

You can also try the app without an account: "Use on this device only, without signing in".
Sharing: Settings › Family ledger lets you invite another account into a shared budget.
Account deletion: Settings › Sign out · Delete account · Sync status › Delete account.
Receipt text recognition runs on-device; no photos are sent for recognition.
No in-app purchases in this version.
```

## 8. 준비물 체크

- [x] 스크린샷: iPhone, iPad 13", Android 휴대폰. iPhone 6.9" ja·tr·fr 는 1.0.2 에 올림(12-25). 데모 데이터: `tool/demo_data/make_demo.py`
- [x] 지원 URL: https://moneybookplus.com/ (https://studio417.com/support/#money 로 바꿀 예정, 아직 반영 전) · 개인정보 처리방침 URL · 계정 삭제 URL
- [x] 운영 review-login 배포 + 운영 비밀 값(12-24 코드 교체. App Store 심사 정보의 코드는 12-25 에 바꿈)
- [ ] Play 가족 정책 확인 항목(6절) — 13세 미만을 넣을 때만
