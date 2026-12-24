-- omfre_accept_alice 的測試；不出圖、不呼叫 om-fx 與 ffmpeg。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/../?.lua;'..package.path
local b=require('_bootstrap')
local path=b.lib('path')
local M=require('omfre_accept_alice')

-- 判斷：雜湊相同就是沒變，變了看最明顯的那一塊；照片換過、沒核可過、少圖都要講出來。
local old={effect='A/NS_X',verdict='相符',photo='p',black='b',gray='g'}
local near={black={1,1.05},gray={1,1}}
local function judge(now,peak,was,far) return M.judge(was==nil and old or was or nil,now,peak or {},far) end
assert(judge{photo='p',black='b',gray='g'}=='沒變')
assert(judge({photo='p',black='b2',gray='g'},{black=M.LOOK-0.1})=='微小')
local both={photo='p',black='b2',gray='g2'}
assert(judge(both,{black=1,gray=M.LOOK},nil,near)=='一樣近')
assert(judge(both,{black=1,gray=M.ANYWAY},nil,near)=='要看','變很多就要看，即使一樣近')
assert(judge(both,{black=1,gray=M.LOOK},nil,{black={1,1.2},gray={1,1}})=='要看','離 Unreal 更遠')
assert(judge(both,{black=1,gray=M.LOOK})=='要看','不知道離多遠時不能當成一樣近')
assert(M.farther(0.01,0.05) and not M.farther(0.01,0.03) and not M.farther(5,5.4) and M.farther(5,5.6))
assert(judge({photo='p',black='b2',gray='g'},{})=='要看','算不出差多少時不能當成沒事')
assert(judge{photo='q',black='b',gray='g'}=='照片換過')
assert(judge{photo='p',black='b'}=='出不了圖')
assert(judge({photo='p',black='b',gray='g'},{},false)=='未核可')

-- 名單檔：可以是一行一個，也可以是抽查用的「類別<Tab>路徑<Tab>備註」。
local names=M.read_names('網格\tDecompiled/A/NS_X\t5\r\n# 註解\nDecompiled/B/NS_Y\n')
assert(#names==2 and names[1]=='Decompiled/A/NS_X' and names[2]=='Decompiled/B/NS_Y')

-- 判定檔：短名稱要唯一，寫錯名稱或判定都要停下來。
local known={'A/NS_X','B/NS_Y','C/NS_Y'}
local rows=M.match_verdicts('# 說明\nNS_X\t相符\nB/NS_Y\t小差異\t偏亮\n',known)
assert(#rows==2 and rows[1].effect=='A/NS_X' and rows[1].note=='' and rows[2].effect=='B/NS_Y' and rows[2].note=='偏亮')
for text,reason in pairs{['NS_Y\t相符']='兩個特效',['NS_X\t還好']='不認得的判定',['NS_Z\t相符']='沒有出過圖',['NS_X 相符']='每行要是'} do
  local ok,why=pcall(M.match_verdicts,text,known)
  assert(not ok and why:find(reason,1,true),text)
end

-- 紀錄檔寫出去再讀回來要一樣，而且照名稱排。
local file=path.join(b.root,'target',('omfre-accept-alice-test-%d-%d'):format(os.time(),math.random(1000,99999)),'verdicts.tsv')
assert(#M.read_verdicts(file)==0)
M.write_verdicts(file,{{effect='B/NS_Y',verdict='小差異',note='有\t跳格',photo='1'},{effect='A/NS_X',verdict='相符',gray='9'}})
local back=M.read_verdicts(file)
assert(#back==2 and back[1].effect=='A/NS_X' and back[1].gray=='9' and back[1].photo=='' and back[2].note=='有 跳格' and back[2].photo=='1')

local mean,peak=M.stats('frame:0\nlavfi.signalstats.YMIN=0\nlavfi.signalstats.YAVG=0.52\nlavfi.signalstats.YMAX=31\n')
assert(mean==0.52 and peak==31 and M.stats('')==nil)

local options=M.parse{'--only','NS_X','--om-fx-arg','--cutouts','--om-fx-arg','D:/x','--jobs','2','--reuse'}
assert(options.only=='NS_X' and options.extra[2]=='D:/x' and options.jobs==2 and options.reuse and options.out==M.DEFAULTS.out)
assert(not pcall(M.parse,{'--jobs','0'}) and not pcall(M.parse,{'--jobs','9'}) and not pcall(M.parse,{'--nope'}) and not pcall(M.parse,{'--only'}))
print('omfre_accept_alice 測試通過')
