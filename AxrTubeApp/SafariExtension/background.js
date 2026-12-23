// Открывает ролик в AxrTube вместо вкладки.
browser.runtime.onMessage.addListener(({ video }, { tab }) => {
  if (video && tab?.id !== undefined) browser.tabs.update(tab.id, { url: `axrtube://video/${video}` });
});
