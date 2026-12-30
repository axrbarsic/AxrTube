use std::collections::HashSet;
use std::fs;
use std::io::{Error, ErrorKind, Result};
use std::path::Path;

use adblock::Engine;
use adblock::lists::{FilterSet, ParseOptions, RuleTypes};
use adblock::request::Request;
use adblock::resources::{PermissionMask, Resource};
use serde_json::{Value, json};

/// Спискам Brave можно подставлять на страницы доверенные заплатки, остальным нельзя: так же решает и сам Brave.
const TRUSTED: &str = "brave-";

#[derive(Debug, PartialEq)]
pub enum Verdict {
    Pass,
    Block,
    /// Вместо рекламы страница получает пустышку, чтобы не сломаться: готовый адрес `data:`.
    Replace(String),
}

pub struct Shield {
    engine: Engine,
}

/// Все списки из папки: файлы `.txt`, порядок по имени.
pub(crate) fn lists(folder: &Path, debug: bool, rule_types: RuleTypes) -> Result<FilterSet> {
    let mut files: Vec<_> = fs::read_dir(folder)?.flatten().map(|one| one.path()).collect();
    files.retain(|one| one.extension().is_some_and(|kind| kind == "txt"));
    files.sort();
    if files.is_empty() {
        return Err(Error::new(ErrorKind::NotFound, "списков нет"));
    }
    let mut set = FilterSet::new(debug);
    for file in files {
        let name = file.file_name().unwrap_or_default().to_string_lossy().into_owned();
        let permissions = PermissionMask::from_bits(u8::from(name.starts_with(TRUSTED)));
        let text = String::from_utf8_lossy(&fs::read(&file)?).into_owned();
        set.add_filter_list(text, ParseOptions { rule_types, permissions, ..Default::default() });
    }
    Ok(set)
}

impl Shield {
    /// Собрать движок из списков. Дело нескольких секунд, поэтому итог сохраняют.
    pub fn build(folder: &Path) -> Result<Self> {
        let engine = Engine::new_with_filter_set(lists(folder, false, RuleTypes::All)?);
        Ok(Self { engine }.with_patches(folder))
    }

    pub fn save(&self, file: &Path) -> Result<()> {
        // Приложение могут закрыть посреди записи: готовый файл появляется сразу целиком.
        let draft = file.with_extension("part");
        fs::write(&draft, self.engine.serialize())?;
        fs::rename(draft, file)
    }

    pub fn open(folder: &Path, file: &Path) -> Result<Self> {
        let mut engine = Engine::default();
        engine
            .deserialize(&fs::read(file)?)
            .map_err(|why| Error::new(ErrorKind::InvalidData, format!("{why:?}")))?;
        Ok(Self { engine }.with_patches(folder))
    }

    /// Заплатки для страниц: без них движок работает, но реклама внутри плееров остаётся.
    fn with_patches(mut self, folder: &Path) -> Self {
        let patches: Option<Vec<Resource>> =
            fs::read(folder.join("resources.json")).ok().and_then(|text| serde_json::from_slice(&text).ok());
        if let Some(patches) = patches {
            self.engine.use_resources(patches);
        }
        self
    }

    pub fn check(&self, url: &str, page: &str, kind: &str) -> Verdict {
        let Ok(request) = Request::new(url, page, kind, "get") else { return Verdict::Pass };
        let answer = self.engine.check_network_request(&request);
        if !answer.should_block() {
            return Verdict::Pass;
        }
        answer.redirect.map_or(Verdict::Block, Verdict::Replace)
    }

    /// Что спрятать на странице и какие заплатки ей поставить.
    pub fn page(&self, url: &str) -> Value {
        let found = self.engine.url_cosmetic_resources(url);
        json!({
            "hide": found.hide_selectors,
            "rules": found.procedural_actions,
            "except": found.exceptions,
            "plain": found.generichide,
            "script": found.injected_script,
        })
    }

    /// Какие из встреченных на странице имён принадлежат рекламе.
    pub fn names(&self, about: &str) -> Value {
        let about: Value = serde_json::from_str(about).unwrap_or_default();
        let list = |key: &str| -> Vec<String> {
            about[key].as_array().into_iter().flatten().filter_map(|one| one.as_str().map(String::from)).collect()
        };
        let except: HashSet<String> = list("except").into_iter().collect();
        json!(self.engine.hidden_class_id_selectors(list("classes"), list("ids"), &except))
    }
}
