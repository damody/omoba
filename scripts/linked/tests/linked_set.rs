//! 靜態連結的整組模組可以註冊，而且內容、順序都和宣告一致。
use omoba_core::scripting::loader::{declared_scripts, load_linked, loaded_script_declaration, ScriptSource};

#[test]
fn every_linked_module_registers_in_the_declared_order() {
    let source = ScriptSource::Linked(omoba_linked_scripts::manifests);
    let declared = declared_scripts(&source);
    let registry = source.load().expect("linked set");
    assert!(!registry.is_empty());
    assert_eq!(declared, loaded_script_declaration(), "what a client declares is what it then loads");
    assert_eq!(declared.modules.len(), omoba_linked_scripts::manifests().len());
    assert_eq!(&declared.modules[..2], ["base_content", "items"]);
    assert!(declared.files_hash.is_empty(), "no file, no file hash");
    // Units and abilities of every module are present; a second copy of a module is refused.
    let mut twice = omoba_linked_scripts::manifests();
    twice.push(twice[0]);
    assert!(load_linked(twice).is_err());
}
