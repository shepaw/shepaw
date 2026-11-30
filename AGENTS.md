# 协作约定（给所有 agent）

## 改代码前先开 worktree

**在这个仓库里写任何代码之前，先开一个自己的 git worktree，不要在共用的主工作树上改。**

多个 agent 并行开发，主工作树是共用的：写文件会撞上别人的在途编辑，
提交时也容易把别人的在途工作一起卷进去。

```bash
cd /Users/edenzou/workspace/shepaw/shepaw
# 然后调用 EnterWorktree
```

`worktree.baseRef` 已设成 `head`——这个仓库**没有 remote**，默认的 `fresh` 会失败。

注意这个仓库是作为 gitlink 挂在外层 `shepaw` 仓库里的，**没有 `.gitmodules`**，
所以在外层开 worktree 时它的行为取决于外层配置；改 App 代码就直接在这里开。

确实要在主树改：设 `SHEPAW_MAIN_TREE_OK=1`。`.claude/` 和 `CLAUDE.md`/`AGENTS.md` 是豁免的。

## worktree 里跑 App

在 worktree 根目录联调时，用 `SHEPAW_BIN` 指定本机 Hub 二进制；只测 App 与测 CLI worktree 里改过的主机，路径不同。约定与示例见外层仓库 [`../AGENTS.md` 的「worktree 里本地跑 App / 主机」](../AGENTS.md)。

```bash
export SHEPAW_BIN="$HOME/workspace/shepaw/shepaw-cli/target/debug/shepaw" && flutter run -d macos
```
