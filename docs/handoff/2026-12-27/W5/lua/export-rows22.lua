-- Text-only isolated candidate. No changes to input-0458 or to the retained binary.
local d='target/codex-night-1226/W5/'
local file=d..'input-0458/client/crates/om-game/src/session/trial.rs'
local layout=d..'trial-input/omfre/crates/om-widgets/src/layout.rs'
local sha=dofile('scripts/site/sha256.lua').hex
local read=require('tools.lua.lib.path').read
local src=read(file,true)
assert(sha(src)=='38eb3189259fea258b5a456de0d23cff819feedae90ad0c034f86fd73eab0229')
assert(sha(read(layout,true))=='0619ed19314d6c4e67d038595a889e88615effc4bcc4f8c5ce4daccdda3b3055')
local insert=[=[
        // Capture the layout just used for the pixels. Keep player aliases out of the receipt.
        let mut unique = std::collections::BTreeSet::new();
        for n in &v.nodes {
            let Some(tag) = n.node.tag.as_deref() else { continue };
            if !(matches!(tag, "result.scroll" | "result.table" | "result.totals")
                || tag.starts_with("score.") || tag.starts_with("totals.") || tag.starts_with("name."))
            {
                continue;
            }
            check(unique.insert(tag), "duplicate result tag")?;
            let (r, c) = (n.rect, n.clip);
            let mut entry = json!({"visible":n.visible, "enabled":n.enabled,
                "rect":[r.x,r.y,r.w,r.h], "clip":[c.x,c.y,c.w,c.h]});
            if let Some((id, column)) = tag.strip_prefix("totals.").and_then(|s| s.split_once('.')) {
                if matches!(column, "0" | "1" | "2") && n.visible {
                    check(roster.iter().any(|p| p.to_string() == id), "unknown result player")?;
                    let digits = v.text(tag).ok_or("missing cell")?;
                    check(!digits.is_empty() && digits.len() <= 13
                        && digits.bytes().all(|b| b.is_ascii_digit() || b == b','), "missing number")?;
                    entry["text"] = json!(digits);
                }
            }
            nodes[tag] = entry;
        }
        check(v.shown("result.scroll"), "missing result scroll")?;
        for id in &roster {
            let table = if page == Page::Damage { "totals" } else { "score" };
            check(v.shown(&format!("{table}.{id}")), "missing result row")?;
        }
]=]
local needle='        if page == Page::Damage {'
local index=assert(src:find(needle,1,true))
assert(not src:find(needle,index+1,true))
local candidate=src:sub(1,index-1)..insert..src:sub(index)
assert(candidate:find('let pixels = s.game.shot()',1,true)<index and index<candidate:find('write_evidence_png(',1,true))
assert(candidate:sub(1,index-1)..candidate:sub(index+#insert)==src)
if ...=='source'then return candidate end
print('isolated text only',#insert,sha(candidate))
