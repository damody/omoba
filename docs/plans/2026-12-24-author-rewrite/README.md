# 提交作者改寫（2026-12-24）

使用者 2026-12-24 發現這台機器的 git 身分被設成 `guangshang <guangshang5@msn.com>`，要求改成 `damody` 並強制推送。使用者選的範圍是四個倉庫都改、作者用 `damody <t1238142000@gmail.com>`、立刻做。

## 做了什麼

- 四個倉庫的 `master`（以及本機分支 `vfx-gen-2026-11-09`）裡，作者或提交者是 guangshang 的提交，全部改成 damody。其他作者的提交不動。
- 提交的檔案內容、訊息、時間都沒有變；變的只有作者、提交者，以及因此改變的提交編號。
- 主 repo 歷史裡記錄的 omfre、omfue、omb 子模組指標，一併換成對應的新編號。
- 改寫在另外的副本上做，逐提交驗證後才切換本機分支並強制推送。
- 四個倉庫的本機 git 身分已改成 damody，之後的新提交都是正確作者。

| 倉庫 | 改寫的提交 | 舊尖端 | 新尖端 |
|---|---:|---|---|
| omfre | 674（全部） | `4bc1d0b` | `a09244a` |
| omfue | 778 | `8deff792` | `39b3e3f9` |
| omb | 7 | `b5b5607` | `9cb28be` |
| omoba | 1,937 | `4014cf98` | `f93c863d` |

## 舊編號怎麼查

文件、狀態檔與提交訊息裡引用的舊編號，在遠端已經找不到。

- 對照表：本資料夾的 `omoba.tsv`、`omfre.tsv`、`omfue.tsv`、`omb.tsv`，每行是「舊編號、新編號」。
- 這台機器上舊歷史還在：每個倉庫都留了 `refs/backup/pre-author-rewrite/master`，所以 `git show <舊編號>` 在本機仍然查得到。
- 完整備份（bundle 檔）在 `D:\omoba\target\author-rewrite\backup\`。

## 還沒處理的

- 別台電腦上的 clone 要重新抓：`git fetch` 後 `git reset --hard origin/master`（先確認沒有未推送的工作）。
- 這台機器的全域 git 身分仍是 guangshang，只有這四個倉庫改了。其他倉庫（例如 `omoba_art`、`D:\ALICE_Old`）之後的提交仍會掛 guangshang。
- 遠端上其他分支沒有 guangshang 的提交，沒有動。

`rewrite.py`、`verify.py` 是這次用的改寫與驗證工具。
