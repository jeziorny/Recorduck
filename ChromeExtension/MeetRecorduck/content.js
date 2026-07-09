(() => {
  if (window.__recorduckMeetLauncherLoaded) {
    return;
  }
  window.__recorduckMeetLauncherLoaded = true;

  const launcher = document.createElement("div");
  launcher.id = "recorduck-meet-launcher";
  const shadow = launcher.attachShadow({ mode: "open" });

  shadow.innerHTML = `
    <style>
      :host {
        all: initial;
        position: fixed;
        right: 24px;
        bottom: 92px;
        z-index: 2147483647;
        font-family: Inter, Roboto, Arial, sans-serif;
      }

      button {
        align-items: center;
        background: #202124;
        border: 1px solid rgba(255, 255, 255, 0.18);
        border-radius: 8px;
        box-shadow: 0 4px 14px rgba(0, 0, 0, 0.28);
        color: #fff;
        cursor: pointer;
        display: inline-flex;
        font: 500 13px/1.2 Inter, Roboto, Arial, sans-serif;
        gap: 8px;
        min-height: 36px;
        padding: 0 12px;
      }

      button:hover {
        background: #2b2c30;
      }

      button:focus-visible {
        outline: 2px solid #8ab4f8;
        outline-offset: 2px;
      }

      button:disabled {
        cursor: default;
        opacity: 0.7;
      }

      .mark {
        align-items: center;
        border: 1.5px solid currentColor;
        border-radius: 50%;
        display: inline-flex;
        height: 16px;
        justify-content: center;
        width: 16px;
      }

      .dot {
        background: #ff453a;
        border-radius: 50%;
        display: block;
        height: 6px;
        width: 6px;
      }
    </style>
    <button type="button" aria-label="Start Recorduck">
      <span class="mark" aria-hidden="true"><span class="dot"></span></span>
      <span class="label">Start Recorduck</span>
    </button>
  `;

  const button = shadow.querySelector("button");
  const label = shadow.querySelector(".label");

  button.addEventListener("click", () => {
    button.disabled = true;
    label.textContent = "Uruchamiam...";

    const link = document.createElement("a");
    link.href = "recorduck://start-meet";
    link.rel = "noopener";
    link.style.display = "none";
    document.documentElement.append(link);
    link.click();
    link.remove();

    window.setTimeout(() => {
      button.disabled = false;
      label.textContent = "Start Recorduck";
    }, 2500);
  });

  const attach = () => {
    if (!document.documentElement.contains(launcher)) {
      document.documentElement.append(launcher);
    }
  };

  attach();

  const observer = new MutationObserver(attach);
  observer.observe(document.documentElement, {
    childList: true,
    subtree: true
  });
})();
