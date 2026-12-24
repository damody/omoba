import subprocess, sys
gitdir, mapfile, links = sys.argv[1], sys.argv[2], sys.argv[3:]
def git(*a): return subprocess.run(["git","--git-dir",gitdir,*a],check=True,capture_output=True).stdout.decode("utf-8","replace")
pairs=[l.split() for l in open(mapfile)]
olds=[p[0] for p in pairs]; news=[p[1] for p in pairs]
fmt="%H%x01%T%x01%an <%ae>%x01%cn <%ce>%x01%at %ct%x01%P%x01%B%x02"
def info(shas):
    out={}
    for i in range(0,len(shas),400):
        txt=git("show","-s","--format="+fmt,*shas[i:i+400])
        for rec in txt.split("\x02"):
            rec=rec.lstrip("\n")
            if not rec: continue
            f=rec.split("\x01"); out[f[0]]=f[1:]
    return out
io,inn=info(olds),info(news)
m=dict(pairs); bad=0; tree_diff=0; ident=0
for o,n in pairs:
    a,b=io[o],inn[n]
    if a[3]!=b[3] or a[5]!=b[5]: bad+=1; print("時間或訊息不同",o,n)
    if [m.get(p,p) for p in a[4].split()]!=b[4].split(): bad+=1; print("父提交對不上",o,n)
    if "guangshang" in b[1] or "guangshang" in b[2]: bad+=1; print("仍是舊作者",n)
    for k in (1,2):
        if a[k]!=b[k]:
            if "guangshang5@msn.com" not in a[k] or b[k]!="damody <t1238142000@gmail.com>": bad+=1; print("作者改錯",o,a[k],b[k])
    if a[1]!=b[1]: ident+=1
    if a[0]!=b[0]:
        tree_diff+=1
        if not links: bad+=1; print("樹不同",o,n)
if links and tree_diff:
    # 樹不同的只能差在子模組指標
    import itertools
    cnt=0
    for o,n in pairs:
        if io[o][0]!=inn[n][0]:
            d=git("diff-tree","--name-only",io[o][0],inn[n][0]).split()
            if not set(d)<=set(links): bad+=1; print("樹差異超出子模組",o,d)
            cnt+=1
print("pairs",len(pairs),"author_changed",ident,"tree_diff",tree_diff,"bad",bad)
