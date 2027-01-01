//! Проба на настоящем звуке: `AXR_TALK="папка моделей|модель людей|звук f32" cargo test --release проба -- --nocapture`.

use crate::crowd::Crowd;
use crate::talk::Talk;

#[test]
fn проба_на_звуке() {
    let Ok(about) = std::env::var("AXR_TALK") else { return };
    let parts: Vec<&str> = about.split('|').collect();
    let sound: Vec<f32> = std::fs::read(parts[2]).unwrap().chunks_exact(4).map(|one| f32::from_le_bytes(one.try_into().unwrap())).collect();
    let languages = vec![("en".into(), "en-es-it-pt".into()), ("ru".into(), "en-ru-uk".into())];
    let mut talk = Talk::open(parts[0], languages, 900, Some(parts[1])).unwrap();
    assert!(talk.knows_people());
    let clock = std::time::Instant::now();
    for part in sound.chunks(2_560) {
        let news = talk.hear(part);
        let heard: Vec<&str> = news.lines().filter(|line| !line.starts_with("draft")).collect();
        if !heard.is_empty() { println!("{}", heard.join("\n")) }
        // Как в жизни, только вчетверо быстрее.
        std::thread::sleep(std::time::Duration::from_millis(40));
    }
    println!("{}", talk.hear(&[]));
    println!("за {:.1} с, звука {:.1} с", clock.elapsed().as_secs_f32(), sound.len() as f32 / 16_000.0);

    let mut crowd = Crowd::open(parts[1]).unwrap();
    let mut all = String::new();
    for part in sound.chunks(80_000).chain([&[][..]]) { all += &crowd.follow(part, 16_000).unwrap() }
    println!("{all}");
}
