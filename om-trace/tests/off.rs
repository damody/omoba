#![cfg(not(any(feature = "perfetto", feature = "insights")))]
//! 關閉時：參數不求值，型別不占空間。

#[test]
fn arguments_are_never_evaluated() {
    fn boom() -> u32 { panic!("關閉時不該求值") }
    let only_for_tracing = 3;
    let _session = om_trace::session!({ boom(); "app" });
    om_trace::function!();
    om_trace::scope!("範圍");
    om_trace::frame!("畫面");
    om_trace::counter!("數值", boom());
    om_trace::counter!("變數", only_for_tracing);
    om_trace::instant!("時間點");
    om_trace::thread_name!({ boom(); "執行緒" });
    assert!(!om_trace::COMPILED);
}

#[test]
fn helpers_take_no_space() {
    assert_eq!(size_of::<om_trace::Laps>() + size_of::<om_trace::GpuTrack>(), 0);
}
