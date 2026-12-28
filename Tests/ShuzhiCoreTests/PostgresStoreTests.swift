import Foundation
import Testing
@testable import ShuzhiCore

/// Integration tests target ONLY the separate `shuzhi_test` database inside
/// the local `shuzhi-postgres` Docker container. The user database (`shuzhi`)
/// is never modified by tests. If the database is not running these tests are
/// harmless no-ops; run `scripts/db_up.sh` first to exercise them.
@Suite("PostgreSQL storage")
@MainActor
struct PostgresStoreTests {
    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    private var testDatabaseAvailable: Bool {
        PostgresStore.isTestDatabaseAvailable()
    }

    @Test func savesAndReloadsStateFromTestDatabase() throws {
        guard testDatabaseAvailable else { return }
        let storage = PostgresStore(databaseName: PostgresStore.testDatabase)
        try storage.resetForTesting()
        defer { try? storage.resetForTesting() }

        let first = AppStore(storage: storage, tickerEnabled: false, launchDate: base)
        let task = first.addTask(
            title: "PostgreSQL 测试任务",
            estimatedPomodoros: 2,
            minutesPerBranch: 30
        )!
        #expect(first.startFocus(taskID: task.id, at: base))
        first.tick(at: base.addingTimeInterval(1801))
        #expect(first.timer.phase == .shortBreak)
        #expect(first.records.count == 1)
        #expect(first.storageError == nil)

        let second = AppStore(
            storage: PostgresStore(databaseName: PostgresStore.testDatabase),
            tickerEnabled: false,
            launchDate: base.addingTimeInterval(2000)
        )
        #expect(second.storageError == nil)
        #expect(second.tasks.count == 1)
        #expect(second.tasks.first?.title == "PostgreSQL 测试任务")
        #expect(second.tasks.first?.minutesPerBranch == 30)
        #expect(second.tasks.first?.completedPomodoros == 1)
        #expect(second.records.count == 1)
        #expect(second.completedBranches == 1)
    }

    @Test func testResetRefusesUserDatabase() {
        let userStorage = PostgresStore(databaseName: PostgresStore.userDatabase)
        #expect(throws: StorageError.self) {
            try userStorage.resetForTesting()
        }
    }
}
