/** The Copy button beside the Homebrew command. There is none before the release. */
const button = document.querySelector<HTMLElement>("[data-copy]");
const command = document.querySelector<HTMLElement>("[data-command]");
const status = document.querySelector<HTMLElement>("[data-copy-status]");

if (button && command && status) {
  const label = button.textContent;
  let timer = 0;
  button.addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText(command.textContent.trim());
    } catch {
      // The browser refused: leave the command selected, ready for ⌘C.
      window.getSelection()?.selectAllChildren(command);
      return;
    }
    const copied = button.dataset["copied"] ?? "";
    button.textContent = copied;
    status.textContent = copied;
    window.clearTimeout(timer);
    timer = window.setTimeout(() => {
      button.textContent = label;
      status.textContent = "";
    }, 2000);
  });
}

export {};
