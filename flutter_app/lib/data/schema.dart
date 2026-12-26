import 'package:powersync/powersync.dart';

/// 기기 안 SQLite 스키마(PowerSync). 열 이름은 Supabase 테이블(supabase/migrations)과 같다.
///
/// - 금액·환율은 Decimal 문자열(TEXT)로 저장한다(부동소수 오차 방지). 서버에서는 numeric.
/// - 날짜는 day_number(1970-01-01부터 일수, INTEGER).
/// - id 열은 PowerSync가 자동으로 만든다(TEXT UUID).
/// - PowerSync 테이블은 뷰라서 UNIQUE 같은 제약이 없다 → 중복은 앱이 정리한다(고정 지출 등).
/// - localOnly 테이블은 서버와 동기화하지 않는다(사진 파일 경로, 이 기기가 받아 온 환율).
const schema = Schema([
  Table('households', [
    Column.text('name'),
    Column.text('base_currency'),
    Column.text('owner_id'),
    Column.text('created_at'),
    Column.text('updated_at'),
  ]),
  // 가계부 구성원(서버가 관리, 기기는 받기만). id = '<household_id>:<user_id>'
  Table('household_members', [
    Column.text('household_id'),
    Column.text('user_id'),
    Column.text('role'),
  ]),
  Table('account_groups', [
    Column.text('household_id'),
    Column.text('name'),
    Column.integer('sort_order'),
    Column.text('updated_at'),
  ]),
  Table('accounts', [
    Column.text('household_id'),
    Column.text('group_id'),
    Column.text('name'),
    Column.text('kind'),
    Column.text('currency'),
    Column.text('opening_balance'),
    Column.text('visibility'),
    Column.text('owner_id'),
    Column.integer('is_hidden'),
    Column.integer('sort_order'),
    Column.text('payment_account_id'),
    Column.integer('pay_day'),
    Column.integer('close_day'),
    Column.integer('auto_pay_after'),
    Column.text('created_at'),
    Column.text('updated_at'),
  ], indexes: [
    Index('accounts_household', [IndexedColumn('household_id')]),
  ]),
  Table('categories', [
    Column.text('household_id'),
    Column.text('parent_id'),
    Column.text('name'),
    Column.text('kind'),
    Column.integer('sort_order'),
    Column.text('updated_at'),
  ]),
  Table('import_batches', [
    Column.text('household_id'),
    Column.text('file_name'),
    Column.integer('row_count'),
    Column.text('created_by'),
    Column.text('created_at'),
  ]),
  Table('recurring_rules', [
    Column.text('household_id'),
    Column.text('account_id'),
    Column.text('category_id'),
    Column.text('content'),
    Column.text('kind'),
    Column.text('amount'),
    Column.integer('day_of_month'),
    Column.integer('start_day_number'),
    Column.integer('end_day_number'),
    Column.integer('last_generated_day_number'),
    Column.integer('is_active'),
    Column.text('memo'),
    Column.text('created_at'),
    Column.text('updated_at'),
  ]),
  Table('transactions', [
    Column.text('household_id'),
    Column.text('account_id'),
    Column.text('counter_account_id'),
    Column.text('category_id'),
    Column.text('import_batch_id'),
    Column.integer('day_number'),
    Column.text('kind'),
    Column.text('amount'),
    Column.text('incoming_amount'),
    Column.text('content'),
    Column.text('memo'),
    Column.text('tags'),
    Column.text('recurring_key'),
    Column.text('source_message'),
    Column.text('pending_cancel_message'),
    Column.text('settled_by'),
    Column.text('quoted_rate'),
    Column.text('quoted_rate_unit'),
    Column.text('fee_for'),
    Column.integer('refund_pending'),
    Column.text('original_amount'),
    Column.text('original_currency'),
    Column.integer('billing_pending'),
    Column.text('created_by'),
    Column.text('created_at'),
    Column.text('updated_at'),
  ], indexes: [
    Index('transactions_day', [IndexedColumn('household_id'), IndexedColumn('day_number')]),
    Index('transactions_account', [IndexedColumn('account_id')]),
    Index('transactions_counter', [IndexedColumn('counter_account_id')]),
    Index('transactions_settled', [IndexedColumn('settled_by')]),
  ]),
  Table('attachments', [
    Column.text('household_id'),
    Column.text('transaction_id'),
    Column.text('storage_path'),
    Column.text('thumb_path'),
    Column.integer('is_receipt'),
    Column.integer('sort_order'),
    Column.text('created_at'),
  ], indexes: [
    Index('attachments_transaction', [IndexedColumn('transaction_id')]),
  ]),
  Table('budgets', [
    Column.text('household_id'),
    Column.text('category_id'),
    Column.integer('year_month_key'),
    Column.text('amount'),
    Column.text('updated_at'),
  ]),
  // 수동 환율(가족 공유). 서버의 공통 환율(household_id null)도 이 테이블로 내려온다.
  Table('exchange_rates', [
    Column.text('household_id'),
    Column.integer('day_number'),
    Column.text('base'),
    Column.text('quote'),
    Column.text('rate'),
    Column.text('source'),
    Column.text('fetched_at'),
  ]),
  // 이 기기가 환율 API에서 받아 온 환율(동기화 안 함).
  Table.localOnly('fetched_rates', [
    Column.integer('day_number'),
    Column.text('base'),
    Column.text('quote'),
    Column.text('rate'),
    Column.text('source'),
    Column.text('fetched_at'),
  ]),
  // 첨부 사진의 이 기기 파일 경로(attachments.id 와 같은 id).
  // uploaded: 1 = 서버 저장소에 올렸거나 서버에서 받은 사진. 없거나 0 = 아직 올리지 않음(PhotoSync 가 올린다).
  Table.localOnly('attachment_files', [
    Column.text('image_path'),
    Column.text('thumb_path'),
    Column.integer('uploaded'),
  ]),
  // 서버가 거부한 변경(권한·제약). 버리지 않고 남겨 둔다(문의 대응·복구용). op: put·patch·delete, data: 올리려던 값(JSON).
  Table.localOnly('rejected_uploads', [
    Column.text('table_name'),
    Column.text('row_id'),
    Column.text('op'),
    Column.text('data'),
    Column.text('code'),
    Column.text('message'),
    Column.text('created_at'),
  ]),
  // 가계부 초기화로 지운 기록(이 기기에만, 30일). data: 표 이름 → 지운 행들(JSON). 로그아웃하면 함께 지워진다.
  Table.localOnly('reset_backups', [
    Column.text('household_id'),
    Column.integer('transaction_count'),
    Column.text('data'),
    Column.text('created_at'),
  ]),
]);
