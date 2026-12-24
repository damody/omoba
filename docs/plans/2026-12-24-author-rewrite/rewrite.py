"""把指定分支上掛舊作者的提交改成新作者，並可把根目錄的子模組指標換成新編號。

用法：
  python -I rewrite.py <bare git dir> <輸出對照檔> <ref> [<ref>...] [--gitlink 路徑=對照檔 ...]

只在 <bare git dir> 裡新增物件，不動任何 ref。輸出：
  <輸出對照檔>        每行「舊提交<TAB>新提交」（只列有變的）
  <輸出對照檔>.refs   每行「ref<TAB>舊尖端<TAB>新尖端」
提交的其餘內容（訊息、時間、編碼、其他標頭）逐位元組保留；被改寫的提交若有簽章會拿掉。
"""
import hashlib
import os
import subprocess
import sys
import zlib

OLD_EMAIL = b"<guangshang5@msn.com>"
NEW_IDENT = b"damody <t1238142000@gmail.com>"


def main():
    args = sys.argv[1:]
    gitdir, out = args[0], args[1]
    refs, links = [], {}
    i = 2
    while i < len(args):
        if args[i] == "--gitlink":
            path, mapfile = args[i + 1].split("=", 1)
            m = {}
            with open(mapfile, encoding="ascii") as f:
                for line in f:
                    a, b = line.split()
                    m[a] = b
            links[path.encode()] = m
            i += 2
        else:
            refs.append(args[i])
            i += 1

    def git(*a):
        return subprocess.run(["git", "--git-dir", gitdir, *a], check=True, capture_output=True).stdout

    tips = {r: git("rev-parse", r).decode().strip() for r in refs}
    order = git("rev-list", "--topo-order", "--reverse", *refs).decode().split()

    cat = subprocess.Popen(["git", "--git-dir", gitdir, "cat-file", "--batch"], stdin=subprocess.PIPE, stdout=subprocess.PIPE)

    def read(sha):
        cat.stdin.write(sha.encode() + b"\n")
        cat.stdin.flush()
        head = cat.stdout.readline().split()
        size = int(head[2])
        data = cat.stdout.read(size)
        cat.stdout.read(1)
        return head[1].decode(), data

    def write(kind, data):
        raw = kind.encode() + b" " + str(len(data)).encode() + b"\0" + data
        sha = hashlib.sha1(raw).hexdigest()
        d = os.path.join(gitdir, "objects", sha[:2])
        p = os.path.join(d, sha[2:])
        if not os.path.exists(p):
            os.makedirs(d, exist_ok=True)
            tmp = p + ".tmp%d" % os.getpid()
            with open(tmp, "wb") as f:
                f.write(zlib.compress(raw))
            os.replace(tmp, p)
        return sha

    tree_cache = {}

    def map_tree(tree):
        if not links:
            return tree
        if tree in tree_cache:
            return tree_cache[tree]
        _, data = read(tree)
        out_parts, pos, changed = [], 0, False
        while pos < len(data):
            sp = data.index(b" ", pos)
            nul = data.index(b"\0", sp)
            mode, name = data[pos:sp], data[sp + 1:nul]
            sha = data[nul + 1:nul + 21]
            pos = nul + 21
            if mode == b"160000" and name in links:
                new = links[name].get(sha.hex())
                if new:
                    sha = bytes.fromhex(new)
                    changed = True
            out_parts.append(mode + b" " + name + b"\0" + sha)
        new_tree = write("tree", b"".join(out_parts)) if changed else tree
        tree_cache[tree] = new_tree
        return new_tree

    mapping = {}
    stats = {"commits": len(order), "rewritten": 0, "ident": 0, "sig_dropped": 0, "tree_changed": 0}
    for old in order:
        _, data = read(old)
        head, sep, body = data.partition(b"\n\n")
        lines = head.split(b"\n")
        new_lines, changed, ident_changed, skipping_sig, has_sig = [], False, False, False, False
        for line in lines:
            if skipping_sig:
                if line.startswith(b" "):
                    continue
                skipping_sig = False
            if line.startswith(b"tree "):
                t = line[5:].decode()
                nt = map_tree(t)
                if nt != t:
                    changed = True
                    stats["tree_changed"] += 1
                new_lines.append(b"tree " + nt.encode())
            elif line.startswith(b"parent "):
                p = line[7:].decode()
                np = mapping.get(p, p)
                if np != p:
                    changed = True
                new_lines.append(b"parent " + np.encode())
            elif (line.startswith(b"author ") or line.startswith(b"committer ")) and OLD_EMAIL in line:
                key, rest = line.split(b" ", 1)
                tail = rest[rest.rindex(b">") + 1:]
                new_lines.append(key + b" " + NEW_IDENT + tail)
                changed = True
                ident_changed = True
            elif line.startswith(b"gpgsig"):
                has_sig = True
                new_lines.append(line)
            else:
                new_lines.append(line)
        if changed and has_sig:
            kept, skip = [], False
            for line in new_lines:
                if skip and line.startswith(b" "):
                    continue
                skip = False
                if line.startswith(b"gpgsig"):
                    skip = True
                    continue
                kept.append(line)
            new_lines = kept
            stats["sig_dropped"] += 1
        if changed:
            new = write("commit", b"\n".join(new_lines) + sep + body)
            mapping[old] = new
            stats["rewritten"] += 1
            if ident_changed:
                stats["ident"] += 1

    cat.stdin.close()
    cat.wait()
    with open(out, "w", encoding="ascii", newline="\n") as f:
        for old in order:
            if old in mapping:
                f.write(old + "\t" + mapping[old] + "\n")
    with open(out + ".refs", "w", encoding="ascii", newline="\n") as f:
        for r in refs:
            f.write(r + "\t" + tips[r] + "\t" + mapping.get(tips[r], tips[r]) + "\n")
    print(stats)
    for r in refs:
        print(r, tips[r], "->", mapping.get(tips[r], tips[r]))


main()
