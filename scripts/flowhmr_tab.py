# FlowHMR 烘入取樣表：起、命中、迄三格 → 25 格表（命中在第 14 格），給 compose.py 用。
# 巡檢 12-21：影片格→動補格漏乘 1.25 出過兩次，改成由工具換算，不靠人記。
#   --src-frame S C E   原片（影片）格號；工具讀原片 fps，換成動補格（30fps）
#   --mocap-frame S C E 已經是動補格號（明確指定才用）
#   --clip NAME         片名，讀 target/flowhmr/videos/NAME.mp4 取 fps 與長度
# 檢查：起<命中<迄、迄不超出長度、命中不落在整招最後 15%，不符就印原因、exit 1，不輸出表。
import sys, argparse, cv2

ap = argparse.ArgumentParser()
g = ap.add_mutually_exclusive_group(required=True)
g.add_argument('--src-frame', nargs=3, type=int, metavar=('S', 'C', 'E'))
g.add_argument('--mocap-frame', nargs=3, type=int, metavar=('S', 'C', 'E'))
ap.add_argument('--clip', required=True)
a = ap.parse_args()

v = cv2.VideoCapture(f'target/flowhmr/videos/{a.clip}.mp4')
n, fps = v.get(7), v.get(5)
if not n or not fps:
    sys.exit(f'flowhmr_tab: 讀不到 target/flowhmr/videos/{a.clip}.mp4')
nf = int(round(n / fps * 30)) + 1  # 與 prep.sh 的動補格數算法一致
if a.src_frame:
    s, c, e = (int(round(x * 30 / fps)) for x in a.src_frame)
    print(f'flowhmr_tab: 原片 {a.src_frame} @ {fps:.3f}fps → 動補 {s} {c} {e}（共 {nf} 格）', file=sys.stderr)
else:
    s, c, e = a.mocap_frame
    print(f'flowhmr_tab: 動補 {s} {c} {e}（共 {nf} 格）', file=sys.stderr)
err = []
if not (0 <= s < c < e): err.append(f'需 0<=起<命中<迄，得 {s} {c} {e}')
if e > nf - 1: err.append(f'迄 {e} 超出長度（最後一格 {nf - 1}）')
if c > 0.85 * (nf - 1): err.append(f'命中 {c} 落在整招最後 15%（>{0.85 * (nf - 1):.0f}），多半是格號沒換算')
if err:
    sys.exit('flowhmr_tab 不烘：' + '；'.join(err))

pre = [-52, -44, -37, -30, -24, -18, -14, -10, -7, -5, -4, -3, -2, -1, 0]; post = [2, 4, 7, 10, 14, 18, 23, 28, 33, 38]
A = [round(c + o / 52 * (c - s)) for o in pre]; B = [round(c + o / 38 * (e - c)) for o in post]
for i in range(13, -1, -1): A[i] = min(A[i], A[i + 1] - 1)
last = c
for i in range(len(B)): B[i] = max(B[i], last + 1); last = B[i]
print(','.join(map(str, A + B)))
