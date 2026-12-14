importScripts("assistant.js");

chrome.action.onClicked.addListener(async ({id: tabId, url}) => {
    if (!tabId || !/^https?:\/\//i.test(url || "")) return;
    try {
        const fixes = await (await fetch(chrome.runtime.getURL("corrections.json"))).json();
        const [frame] = await chrome.scripting.executeScript({
            target: {tabId}, func: toggleTyping, args: [fixes, url]
        });
        await chrome.action.setBadgeText({tabId, text: frame?.result ? "ON" : ""});
    } catch {
        // A protected page or a closed tab cannot accept a content script.
        await chrome.action.setBadgeText({tabId, text: "!"}).catch(() => {});
    }
});

chrome.runtime.onMessage.addListener((message, sender) => {
    if (message === "navigation" && sender.tab?.id)
        chrome.action.setBadgeText({tabId: sender.tab.id, text: ""}).catch(() => {});
});
