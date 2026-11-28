// テストは (名前, 失敗時のメッセージを返す関数) で登録する。
// 対象のファイルがまだないブランチでも動くよう、ファイルごとに logic-tests.sh が選んで組み込む。
@MainActor let allTests: [LogicTest] = registeredTests
