import Foundation

/// V1: 행마다 직전잔액 + 입금 − 출금 == 행 잔액. 깨지면 명세서에 거래가 빠진 것이다.
public struct ChainBreak: Hashable, Sendable {
    public var fileName: String
    public var rowID: Int
    public var day: LocalDay
    public var expected: Decimal
    public var actual: Decimal
    /// actual − expected. 음수면 빠진 출금, 양수면 빠진 입금.
    public var gap: Decimal { actual - expected }
}

/// V2: 연속한 두 명세서 사이의 공백.
public struct StatementGap: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// 기간을 덮는 명세서가 없다 → 그 기간 명세서를 받으면 해결.
        case missingFile
        /// 기간은 덮는데 행이 없다 → 은행 문의 필요.
        case statementDefect
    }

    public var kind: Kind
    public var afterFile: String
    public var beforeFile: String
    public var from: LocalDay
    public var to: LocalDay
    /// 뒤 기초잔액 − 앞 기말잔액.
    public var jump: Decimal
}

/// V3: 이미 올린 거래번호와 비교한 결과.
public struct DuplicateCheck: Hashable, Sendable {
    public var fileName: String
    public var newCount: Int
    public var duplicateCount: Int
    public var isFullDuplicate: Bool { newCount == 0 && duplicateCount > 0 }
}

public enum StatementValidator {
    public static func chainBreaks(_ statement: BankStatement) -> [ChainBreak] {
        var breaks: [ChainBreak] = []
        var previous = statement.opening
        for row in statement.rows {
            let expected = previous + row.deposit - row.withdrawal
            if let actual = row.balance {
                if actual != expected {
                    breaks.append(ChainBreak(fileName: statement.fileName, rowID: row.id, day: row.postedDay,
                                             expected: expected, actual: actual))
                }
                previous = actual  // 다음 행은 은행 잔액에서 다시 시작해 깨진 곳만 짚는다
            } else {
                previous = expected
            }
        }
        return breaks
    }

    /// 명세서들을 기간 순으로 놓고 앞 기말잔액 == 뒤 기초잔액인지 본다.
    public static func gaps(_ statements: [BankStatement]) -> [StatementGap] {
        let sorted = statements.filter { $0.firstDay != nil }.sorted { $0.firstDay! < $1.firstDay! }
        var result: [StatementGap] = []
        for (a, b) in zip(sorted, sorted.dropFirst()) where a.closing != b.opening {
            let from = (a.declaredPeriod?.upperBound ?? a.lastDay!)
            let to = (b.declaredPeriod?.lowerBound ?? b.firstDay!)
            // 앞 파일이 주장한 기간과 뒤 파일 기간이 이어져 있으면(빈 날이 없으면) 파일은 있는데 행이 빠진 것.
            let covered = a.declaredPeriod != nil && b.declaredPeriod != nil && to <= from.adding(days: 1)
            result.append(StatementGap(kind: covered ? .statementDefect : .missingFile, afterFile: a.fileName,
                                       beforeFile: b.fileName, from: a.lastDay!, to: b.firstDay!,
                                       jump: b.opening - a.closing))
        }
        return result
    }

    /// 거래번호가 없는 행은 날짜·금액·내용으로 키를 만든다.
    public static func rowKey(_ row: StatementRow) -> String {
        row.reference.isEmpty ? "\(row.postedDay.iso)|\(row.withdrawal)|\(row.deposit)|\(row.detail)" : row.reference
    }

    public static func duplicates(_ statement: BankStatement, known: Set<String>) -> DuplicateCheck {
        let keys = statement.rows.map(rowKey)
        let dup = keys.filter(known.contains).count
        return DuplicateCheck(fileName: statement.fileName, newCount: keys.count - dup, duplicateCount: dup)
    }
}
