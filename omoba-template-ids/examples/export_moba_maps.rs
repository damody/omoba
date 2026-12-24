//! Writes the validated MOBA maps of a Lua content root as a development map file (`OMB_DEV_MAP`,
//! omoba-core/src/runtime/dev_map.rs). Called by scripts/map_reload.lua.
//!
//!   export_moba_maps <scripts/lua_data> <out.json>
fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let [root, out] = args.as_slice() else {
        eprintln!("usage: export_moba_maps <lua content root> <out.json>");
        std::process::exit(2);
    };
    let result = omoba_template_ids::runtime_content::export_moba_maps(root.as_ref()).and_then(|(maps, hash)| {
        std::fs::write(out, format!("{{\"schema\":\"omoba-dev-map/1\",\"hash\":\"{hash}\",\"maps\":{maps}}}")).map_err(|error| error.to_string())?;
        println!("{hash}");
        Ok(())
    });
    if let Err(error) = result {
        eprintln!("{error}");
        std::process::exit(1);
    }
}
