//! 加入對局時比對雙方 script 的規則（omfre 計畫第 9.1 節第一步「方案丙」）。
//!
//! - `FileHash`（開發用選項）：整組 script DLL 的檔案 SHA-256 必須相同。只有同平台、動態載入、
//!   同一次建置的二進位才會相等；重播檔與開發用熱替換也用這個雜湊。
//! - `ContentVersion`（預設）：比對模組名清單（含順序）、內容目錄身分、[`SCRIPT_BEHAVIOR_VERSION`]。
//!   與平台、編譯器輸出無關，靜態連結的用戶端（Android）也能加入。程式是否真的相同由對局中的
//!   逐 tick 檢查點發現（client runtime 的 `divergence`）。
//!
//! 用戶端不論模式都宣告兩組資料，由伺服器決定比哪一組，並在 `TeamGameStart.script_handshake`
//! 回覆自己用的模式。伺服器以環境變數 [`SCRIPT_HANDSHAKE_ENV`] 選擇。

use crate::game_proto::JoinRequest;

/// script 行為版本。改動任何 script 模組（`scripts/` 下會編進 DLL 的程式）的行為就要加一；
/// `scripts/check_script_version.lua` 會在原始碼有變更而這個數字沒變時警告。
pub const SCRIPT_BEHAVIOR_VERSION: u32 = 16;

/// 伺服器端選擇握手模式的環境變數：`file-hash` 或 `content-version`。
pub const SCRIPT_HANDSHAKE_ENV: &str = "OMB_SCRIPT_HANDSHAKE";

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub enum ScriptHandshake {
    FileHash,
    #[default]
    ContentVersion,
}

impl ScriptHandshake {
    /// 未設定或空字串是預設值；看不懂的值是錯誤，不默默退回預設。
    pub fn parse(value: Option<&str>) -> Result<Self, String> {
        match value.map(str::trim) {
            None | Some("") => Ok(Self::default()),
            Some("file-hash") => Ok(Self::FileHash),
            Some("content-version") => Ok(Self::ContentVersion),
            Some(other) => Err(format!("{SCRIPT_HANDSHAKE_ENV}={other}: expected file-hash or content-version")),
        }
    }

    pub fn from_env() -> Result<Self, String> {
        let value = std::env::var_os(SCRIPT_HANDSHAKE_ENV);
        Self::parse(value.as_ref().map(|value| value.to_string_lossy()).as_deref())
    }

    /// `TeamGameStart.script_handshake`；0 也是舊伺服器的值。
    pub fn wire(self) -> u32 {
        match self {
            Self::FileHash => 0,
            Self::ContentVersion => 1,
        }
    }

    pub fn is_content_version_wire(value: u32) -> bool {
        value == Self::ContentVersion.wire()
    }
}

/// 一方載入（或將要載入）的 script 身分。
#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct ScriptDeclaration {
    /// 整組檔案雜湊；沒有檔案（靜態連結、程序內測試）時是空字串。
    pub files_hash: String,
    /// 模組名，依載入順序（技能依這個順序註冊，順序不同就不是同一組）。
    pub modules: Vec<String>,
    /// 內容目錄的資料雜湊（`CONTENT_CATALOG_DATA_HASH`）。
    pub content: String,
    pub version: u32,
}

impl ScriptDeclaration {
    pub fn new(files_hash: String, modules: Vec<String>) -> Self {
        Self {
            files_hash,
            modules,
            content: omoba_template_ids::CONTENT_CATALOG_DATA_HASH.to_owned(),
            version: SCRIPT_BEHAVIOR_VERSION,
        }
    }

    pub fn stamp(self, request: &mut JoinRequest) {
        request.script_modules_hash = self.files_hash;
        request.script_module_ids = self.modules;
        request.script_content_hash = self.content;
        request.script_behavior_version = self.version;
    }
}

/// 拒絕加入的原因。`code` 只含可列印 ASCII、最多 64 位元組，會原樣送給用戶端；`detail` 只寫 log。
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct ScriptMismatch {
    pub code: String,
    pub detail: String,
}

impl std::fmt::Display for ScriptMismatch {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{} ({})", self.code, self.detail)
    }
}

/// 伺服器端比對。`own` 是伺服器實際載入的 script。
pub fn check_join(mode: ScriptHandshake, request: &JoinRequest, own: &ScriptDeclaration) -> Result<(), ScriptMismatch> {
    let refuse = |code: String, detail: String| Err(ScriptMismatch { code, detail });
    match mode {
        ScriptHandshake::FileHash => {
            if request.script_modules_hash != own.files_hash {
                return refuse(
                    "SCRIPT_MODULES_HASH_MISMATCH".into(),
                    format!("client {:?}, authority {:?}", request.script_modules_hash, own.files_hash),
                );
            }
        }
        ScriptHandshake::ContentVersion => {
            // 內容先比：內容不同時模組清單與版本號多半也不同，但「內容版本不同」才是原因。
            if request.script_content_hash != own.content {
                return refuse(
                    "SCRIPT_CONTENT_MISMATCH".into(),
                    format!("client content {:?}, authority {:?}", request.script_content_hash, own.content),
                );
            }
            if request.script_behavior_version != own.version {
                return refuse(
                    format!("SCRIPT_VERSION_MISMATCH:client={},server={}", request.script_behavior_version, own.version),
                    "rebuild the older side".into(),
                );
            }
            if request.script_module_ids != own.modules {
                return refuse("SCRIPT_MODULE_LIST_MISMATCH".into(), module_difference(&request.script_module_ids, &own.modules));
            }
        }
    }
    Ok(())
}

fn module_difference(client: &[String], own: &[String]) -> String {
    let only = |left: &[String], right: &[String]| -> Vec<String> {
        left.iter().filter(|module| !right.contains(module)).take(8).cloned().collect()
    };
    let (missing, extra) = (only(own, client), only(client, own));
    if missing.is_empty() && extra.is_empty() {
        return "same modules in another load order".into();
    }
    format!("client has {} modules, authority {}; client lacks {missing:?}, only client has {extra:?}", client.len(), own.len())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn own() -> ScriptDeclaration {
        ScriptDeclaration::new("a".repeat(64), vec!["base_content".into(), "items".into(), "hero_a02".into()])
    }
    fn request(declaration: ScriptDeclaration) -> JoinRequest {
        let mut request = JoinRequest::default();
        declaration.stamp(&mut request);
        request
    }

    #[test]
    fn mode_defaults_to_the_content_version_and_refuses_unknown_values() {
        assert_eq!(ScriptHandshake::parse(None), Ok(ScriptHandshake::ContentVersion));
        assert_eq!(ScriptHandshake::parse(Some(" ")), Ok(ScriptHandshake::ContentVersion));
        assert_eq!(ScriptHandshake::parse(Some("file-hash")), Ok(ScriptHandshake::FileHash));
        assert_eq!(ScriptHandshake::parse(Some("content-version")), Ok(ScriptHandshake::ContentVersion));
        assert!(ScriptHandshake::parse(Some("off")).is_err());
        assert_eq!(ScriptHandshake::FileHash.wire(), 0);
        assert!(ScriptHandshake::is_content_version_wire(1) && !ScriptHandshake::is_content_version_wire(0));
    }

    #[test]
    fn file_hash_mode_compares_only_the_set_hash() {
        let own = own();
        let mode = ScriptHandshake::FileHash;
        // A client from before these fields existed.
        let old = JoinRequest { script_modules_hash: own.files_hash.clone(), ..Default::default() };
        assert_eq!(check_join(mode, &old, &own), Ok(()));
        let linked = request(ScriptDeclaration { files_hash: String::new(), ..own.clone() });
        assert_eq!(check_join(mode, &linked, &own).unwrap_err().code, "SCRIPT_MODULES_HASH_MISMATCH");
        // An authority with no DLL (in-process tests) accepts only a client with none.
        let none = ScriptDeclaration::new(String::new(), Vec::new());
        assert_eq!(check_join(mode, &JoinRequest::default(), &none), Ok(()));
        assert!(check_join(mode, &old, &none).is_err());
    }

    #[test]
    fn content_version_mode_ignores_files_and_names_each_difference() {
        let own = own();
        let mode = ScriptHandshake::ContentVersion;
        let refused = |declaration: ScriptDeclaration| check_join(mode, &request(declaration), &own).unwrap_err();
        assert_eq!(check_join(mode, &request(ScriptDeclaration { files_hash: String::new(), ..own.clone() }), &own), Ok(()));
        assert_eq!(refused(ScriptDeclaration { content: "x".into(), ..own.clone() }).code, "SCRIPT_CONTENT_MISMATCH");
        let version = refused(ScriptDeclaration { version: own.version + 1, ..own.clone() });
        assert_eq!(version.code, format!("SCRIPT_VERSION_MISMATCH:client={},server={}", own.version + 1, own.version));
        assert!(version.code.len() <= 64 && version.code.bytes().all(|byte| byte.is_ascii_graphic()));
        let missing = refused(ScriptDeclaration { modules: own.modules[..2].to_vec(), ..own.clone() });
        assert_eq!(missing.code, "SCRIPT_MODULE_LIST_MISMATCH");
        assert!(missing.detail.contains("hero_a02"), "{}", missing.detail);
        let reordered = refused(ScriptDeclaration { modules: own.modules.iter().rev().cloned().collect(), ..own.clone() });
        assert!(reordered.detail.contains("order"), "{}", reordered.detail);
        // A client that declares nothing (from before these fields) never passes.
        assert!(check_join(mode, &JoinRequest { script_modules_hash: own.files_hash.clone(), ..Default::default() }, &own).is_err());
    }
}
