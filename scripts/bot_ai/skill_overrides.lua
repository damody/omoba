-- 技能傷害表的人工覆寫：整列取代 skill_table.lua 算出來的結果；寫 false 表示這招不列入。
-- 一列是 {damage={每級 {固定值, 力量, 敏捷, 智力, 攻擊力, 目標最大血量}}, stun_ms={}, root_ms={}, attack={}, ultimate=false}。
return {
  -- 鉤子只會打中一次；文件用每 0.05 秒檢查一次的迴圈寫，靜態估算會多算。
  c08_kite_chain={damage={{80,0,0,0,0,0},{160,0,0,0,0,0},{240,0,0,0,0,0},{320,0,0,0,0,0}},stun_ms={1800,1800,1800,1800},
    root_ms={0,0,0,0},attack={0,0,0,0},ultimate=false},
}
