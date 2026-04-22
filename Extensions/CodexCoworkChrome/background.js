const STORAGE_KEYS = {
  permissionMode: "permissionMode",
  automationGroupId: "automationGroupId",
  nativeHostEnabled: "nativeHostEnabled"
};

const PERMISSION_MODE = {
  ask: "ask",
  skip: "skip"
};

const DEFAULT_STATE = {
  permissionMode: PERMISSION_MODE.ask,
  automationGroupId: null,
  nativeHostEnabled: true
};

let nativePort = null;
let nativePortError = null;

chrome.runtime.onInstalled.addListener(async () => {
  const current = await chrome.storage.local.get(DEFAULT_STATE);
  await chrome.storage.local.set({
    permissionMode: current.permissionMode || DEFAULT_STATE.permissionMode,
    automationGroupId: current.automationGroupId ?? DEFAULT_STATE.automationGroupId,
    nativeHostEnabled: typeof current.nativeHostEnabled === "boolean" ? current.nativeHostEnabled : DEFAULT_STATE.nativeHostEnabled
  });
  await chrome.sidePanel.setPanelBehavior({ openPanelOnActionClick: true });
});

chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  handleRuntimeMessage(message, sender)
    .then((result) => sendResponse({ ok: true, result }))
    .catch((error) => sendResponse({ ok: false, error: error instanceof Error ? error.message : String(error) }));
  return true;
});

chrome.tabs.onCreated.addListener(() => {
  publishState();
});

chrome.tabs.onUpdated.addListener(() => {
  publishState();
});

chrome.tabs.onRemoved.addListener(() => {
  publishState();
});

chrome.tabGroups.onUpdated.addListener(() => {
  publishState();
});

chrome.tabGroups.onRemoved.addListener(async (group) => {
  const state = await loadState();
  if (state.automationGroupId === group.id) {
    await chrome.storage.local.set({ automationGroupId: null });
  }
  publishState();
});

async function handleRuntimeMessage(message, sender) {
  const action = message?.action;
  switch (action) {
    case "connector.getState":
      return getConnectorState();
    case "connector.setPermissionMode":
      return setPermissionMode(message.mode);
    case "connector.setNativeHost":
      return setNativeHostEnabled(Boolean(message.enabled));
    case "browser.openAutomationTab":
      return openAutomationTab(message);
    case "browser.listTabs":
      return listTabs();
    case "browser.groupTabs":
      return groupTabs(message.tabIds || []);
    case "browser.readPage":
      return readPage(message.tabId ?? sender?.tab?.id);
    case "browser.writePage":
      return writePage(message);
    case "browser.clickSelector":
      return clickSelector(message);
    case "browser.attachDebugger":
      return attachDebugger(message.tabId);
    case "browser.detachDebugger":
      return detachDebugger(message.tabId);
    case "browser.createDownload":
      return createDownload(message);
    case "native.send":
      return sendNativeMessage(message.payload);
    default:
      throw new Error(`Unsupported connector action: ${action || "unknown"}`);
  }
}

async function loadState() {
  const state = await chrome.storage.local.get(DEFAULT_STATE);
  return {
    permissionMode: state.permissionMode || DEFAULT_STATE.permissionMode,
    automationGroupId: state.automationGroupId ?? null,
    nativeHostEnabled: typeof state.nativeHostEnabled === "boolean" ? state.nativeHostEnabled : DEFAULT_STATE.nativeHostEnabled
  };
}

async function setPermissionMode(mode) {
  const nextMode = mode === PERMISSION_MODE.skip ? PERMISSION_MODE.skip : PERMISSION_MODE.ask;
  await chrome.storage.local.set({ permissionMode: nextMode });
  await publishState();
  return { permissionMode: nextMode };
}

async function setNativeHostEnabled(enabled) {
  await chrome.storage.local.set({ nativeHostEnabled: enabled });
  if (!enabled && nativePort) {
    nativePort.disconnect();
    nativePort = null;
  }
  await publishState();
  return { nativeHostEnabled: enabled };
}

async function authorizeAction(kind, detail) {
  const state = await loadState();
  if (state.permissionMode === PERMISSION_MODE.skip) {
    return { granted: true, mode: state.permissionMode };
  }

  return {
    granted: false,
    mode: state.permissionMode,
    reason: "Ask mode is enabled for browser mutations.",
    approvalRequest: {
      kind,
      detail
    }
  };
}

async function getConnectorState() {
  const state = await loadState();
  const tabs = await chrome.tabs.query({});
  const automationTabs = state.automationGroupId == null
    ? []
    : tabs.filter((tab) => tab.groupId === state.automationGroupId);
  return {
    ...state,
    nativePortConnected: Boolean(nativePort),
    nativePortError,
    automationTabs: automationTabs.map(compactTabRecord)
  };
}

async function publishState() {
  const state = await getConnectorState();
  await chrome.runtime.sendMessage({
    action: "connector.stateChanged",
    state
  }).catch(() => undefined);

  if (state.nativeHostEnabled) {
    await sendNativeMessage({
      type: "browser.state",
      state
    }).catch(() => undefined);
  }
}

async function openAutomationTab({ url, title, active = false, pinned = false } = {}) {
  const approval = await authorizeAction("browser.openAutomationTab", { url, active, pinned });
  if (!approval.granted) {
    return approval;
  }

  const created = await chrome.tabs.create({
    url: url || "chrome://newtab/",
    active: Boolean(active),
    pinned: Boolean(pinned)
  });
  const group = await ensureAutomationGroup(created.id, title);
  await publishState();
  return {
    tab: compactTabRecord(created),
    group
  };
}

async function listTabs() {
  const tabs = await chrome.tabs.query({});
  const groups = await chrome.tabGroups.query({});
  return {
    tabs: tabs.map(compactTabRecord),
    groups: groups.map((group) => ({
      id: group.id,
      title: group.title || "Untitled group",
      color: group.color,
      collapsed: group.collapsed,
      windowId: group.windowId
    }))
  };
}

async function ensureAutomationGroup(tabId, title) {
  const state = await loadState();
  if (state.automationGroupId != null) {
    const group = await chrome.tabGroups.get(state.automationGroupId).catch(() => null);
    if (group) {
      await chrome.tabs.group({ groupId: group.id, tabIds: [tabId] });
      if (title) {
        await chrome.tabGroups.update(group.id, { title });
      }
      return {
        id: group.id,
        title: title || group.title || "Codex Cowork"
      };
    }
  }

  const groupId = await chrome.tabs.group({ tabIds: [tabId] });
  await chrome.tabGroups.update(groupId, {
    title: title || "Codex Cowork",
    color: "grey",
    collapsed: false
  });
  await chrome.storage.local.set({ automationGroupId: groupId });
  return { id: groupId, title: title || "Codex Cowork" };
}

async function groupTabs(tabIds) {
  const approval = await authorizeAction("browser.groupTabs", { tabIds });
  if (!approval.granted) {
    return approval;
  }

  const groupId = await chrome.tabs.group({ tabIds });
  await chrome.storage.local.set({ automationGroupId: groupId });
  const group = await chrome.tabGroups.update(groupId, {
    title: "Codex Cowork",
    color: "grey",
    collapsed: false
  });
  await publishState();
  return {
    id: group.id,
    title: group.title || "Codex Cowork"
  };
}

async function readPage(tabId) {
  if (typeof tabId !== "number") {
    throw new Error("A tabId is required to read a page snapshot.");
  }
  const [{ result }] = await chrome.scripting.executeScript({
    target: { tabId },
    func: () => {
      const fields = Array.from(document.querySelectorAll("input, textarea, select"))
        .slice(0, 12)
        .map((element) => ({
          tag: element.tagName.toLowerCase(),
          type: element.getAttribute("type") || "",
          name: element.getAttribute("name") || "",
          placeholder: element.getAttribute("placeholder") || "",
          value: "value" in element ? String(element.value || "").slice(0, 240) : ""
        }));
      const buttons = Array.from(document.querySelectorAll("button, [role='button'], a"))
        .slice(0, 16)
        .map((element) => ({
          text: (element.innerText || element.textContent || "").trim().slice(0, 120),
          href: "href" in element ? String(element.href || "") : "",
          role: element.getAttribute("role") || ""
        }));
      return {
        title: document.title,
        url: window.location.href,
        selection: String(window.getSelection() || "").slice(0, 500),
        textSample: (document.body?.innerText || "").replace(/\s+/g, " ").trim().slice(0, 1600),
        fields,
        buttons
      };
    }
  });
  return result;
}

async function writePage({ tabId, selector, value, append = false }) {
  const approval = await authorizeAction("browser.writePage", { tabId, selector });
  if (!approval.granted) {
    return approval;
  }

  if (typeof tabId !== "number") {
    throw new Error("A tabId is required to write into a page.");
  }

  const response = await chrome.tabs.sendMessage(tabId, {
    action: "codexCowork.write",
    selector,
    value,
    append
  });
  await publishState();
  return response;
}

async function clickSelector({ tabId, selector }) {
  const approval = await authorizeAction("browser.clickSelector", { tabId, selector });
  if (!approval.granted) {
    return approval;
  }

  if (typeof tabId !== "number") {
    throw new Error("A tabId is required to click within a page.");
  }

  const response = await chrome.tabs.sendMessage(tabId, {
    action: "codexCowork.click",
    selector
  });
  await publishState();
  return response;
}

async function attachDebugger(tabId) {
  const approval = await authorizeAction("browser.attachDebugger", { tabId });
  if (!approval.granted) {
    return approval;
  }

  const target = { tabId };
  await chrome.debugger.attach(target, "1.3");
  await chrome.debugger.sendCommand(target, "Runtime.enable");
  await chrome.debugger.sendCommand(target, "Log.enable");
  await chrome.debugger.sendCommand(target, "Network.enable");
  return { attached: true, tabId };
}

async function detachDebugger(tabId) {
  const target = { tabId };
  await chrome.debugger.detach(target).catch(() => undefined);
  return { detached: true, tabId };
}

async function createDownload({ url, filename }) {
  const approval = await authorizeAction("browser.createDownload", { url, filename });
  if (!approval.granted) {
    return approval;
  }

  const downloadId = await chrome.downloads.download({
    url,
    filename,
    conflictAction: "uniquify",
    saveAs: false
  });
  return { downloadId };
}

function compactTabRecord(tab) {
  return {
    id: tab.id,
    title: tab.title || "Untitled tab",
    url: tab.url || "",
    active: Boolean(tab.active),
    pinned: Boolean(tab.pinned),
    discarded: Boolean(tab.discarded),
    status: tab.status || "unknown",
    groupId: tab.groupId,
    windowId: tab.windowId
  };
}

async function sendNativeMessage(payload) {
  const state = await loadState();
  if (!state.nativeHostEnabled) {
    return {
      delivered: false,
      reason: "Native host bridge is disabled."
    };
  }

  try {
    if (!nativePort) {
      nativePort = chrome.runtime.connectNative("com.openai.codex.cowork");
      nativePort.onDisconnect.addListener(() => {
        nativePortError = chrome.runtime.lastError?.message || "The native host disconnected.";
        nativePort = null;
      });
      nativePort.onMessage.addListener((message) => {
        chrome.runtime.sendMessage({
          action: "connector.nativeMessage",
          payload: message
        }).catch(() => undefined);
      });
      nativePortError = null;
    }

    nativePort.postMessage(payload);
    return {
      delivered: true
    };
  } catch (error) {
    nativePortError = error instanceof Error ? error.message : String(error);
    nativePort = null;
    return {
      delivered: false,
      reason: nativePortError
    };
  }
}
