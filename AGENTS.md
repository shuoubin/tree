# Workspace Rules

## Git & Branching Workflow
- 远程仓库：https://github.com/shuoubin/tree （`origin`: `git@github.com:shuoubin/tree.git`），主分支为 `main`。
- **每次修改完代码后**（确认测试/编译通过后），都必须自动提交（`git commit`），若在特性/工作分支开发则合并到 `main` 分支，并推送（`git push origin main`）至远程仓库，确保远程 `main` 分支始终保持最新可用代码。
