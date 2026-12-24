# 武士刀第三批 visuals 動作列（刀列已先 land）：python -I vis38.py base.lua out.lua
import re,sys
s=open(sys.argv[1],encoding='utf-8',newline='').read().replace('\r\n','\n')
H=[('miyamoto_musashi','MiyamotoMusashi',{'c21_crescent_slash':'Crescent','c21_chain_breaker':'Chain','c21_two_heavens':'Twoheavens','c21_soaring_quake':'Soaring'})]
rows=[]
for h,Pc,ab in H:
    assert f"\n    {h}={{idle=" not in s, h
    P=f'Fh_{Pc}_R39';T='0.267,0.467,0,0.8'
    ex=','.join([f"attack_2={{'{P}AtkB2',false,{T}}}",f"attack_3={{'{P}AtkC2',false,{T}}}",f"critical_2={{'{P}Crit22',false,{T}}}",f"critical_3={{'{P}Crit32',false,{T}}}",f"death={{'{P}Death',false,4.5}}"]+[f"['ability_{a}']={{'{P}{c}A',false}}" for a,c in ab.items()])
    rows.append(f"    {h}={{idle='{P}Idle4',idle_2='{P}Idle6',idle_3='{P}Idle10',move='{P}Run4',hit='{P}Hit',cast='{P}CastA',cast_start=0,cast_end=0.8,\n"
                f"      attack='{P}AtkA2',critical='{P}Crit12',impact=0.267,contact=0.467,attack_start=0,attack_end=0.8,critical_impact=0.267,critical_contact=0.467,critical_start=0,critical_end=0.8,\n      extra={{{ex}}}}},\n")
i=s.index("\n    tachibana_dosetsu={idle=")+1;j=re.compile(r'\n    [a-z_]+=\{').search(s,i).start()+1;s=s[:j]+''.join(rows)+s[j:]
open(sys.argv[2],'w',encoding='utf-8',newline='').write(s.replace('\n','\r\n'));print('ok')
