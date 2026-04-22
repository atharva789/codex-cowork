const permissionBadge = document.getElementById("permissionBadge");
const groupBadge = document.getElementById("groupBadge");
const tabCountBadge = document.getElementById("tabCountBadge");
const nativeStatus = document.getElementById("nativeStatus");
const tabList = document.getElementById("tabList");
const askModeButton = document.getElementById("askModeButton");
const skipModeButton = document.getElementById("skipModeButton");
const refreshButton = document.getElementById("refreshButton");
const openTabButton = document.getElementById("openTabButton");
const urlInput = document.getElementById("urlInput");
const nativeHostToggle = document.getElementById("nativeHostToggle");

refreshButton.addEventListener("click", refresh);
openTabButton.addEventListener("click", openTab);
askModeButton.addEventListener("click", () => setMode("ask"));
skipModeButton.addEventListener("click", () => setMode("skip"));
nativeHostToggle.addEventListener("change", async () => {
  await chrome.runtime.sendMessage({
    action: "connector.setNativeHost",
    enabled: nativeHostToggle.checked
  });
  await refresh();
});

chrome.runtime.onMessage.addListener((message) => {
  if (message?.action === "connector.stateChanged") {
    render(message.state);
  }
  if (message?.action === "connector.nativeMessage") {
    nativeStatus.textContent = `Native bridge responded at ${new Date().toLocaleTimeString()}.`;
  }
});

refresh().catch((error) => {
  nativeStatus.textContent = error instanceof Error ? error.message : String(error);
});

async function refresh() {
  const response = await chrome.runtime.sendMessage({ action: "connector.getState" });
  if (!response?.ok) {
    throw new Error(response?.error || "Could not load connector state.");
  }
  render(response.result);
}

async function setMode(mode) {
  await chrome.runtime.sendMessage({
    action: "connector.setPermissionMode",
    mode
  });
  await refresh();
}

async function openTab() {
  const url = urlInput.value.trim() || "https://www.linkedin.com/";
  const response = await chrome.runtime.sendMessage({
    action: "browser.openAutomationTab",
    url,
    active: false,
    title: "Codex Cowork"
  });
  if (!response?.ok) {
    nativeStatus.textContent = response?.error || "Could not open an automation tab.";
    return;
  }
  if (response.result?.granted === false) {
    nativeStatus.textContent = `${response.result.reason} Approve this action from Codex Cowork or switch to Skip mode.`;
    return;
  }
  urlInput.value = "";
  await refresh();
}

function render(state) {
  const permissionMode = state.permissionMode || "ask";
  permissionBadge.textContent = permissionMode === "skip" ? "Skip" : "Ask";
  askModeButton.classList.toggle("active", permissionMode === "ask");
  skipModeButton.classList.toggle("active", permissionMode === "skip");

  nativeHostToggle.checked = Boolean(state.nativeHostEnabled);
  nativeStatus.textContent = state.nativePortConnected
    ? "Native host is connected."
    : (state.nativePortError || "Native host is not connected yet.");

  const automationTabs = Array.isArray(state.automationTabs) ? state.automationTabs : [];
  tabCountBadge.textContent = String(automationTabs.length);
  groupBadge.textContent = state.automationGroupId == null ? "No group" : `Group ${state.automationGroupId}`;

  if (automationTabs.length === 0) {
    tabList.className = "list empty";
    tabList.textContent = "No Codex-managed background tabs yet.";
    return;
  }

  tabList.className = "list";
  tabList.replaceChildren(
    ...automationTabs.map((tab) => {
      const card = document.createElement("article");
      card.className = "tab-card";

      const title = document.createElement("div");
      title.className = "tab-title";
      title.textContent = tab.title;

      const url = document.createElement("div");
      url.className = "tab-url";
      url.textContent = tab.url;

      const meta = document.createElement("div");
      meta.className = "muted";
      meta.textContent = `${tab.status} ${tab.active ? "· active" : "· background"} ${tab.pinned ? "· pinned" : ""}`;

      card.append(title, url, meta);
      return card;
    })
  );
}
