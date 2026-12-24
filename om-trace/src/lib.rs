//! 執行追蹤的埋點。沒開任何後端時，巨集不呼叫函式、不求值參數、不留字串。
//!
//! ```
//! fn draw(units: usize) {
//!     om_trace::scope!("畫面.繪製");          // 到這個區塊結束
//!     om_trace::counter!("單位數", units);
//! }
//! # draw(3);
//! ```
//!
//! 範圍不可以跨過 `.await`：非同步工作醒來時可能換了執行緒。

#[cfg(feature = "insights")]
mod insights;
#[cfg(feature = "perfetto")]
mod perfetto;
#[cfg(any(feature = "perfetto", feature = "insights"))]
#[doc(hidden)]
pub mod on;

/// 有沒有編進任何後端。
pub const COMPILED: bool = cfg!(any(feature = "perfetto", feature = "insights"));

/// 開始錄製；檔案放在環境變數 `OM_TRACE_DIR` 指的資料夾，沒設就不錄。回傳值要留到程式結束。
#[cfg(any(feature = "perfetto", feature = "insights"))]
#[macro_export]
macro_rules! session {
    ($app:expr) => { $crate::on::start_from_env($app) };
}
#[cfg(not(any(feature = "perfetto", feature = "insights")))]
#[macro_export]
macro_rules! session {
    ($app:expr) => { $crate::Off };
}

/// 從這裡到區塊結束是一個範圍。名稱是字串常數。
#[cfg(any(feature = "perfetto", feature = "insights"))]
#[macro_export]
macro_rules! scope {
    ($name:literal) => {
        static OM_TRACE_SITE: $crate::on::Site = $crate::on::Site::new($name, file!(), line!());
        let _om_trace_scope = $crate::on::scope(&OM_TRACE_SITE);
    };
}
#[cfg(not(any(feature = "perfetto", feature = "insights")))]
#[macro_export]
macro_rules! scope {
    ($name:literal) => {};
}

/// 一格畫面或一個 tick，從這裡到區塊結束。Unreal Insights 會另外列在畫面格的圖上。
#[cfg(any(feature = "perfetto", feature = "insights"))]
#[macro_export]
macro_rules! frame {
    ($name:literal) => {
        static OM_TRACE_FRAME_SITE: $crate::on::Site = $crate::on::Site::new($name, file!(), line!());
        let _om_trace_frame = $crate::on::frame(&OM_TRACE_FRAME_SITE);
    };
}
#[cfg(not(any(feature = "perfetto", feature = "insights")))]
#[macro_export]
macro_rules! frame {
    ($name:literal) => {};
}

/// 整個函式是一個範圍，名稱是「模組::函式」。
#[cfg(any(feature = "perfetto", feature = "insights"))]
#[macro_export]
macro_rules! function {
    () => {
        let _om_trace_scope = {
            fn here() {}
            fn name_of<T>(_: T) -> &'static str { std::any::type_name::<T>() }
            let name = name_of(here);
            $crate::on::scope_named(name.strip_suffix("::here").unwrap_or(name))
        };
    };
}
#[cfg(not(any(feature = "perfetto", feature = "insights")))]
#[macro_export]
macro_rules! function {
    () => {};
}

/// 數值隨時間的變化。
#[cfg(any(feature = "perfetto", feature = "insights"))]
#[macro_export]
macro_rules! counter {
    ($name:literal, $value:expr) => {
        if $crate::on::enabled() {
            static COUNTER: $crate::on::Counter = $crate::on::Counter::new($name);
            COUNTER.set($value as f64);
        }
    };
}
#[cfg(not(any(feature = "perfetto", feature = "insights")))]
#[macro_export]
macro_rules! counter {
    // 只檢查型別，不求值；沒有這行，只給埋點用的變數在關閉時會有警告。
    ($name:literal, $value:expr) => { if false { let _ = $value as f64; } };
}

/// 一個時間點。
#[cfg(any(feature = "perfetto", feature = "insights"))]
#[macro_export]
macro_rules! instant {
    ($name:literal) => { $crate::on::instant($name) };
}
#[cfg(not(any(feature = "perfetto", feature = "insights")))]
#[macro_export]
macro_rules! instant {
    ($name:literal) => {};
}

/// 替目前的執行緒命名。用 `std::thread::Builder::name` 取過名字的不用再叫。
#[cfg(any(feature = "perfetto", feature = "insights"))]
#[macro_export]
macro_rules! thread_name {
    ($name:expr) => { $crate::on::thread_name($name) };
}
#[cfg(not(any(feature = "perfetto", feature = "insights")))]
#[macro_export]
macro_rules! thread_name {
    ($name:expr) => {};
}

/// 給「做完一段才知道名稱」的分段計時：每次 [`Laps::lap`] 把上一次到現在記成一段，畫在自己的軌道上。
/// 和既有的 `PhaseClock`、`StepClock` 並排用，不取代它們。
#[cfg(any(feature = "perfetto", feature = "insights"))]
pub use on::Laps;
#[cfg(not(any(feature = "perfetto", feature = "insights")))]
pub struct Laps;
#[cfg(not(any(feature = "perfetto", feature = "insights")))]
impl Laps {
    #[inline(always)]
    pub const fn start(_track: &'static str) -> Self { Self }
    #[inline(always)]
    pub fn restart(&mut self) {}
    #[inline(always)]
    pub fn lap(&mut self, _name: &str) {}
}

/// 顯示卡各段的時間。顯示卡與處理器的時鐘不同，位置是推估的，長度是量到的。
#[cfg(any(feature = "perfetto", feature = "insights"))]
pub use on::GpuTrack;
#[cfg(not(any(feature = "perfetto", feature = "insights")))]
pub struct GpuTrack;
#[cfg(not(any(feature = "perfetto", feature = "insights")))]
impl GpuTrack {
    #[inline(always)]
    pub const fn new(_name: &'static str) -> Self { Self }
    #[inline(always)]
    pub fn passes<'a>(&mut self, _passes: impl Iterator<Item = (&'a str, u64, u64)>) {}
}

#[cfg(not(any(feature = "perfetto", feature = "insights")))]
#[doc(hidden)]
pub struct Off;
