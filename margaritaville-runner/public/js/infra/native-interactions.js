// Общая политика всех экранов: удержание управляет приложением, а не выделением
// страницы. Поля ввода сохраняют системное редактирование и буфер обмена.
export function isEditingTarget(target) {
  const element = target?.nodeType === 3 ? target.parentElement : target;
  if (!element?.closest) return false;
  return Boolean(element.closest("input, textarea") || element.isContentEditable);
}

export function installNativeInteractions(root = document) {
  const preventPageInteraction = (event) => {
    if (!isEditingTarget(event.target)) event.preventDefault();
  };
  for (const type of ["contextmenu", "selectstart", "dragstart"]) {
    root.addEventListener(type, preventPageInteraction, { capture: true });
  }
}
