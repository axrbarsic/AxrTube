use std::fs;
use std::path::PathBuf;

use axr_shield::{Shield, Verdict, rules};
use serde_json::json;

const LIST: &str = "\
||ads.example^
@@||ads.example/player.js$domain=kino.org
||track.example^$script,redirect=noop.js
##.banner-top
kino.org###promo
kino.org#@#.banner-top
kino.org##+js(set-constant, ads, false)
kino.org##.row:has-text(Реклама)
kino.org##+js(noeval, 7)
";

/// Наш набор списков во временной папке.
fn folder(name: &str) -> PathBuf {
    let folder = std::env::temp_dir().join(format!("axr-shield-{name}-{}", std::process::id()));
    fs::create_dir_all(&folder).unwrap();
    fs::write(folder.join("brave-1.txt"), LIST).unwrap();
    let noop = json!([
        {"name": "noop.js", "aliases": ["noopjs"], "kind": {"mime": "application/javascript"}, "content": "KCgpPT57fSkoKQ=="},
        {"name": "set-constant.js", "aliases": [], "kind": "template", "content": "c2V0KCd7ezF9fScsICd7ezJ9fScp"}
    ]);
    fs::write(folder.join("resources.json"), noop.to_string()).unwrap();
    // Набор uBlock Origin: заплатка-функция и то, что ей нужно.
    let more = json!([
        {"name": "safe.fn", "aliases": [], "kind": {"mime": "application/javascript"}, "content": "ZnVuY3Rpb24gc2FmZSgpIHt9"},
        {"name": "noeval.js", "aliases": [], "kind": {"mime": "application/javascript"}, "content": "ZnVuY3Rpb24gbm9ldmFsKGEpIHsgc2FmZSgpOyB9", "dependencies": ["safe.fn"]}
    ]);
    fs::write(folder.join("patches.json"), more.to_string()).unwrap();
    folder
}

#[test]
fn requests_are_judged_and_survive_saving() {
    let folder = folder("judge");
    Shield::build(&folder).unwrap().save(&folder.join("engine.dat")).unwrap();
    let shield = Shield::open(&folder, &folder.join("engine.dat")).unwrap();
    let check = |url: &str, page: &str, kind: &str| shield.check(url, page, kind);
    assert_eq!(check("https://ads.example/a.png", "https://a.org/", "image"), Verdict::Block);
    assert_eq!(check("https://ads.example/player.js", "https://kino.org/1", "script"), Verdict::Pass);
    assert_eq!(check("https://a.org/film.mp4", "https://a.org/", "media"), Verdict::Pass);
    assert_eq!(check("не адрес", "", "image"), Verdict::Pass);
    let Verdict::Replace(data) = check("https://track.example/t.js", "https://a.org/", "script") else { panic!("нужна пустышка") };
    assert!(data.starts_with("data:application/javascript;base64,"));
    fs::remove_dir_all(folder).unwrap();
}

#[test]
fn page_is_cleaned_with_exceptions() {
    let folder = folder("page");
    let shield = Shield::build(&folder).unwrap();
    let page = shield.page("https://kino.org/film");
    assert_eq!(page["hide"], json!(["#promo"]));
    let script = page["script"].as_str().unwrap();
    for part in ["ads", "function safe()", "noeval(\"7\")", "scriptletGlobals"] {
        assert!(script.contains(part), "{part}: {script}");
    }
    assert_eq!(shield.page("https://a.org/")["script"], "", "лишнего на чужие страницы не ставим");
    assert!(page["rules"][0].as_str().unwrap().contains("has-text"));
    let ask = |except: &serde_json::Value| shield.names(&json!({"classes": ["banner-top", "x"], "ids": [], "except": except}).to_string());
    assert_eq!(ask(&json!([])), json!([".banner-top"]));
    assert_eq!(ask(&page["except"]), json!([]), "на этом сайте просили не прятать");
    fs::remove_dir_all(folder).unwrap();
}

#[test]
fn iphone_rules_keep_exceptions_in_every_part() {
    let folder = folder("rules");
    fs::write(folder.join("other.txt"), "||one.example^\n||two.example^\n||three.example^\n").unwrap();
    let parts = rules(&folder, 4).unwrap();
    assert!(parts.len() > 1);
    for part in &parts {
        assert!(part.contains("ignore-previous-rules") && part.contains("ads"), "{part}");
        assert!(serde_json::from_str::<Vec<serde_json::Value>>(part).unwrap().len() <= 4);
    }
    assert!(!parts.concat().contains("banner-top"), "прятать умеет сам движок, с исключениями");
    fs::remove_dir_all(folder).unwrap();
}
