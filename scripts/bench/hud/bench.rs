// Compiled by run.lua. Single-threaded, counting and timing in separate builds.
use std::{collections::HashSet, hint::black_box};
#[derive(Clone, Default)]
struct ScoreboardRow {
    team_id: u32,
    player_id: u32,
    kills: u32,
    deaths: u32,
    assists: u32,
    shutdown_bounty_gold: u32,
}
#[derive(Clone, Copy)]
struct Score {
    kills: u32,
    deaths: u32,
    assists: u32,
}
#[derive(Clone, Copy)]
struct FirstKill {
    killer_player: u32,
    victim_player: u32,
    bonus_gold: u32,
}
#[derive(Clone, Copy)]
struct ObjectiveNotice {
    kind: u32,
    team_id: u32,
    sequence: u64,
    remaining_secs: f32,
}
#[derive(PartialEq)]
enum MatchPhase {
    Playing,
    Finished,
    Warmup,
}
struct MobaHud {
    scoreboard: Option<Vec<ScoreboardRow>>,
    score: Option<Score>,
    player_id: u32,
    phase: MatchPhase,
    first_kill: Option<FirstKill>,
    objective_notice: Option<ObjectiveNotice>,
    respawn_remaining_secs: f32,
    recall_remaining_secs: f32,
    winner_team: u32,
}
impl MobaHud {
    fn elapsed_secs(&self) -> f32 {
        745.5
    }
    fn hero_alive(&self) -> bool {
        true
    }
}
#[cfg(count)]
#[path = "../../scripts/bench/heap.rs"]
mod heap;
macro_rules! marks {
    ($m:ident,$v:expr) => {
        $m::UnitMarks {
            segments: Some($m::Segments {
                label: "護層".into(),
                remaining: 9,
                total: 16,
                remaining_secs: $v,
            }),
            ..Default::default()
        }
    };
}
fn main() {
    let rows: Vec<_> = (1..=10)
        .map(|i| ScoreboardRow {
            player_id: i,
            team_id: 1 + (i - 1) / 5,
            kills: i,
            ..Default::default()
        })
        .collect();
    let mut hud = MobaHud {
        scoreboard: Some(rows.clone()),
        score: Some(Score {
            kills: 9,
            deaths: 1,
            assists: 7,
        }),
        player_id: 1,
        phase: MatchPhase::Playing,
        first_kill: None,
        objective_notice: None,
        respawn_remaining_secs: 0.,
        recall_remaining_secs: 0.,
        winner_team: 1,
    };
    for v in [
        f32::NAN,
        f32::INFINITY,
        f32::MAX,
        -1.,
        -0.,
        0.,
        0.1,
        999.5,
        1000.,
        86400.,
        86401.,
    ]
    .into_iter()
    .chain((0u32..20000).map(|i| f32::from_bits(i.wrapping_mul(2654435761))))
    {
        assert_eq!(before::clock(v), after::clock(v));
        assert_eq!(before::amount(v, v * 17.), after::amount(v, v * 17.));
        assert_eq!(
            marks!(before, v).segments_text(),
            marks!(after, v).segments_text()
        );
    }
    for n in 0..=12 {
        for mask in 0..1u32 << n {
            let mut r: Vec<_> = (0..n)
                .map(|i| ScoreboardRow {
                    player_id: i + 1,
                    team_id: 1 + ((mask >> i) & 1),
                    ..Default::default()
                })
                .collect();
            assert_eq!(before::valid_scoreboard(&r), after::valid_scoreboard(&r));
            if n > 2 {
                r[2].team_id = 3;
                assert_eq!(before::valid_scoreboard(&r), after::valid_scoreboard(&r));
            }
        }
    }
    for i in 0..32 {
        hud.scoreboard = (i & 1 != 0).then(|| rows.clone());
        hud.first_kill = (i & 2 != 0).then_some(FirstKill {
            killer_player: 1,
            victim_player: 6,
            bonus_gold: 100,
        });
        hud.objective_notice = (i & 4 != 0).then_some(ObjectiveNotice {
            kind: 1,
            team_id: 2,
            sequence: 1,
            remaining_secs: 2.,
        });
        hud.phase = match i >> 3 {
            1 => MatchPhase::Warmup,
            2 => MatchPhase::Finished,
            _ => MatchPhase::Playing,
        };
        assert_eq!(before::match_line(&hud), after::match_line(&hud));
    }
    hud.objective_notice = None;
    hud.first_kill = None;
    let hud = &hud;
    macro_rules! bench {
        ($m:ident) => {{
            let mark = marks!($m, 12.4);
            move || {
                for _ in 0..100_000 {
                    black_box($m::amount(black_box(1842.0), black_box(2568.0)));
                    black_box(black_box(&mark).segments_text());
                    black_box($m::match_line(black_box(hud)));
                }
            }
        }};
    }

    let old = bench!(before);
    let new = bench!(after);
    let runs: [&dyn Fn(); 2] = [&old, &new];
    #[cfg(count)]
    for run in runs {
        println!("alloc realloc peak {:?}", heap::measure(run));
    }
    #[cfg(not(count))]
    {
        for run in runs {
            run();
        }
        let mut times = [[0u128; 11]; 2];
        for i in 0..11 {
            for j in [i % 2, 1 - i % 2] {
                let start = std::time::Instant::now();
                runs[j]();
                times[j][i] = start.elapsed().as_nanos();
            }
        }
        for mut t in times {
            t.sort();
            println!("median ns {}", t[5]);
        }
    }
}
