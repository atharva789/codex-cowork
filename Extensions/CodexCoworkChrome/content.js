chrome.runtime.onMessage.addListener((message, _sender, sendResponse) => {
  try {
    switch (message?.action) {
      case "codexCowork.write":
        sendResponse(writeIntoPage(message.selector, message.value, Boolean(message.append)));
        return true;
      case "codexCowork.click":
        sendResponse(clickSelector(message.selector));
        return true;
      default:
        return false;
    }
  } catch (error) {
    sendResponse({
      ok: false,
      error: error instanceof Error ? error.message : String(error)
    });
    return true;
  }
});

function resolveTarget(selector) {
  if (selector && typeof selector === "string") {
    return document.querySelector(selector);
  }
  const active = document.activeElement;
  if (active instanceof HTMLElement) {
    return active;
  }
  return null;
}

function writeIntoPage(selector, value, append) {
  const target = resolveTarget(selector);
  if (!target) {
    return {
      ok: false,
      error: "No editable element matched the request."
    };
  }

  if ("value" in target) {
    const nextValue = append ? `${target.value || ""}${value || ""}` : String(value || "");
    target.focus();
    target.value = nextValue;
    target.dispatchEvent(new Event("input", { bubbles: true }));
    target.dispatchEvent(new Event("change", { bubbles: true }));
    return {
      ok: true,
      mode: "value",
      tag: target.tagName.toLowerCase(),
      value: nextValue.slice(0, 240)
    };
  }

  if (target.isContentEditable) {
    const nextValue = append ? `${target.innerText || ""}${value || ""}` : String(value || "");
    target.focus();
    target.innerText = nextValue;
    target.dispatchEvent(new Event("input", { bubbles: true }));
    return {
      ok: true,
      mode: "contenteditable",
      tag: target.tagName.toLowerCase(),
      value: nextValue.slice(0, 240)
    };
  }

  return {
    ok: false,
    error: "The matched element is not editable."
  };
}

function clickSelector(selector) {
  const target = resolveTarget(selector);
  if (!(target instanceof HTMLElement)) {
    return {
      ok: false,
      error: "No clickable element matched the request."
    };
  }

  target.focus();
  target.click();
  return {
    ok: true,
    tag: target.tagName.toLowerCase(),
    text: (target.innerText || target.textContent || "").trim().slice(0, 120)
  };
}
