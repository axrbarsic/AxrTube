/// Часть защиты от рекламы внутри страницы: прячет пустые места и блоки, которые сеть не выдала.
/// Решает движок, а страница только спрашивает его о своих именах. Одна на iPhone и Android.
const pageGuard =
    r'''
(() => {
  const apple = window.webkit && webkit.messageHandlers && webkit.messageHandlers.axrShield, robot = window.axrShield;
  if (!apple && !robot || !/^http/.test(location.protocol)) return;
  let turn = 0;
  const waiting = new Map();
  if (robot) {
    robot.onmessage = ({data}) => {
      const {id, back} = JSON.parse(data), done = waiting.get(id);
      waiting.delete(id);
      if (done) done(back);
    };
    try { delete window.axrShield; } catch (_) {}
  }
  const ask = async (about) => {
    if (apple) return JSON.parse(await apple.postMessage(JSON.stringify(about)) || 'null');
    return new Promise((done) => {
      waiting.set(++turn, done);
      robot.postMessage(JSON.stringify({...about, id: turn}));
    });
  };

  const sheet = new CSSStyleSheet();
  const wear = () => {
    // Часть сайтов свои стили ставит вместо чужих.
    if (!document.adoptedStyleSheets.includes(sheet)) document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
  };
  const dress = (names, look = 'display:none!important') => {
    for (const name of names) try { sheet.insertRule(`${name}{${look}}`, sheet.cssRules.length); } catch (_) {}
    wear();
  };
'''
    '$_rules$_names})();\n';

/// Правила, которые одним стилем не выразить: «блок, внутри которого написано „Реклама“».
const _rules = r'''
  const exam = (text) => {
    const at = /^\/(.*)\/([a-z]*)$/s.exec(text);
    if (!at) return (words) => words.includes(text);
    const like = new RegExp(at[1], at[2]);
    return (words) => like.test(words);
  };
  const styled = (one, text, part) => {
    const [, name, wanted] = /^([^:]+):\s*(.*)$/s.exec(text) || [];
    return !!name && exam(wanted)(getComputedStyle(one, part).getPropertyValue(name.trim()));
  };
  const steps = {
    'css-selector': (all, text, isFirst) => all.flatMap((one) =>
      isFirst ? [...document.querySelectorAll(text)] : /^\s*[>+~]/.test(text)
        ? [...one.parentNode.querySelectorAll(`:scope ${text}`)].filter((next) => /^\s*>/.test(text) ? next.parentNode === one : true)
        : [...one.querySelectorAll(text), ...(one.matches(text) ? [one] : [])]),
    'has-text': (all, text) => all.filter((one) => exam(text)(one.textContent)),
    'min-text-length': (all, text) => all.filter((one) => one.textContent.length >= Number(text)),
    'matches-css': (all, text) => all.filter((one) => styled(one, text)),
    'matches-css-before': (all, text) => all.filter((one) => styled(one, text, '::before')),
    'matches-css-after': (all, text) => all.filter((one) => styled(one, text, '::after')),
    'matches-path': (all, text) => exam(text)(location.pathname + location.search) ? all : [],
    'matches-attr': (all, text) => {
      const [name, value] = text.split('=').map((part) => part.replace(/^"|"$/g, ''));
      const isName = exam(name), isValue = value === undefined ? () => true : exam(value);
      return all.filter((one) => [...one.attributes].some((mark) => (mark.name === name || name[0] === '/' && isName(mark.name)) && isValue(mark.value)));
    },
    'upward': (all, text) => all.map((one) => {
      if (!/^\d+$/.test(text)) return one.parentElement && one.parentElement.closest(text);
      for (let left = Number(text); one && left > 0; left--) one = one.parentElement;
      return one;
    }).filter(Boolean),
    'xpath': (all, text) => all.flatMap((one) => {
      const found = document.evaluate(text, one, null, XPathResult.ORDERED_NODE_SNAPSHOT_TYPE, null), list = [];
      for (let place = 0; place < found.snapshotLength; place++) list.push(found.snapshotItem(place));
      return list.filter((next) => next.nodeType === 1);
    }),
  };
  const deeds = {
    'remove': (one) => one.remove(),
    'style': (one, text) => { one.style.cssText += ';' + text; },
    'remove-attr': (one, text) => one.removeAttribute(text),
    'remove-class': (one, text) => one.classList.remove(text),
  };
  let rules = [];
  const tidy = () => {
    for (const {selector, action} of rules) {
      try {
        let all = [document];
        selector.forEach(({type, arg}, place) => {
          if (place === 0 && type !== 'css-selector') all = [...document.querySelectorAll('*')];
          all = steps[type](all, String(arg), place === 0);
        });
        for (const one of all) {
          if (action) deeds[action.type](one, action.arg);
          else one.style.setProperty('display', 'none', 'important');
        }
      } catch (_) {}
    }
  };
''';

/// Имена, встреченные на странице: движок скажет, какие из них принадлежат рекламе.
const _names = r'''
  const known = new Set();
  let classes = [], ids = [], except = [], isPlain = false, isPlanned = false;
  const meet = (one) => {
    if (one.id && !known.has('#' + one.id)) { known.add('#' + one.id); ids.push(one.id); }
    for (const name of one.classList || []) if (!known.has(name)) { known.add(name); classes.push(name); }
  };
  const look = (root) => {
    if (root.nodeType !== 1) return;
    meet(root);
    for (const one of root.querySelectorAll('[class],[id]')) meet(one);
  };
  const work = async () => {
    isPlanned = false;
    if (rules.length) tidy();
    if (isPlain || !classes.length && !ids.length) return;
    const about = {what: 'names', classes, ids, except};
    classes = [];
    ids = [];
    const found = await ask(about);
    if (found && found.length) dress(found);
  };
  const plan = (soon) => {
    if (isPlanned) return;
    isPlanned = true;
    setTimeout(work, soon ? 0 : 250);
  };

  ask({what: 'page', url: location.href}).then((page) => {
    if (!page) return;
    except = page.except || [];
    isPlain = !!page.plain;
    rules = (page.rules || []).map((one) => { try { return JSON.parse(one); } catch (_) { return null; } })
      .filter((one) => one && one.selector.every(({type}) => steps[type]) && (!one.action || deeds[one.action.type]));
    dress(page.hide || []);
    look(document.documentElement);
    plan(true);
    addEventListener('DOMContentLoaded', () => plan(true));
    new MutationObserver((news) => {
      for (const one of news) {
        if (one.type === 'attributes') meet(one.target);
        else one.addedNodes.forEach(look);
      }
      if (rules.length || classes.length || ids.length) plan();
    }).observe(document, {childList: true, subtree: true, attributes: true, attributeFilter: ['class', 'id']});
  }).catch(() => {});
''';
