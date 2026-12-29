import Foundation

// MARK: - Storage abstraction

/// Simple synchronous storage boundary used by `AppStore`.
/// The shipping app uses `PostgresStore`; unit tests use `InMemoryStateStore`
/// or the dedicated `shuzhi_test` database.
public protocol StateStorage: AnyObject {
    var displayName: String { get }
    func load() throws -> PersistedState?
    func save(_ state: PersistedState) throws
}

public enum StorageError: LocalizedError {
    case dockerNotFound
    case containerUnavailable
    case testDatabaseOnly
    case commandFailed(String)
    case decodeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .dockerNotFound:
            return "找不到 docker 命令。请先安装并启动 Docker Desktop。"
        case .containerUnavailable:
            return "PostgreSQL 容器 shuzhi-postgres 不可用。请先运行 ./scripts/db_up.sh。"
        case .testDatabaseOnly:
            return "只允许对测试数据库 shuzhi_test 执行测试清理。"
        case .commandFailed(let message):
            return "PostgreSQL 命令失败：\(message)"
        case .decodeFailed(let message):
            return "PostgreSQL 中的数据无法解析：\(message)"
        }
    }
}

// MARK: - In-memory store (unit tests)

public final class InMemoryStateStore: StateStorage {
    private var state: PersistedState?

    public var displayName: String { "内存测试存储" }

    public init(initial: PersistedState? = nil) {
        self.state = initial
    }

    public func load() throws -> PersistedState? {
        state
    }

    public func save(_ state: PersistedState) throws {
        self.state = state
    }
}

// MARK: - PostgreSQL store

public enum PostgresConfig {
    public static let containerName = "shuzhi-postgres"
    public static let username = "shuzhi"
    public static let password = "shuzhi_local"
    public static let host = "127.0.0.1"
    public static let port = 54329

    /// The database the app uses for your real data.
    public static let userDatabase = "shuzhi"
    /// Tests and demo/screenshot data live in a completely separate database.
    public static let testDatabase = "shuzhi_test"

    /// Host directory bind-mounted to /var/lib/postgresql/data.
    public static let hostDataDirectory = "/Users/ldh/data/tree"
}

/// Stores the complete local state as one JSONB document in PostgreSQL.
///
/// The app talks to the server through `docker exec ... psql` (no third-party
/// Swift driver / network dependency). The server is the local Docker
/// container started by `docker-compose.yml`; data files are mounted at
/// `/Users/ldh/data/tree` on this Mac.
public final class PostgresStore: StateStorage {
    public let databaseName: String
    public let containerName: String

    private let username: String
    private let password: String
    private let dockerExecutable: String?
    private var schemaReady = false

    public static let userDatabase = PostgresConfig.userDatabase
    public static let testDatabase = PostgresConfig.testDatabase

    public var displayName: String {
        "PostgreSQL · 数据库 \(databaseName) · 容器 \(containerName)"
    }

    public init(
        databaseName: String = PostgresConfig.userDatabase,
        containerName: String = PostgresConfig.containerName,
        username: String = PostgresConfig.username,
        password: String = PostgresConfig.password
    ) {
        self.databaseName = databaseName
        self.containerName = containerName
        self.username = username
        self.password = password
        self.dockerExecutable = Self.locateDocker()
    }

    /// True when the separate test database can be reached. Used by tests.
    public static func isTestDatabaseAvailable() -> Bool {
        (try? PostgresStore(databaseName: testDatabase).load()) != nil
    }

    /// Launches Docker Desktop in the background if needed and starts the
    /// PostgreSQL container. Safe to call off the main thread so the UI stays
    /// responsive right after a Mac reboot.
    public static func ensureServiceRunningInBackground(
        containerName: String = PostgresConfig.containerName,
        databaseName: String = PostgresConfig.userDatabase,
        username: String = PostgresConfig.username,
        password: String = PostgresConfig.password
    ) -> Bool {
        guard let docker = locateDocker() else { return false }

        func execDocker(_ args: [String]) -> (status: Int32, output: String) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: docker)
            process.arguments = args
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin:" + (env["PATH"] ?? "")
            env["PGPASSWORD"] = password
            process.environment = env
            let out = Pipe()
            process.standardOutput = out
            process.standardError = Pipe()
            do {
                try process.run()
            } catch {
                return (-1, "")
            }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(data: data, encoding: .utf8) ?? "")
        }

        // 1. Ensure Docker daemon is running (auto-launch Docker.app after reboot).
        if execDocker(["info"]).status != 0 {
            if FileManager.default.fileExists(atPath: "/Applications/Docker.app") {
                let openProc = Process()
                openProc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                openProc.arguments = ["-g", "-j", "-a", "Docker"]
                try? openProc.run()
                openProc.waitUntilExit()

                var daemonUp = false
                for _ in 0..<45 {
                    if execDocker(["info"]).status == 0 {
                        daemonUp = true
                        break
                    }
                    Thread.sleep(forTimeInterval: 1.0)
                }
                if !daemonUp { return false }
            } else {
                return false
            }
        }

        // 2. Ensure the shuzhi-postgres container is running.
        let inspect = execDocker(["inspect", "-f", "{{.State.Running}}", containerName])
        guard inspect.status == 0 else { return false }
        if inspect.output.trimmingCharacters(in: .whitespacesAndNewlines) != "true" {
            _ = execDocker(["start", containerName])
        }

        // 3. Wait for PostgreSQL inside the container to accept connections.
        for _ in 0..<25 {
            let ready = execDocker(["exec", containerName, "pg_isready", "-U", username, "-d", databaseName])
            if ready.status == 0 && ready.output.contains("accepting connections") {
                return true
            }
            Thread.sleep(forTimeInterval: 0.6)
        }
        return false
    }

    // MARK: StateStorage

    public func load() throws -> PersistedState? {
        try ensureReady()
        let output = try psql("SELECT payload::text FROM tree_state WHERE id = 1;")
        let text = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text != "NULL" else { return nil }

        guard let data = text.data(using: .utf8) else {
            throw StorageError.decodeFailed("不是有效的 UTF-8")
        }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .secondsSince1970
            return try decoder.decode(PersistedState.self, from: data)
        } catch {
            throw StorageError.decodeFailed(error.localizedDescription)
        }
    }

    public func save(_ state: PersistedState) throws {
        try ensureReady()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        let data = try encoder.encode(state)
        guard let json = String(data: data, encoding: .utf8) else {
            throw StorageError.commandFailed("状态无法编码为 UTF-8")
        }
        let escaped = json.replacingOccurrences(of: "'", with: "''")
        let sql = """
        INSERT INTO tree_state (id, payload, updated_at)
        VALUES (1, '\(escaped)'::jsonb, now())
        ON CONFLICT (id) DO UPDATE
        SET payload = EXCLUDED.payload, updated_at = now();
        """
        _ = try psql(sql)
    }

    /// Only the test database may be reset. This keeps real user data safe.
    public func resetForTesting() throws {
        guard databaseName == Self.testDatabase else {
            throw StorageError.testDatabaseOnly
        }
        try ensureReady()
        _ = try psql("DELETE FROM tree_state;")
    }

    // MARK: Setup / transport

    private func ensureReady() throws {
        if schemaReady { return }
        try ensureContainerRunning()
        _ = try psql(Self.schemaSQL)
        schemaReady = true
    }

    private func ensureContainerRunning() throws {
        guard dockerExecutable != nil else {
            throw StorageError.dockerNotFound
        }

        let inspect = try? runDocker(["inspect", "-f", "{{.State.Running}}", containerName])
        let running = inspect?.trimmingCharacters(in: .whitespacesAndNewlines) == "true"
        if running { return }

        // Container may exist but have been stopped after a reboot / Docker restart.
        if inspect != nil {
            _ = try? runDocker(["start", containerName])
            for _ in 0..<24 {
                if let output = try? runDocker([
                    "exec", containerName, "pg_isready", "-U", username, "-d", databaseName
                ]), output.contains("accepting connections") {
                    return
                }
                Thread.sleep(forTimeInterval: 0.5)
            }
        }
        throw StorageError.containerUnavailable
    }

    private func psql(_ sql: String) throws -> String {
        guard let docker = dockerExecutable else {
            throw StorageError.dockerNotFound
        }
        let args = [
            "exec", containerName, "psql",
            "-X", "-q", "-A", "-t",
            "-v", "ON_ERROR_STOP=1",
            "-U", username, "-d", databaseName,
            "-c", sql
        ]
        return try runDocker(args, dockerPath: docker)
    }

    private func runDocker(_ arguments: [String], dockerPath: String? = nil) throws -> String {
        guard let docker = dockerPath ?? dockerExecutable else {
            throw StorageError.dockerNotFound
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: docker)
        process.arguments = arguments

        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin:"
            + (environment["PATH"] ?? "")
        environment["PGPASSWORD"] = password
        process.environment = environment

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        do {
            try process.run()
        } catch {
            throw StorageError.commandFailed(error.localizedDescription)
        }

        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let out = String(data: outData, encoding: .utf8) ?? ""
        let err = String(data: errData, encoding: .utf8) ?? ""
        if process.terminationStatus != 0 {
            let message = err.trimmingCharacters(in: .whitespacesAndNewlines)
            throw StorageError.commandFailed(message.isEmpty ? "docker 退出码 \(process.terminationStatus)" : message)
        }
        return out
    }

    private static func locateDocker() -> String? {
        let candidates = [
            "/usr/local/bin/docker",
            "/opt/homebrew/bin/docker",
            "/Applications/Docker.app/Contents/Resources/bin/docker",
            "/usr/bin/docker"
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static let schemaSQL = """
    CREATE TABLE IF NOT EXISTS tree_state (
        id smallint PRIMARY KEY CHECK (id = 1),
        payload jsonb NOT NULL,
        updated_at timestamptz NOT NULL DEFAULT now()
    );
    CREATE OR REPLACE VIEW tree_tasks AS
    SELECT
        (t->>'title') AS title,
        COALESCE((t->>'completedPomodoros')::int, 0) AS completed_branches,
        COALESCE((t->>'estimatedPomodoros')::int, 0) AS estimated_branches,
        (t->>'isCompleted')::boolean AS is_completed,
        (t->>'minutesPerBranch')::int AS minutes_per_branch
    FROM tree_state, jsonb_array_elements(tree_state.payload->'tasks') AS t
    WHERE tree_state.id = 1;
    CREATE OR REPLACE VIEW tree_records AS
    SELECT
        (r->>'taskTitle') AS task_title,
        (r->>'actualSeconds')::int AS actual_seconds,
        (r->>'completed')::boolean AS completed,
        to_timestamp((r->>'endedAt')::double precision) AS ended_at
    FROM tree_state, jsonb_array_elements(tree_state.payload->'records') AS r
    WHERE tree_state.id = 1;
    CREATE OR REPLACE VIEW tree_notes AS
    SELECT
        (n->>'title') AS title,
        (n->>'kind') AS kind,
        (n->>'mood') AS mood,
        COALESCE((n->>'isPinned')::boolean, false) AS is_pinned,
        COALESCE((n->>'isTrashed')::boolean, false) AS is_trashed,
        to_timestamp((n->>'entryDate')::double precision) AS entry_date,
        to_timestamp((n->>'updatedAt')::double precision) AS updated_at
    FROM tree_state, jsonb_array_elements(COALESCE(tree_state.payload->'notes', '[]'::jsonb)) AS n
    WHERE tree_state.id = 1;
    """
}
