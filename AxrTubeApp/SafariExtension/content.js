// Находит на странице YouTube номер ролика и просит открыть его в приложении.
// Сам скрипт страницы перейти по ссылке приложения не может: Safari требует касания.
const { pathname, searchParams } = new URL(location.href);
const id = searchParams.get("v") ?? pathname.split("/").filter(Boolean).pop();
if (/^[\w-]{11}$/.test(id ?? "")) browser.runtime.sendMessage({ video: id });
