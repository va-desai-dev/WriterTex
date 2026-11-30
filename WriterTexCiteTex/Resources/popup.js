//
//  popup.js
//  CiteTex
//
//  Drives one capture: ask the page's content script for metadata, turn it into
//  CSL-JSON (enriching by DOI through Crossref when possible), and hand it to
//  the native handler, which queues it for WriterTex to add to the active .bib.
//

// Must match the extension target's bundle identifier. Safari routes native
// messages to this extension's own handler regardless, but keep it accurate.
const APP_ID = "VD.WriterTex.CiteTex";

const saveButton = document.getElementById("save");
const statusEl = document.getElementById("status");
saveButton.textContent = browser.i18n.getMessage("capture_button");
document.documentElement.lang = browser.i18n.getUILanguage();

function setStatus(text, kind) {
    statusEl.textContent = text;
    statusEl.className = kind || "";
}

saveButton.addEventListener("click", async () => {
    saveButton.disabled = true;
    setStatus(browser.i18n.getMessage("reading_page"));
    try {
        // The popup's current-window context may not resolve to the page's
        // browser window. Fall back to Safari's last focused window only;
        // never pick an arbitrary tab from another window.
        let [tab] = await browser.tabs.query({ active: true, currentWindow: true });
        if (tab?.id == null) {
            [tab] = await browser.tabs.query({ active: true, lastFocusedWindow: true });
        }
        if (tab?.id == null) {
            throw new Error(browser.i18n.getMessage("inaccessible_tab"));
        }

        let scraped;
        try {
            scraped = await browser.tabs.sendMessage(tab.id, { action: "scrape" });
        } catch {
            throw new Error(browser.i18n.getMessage("unreadable_page"));
        }
        if (!scraped || (!scraped.title && !scraped.doi)) {
            throw new Error(browser.i18n.getMessage("no_metadata"));
        }

        let csl = null;
        if (scraped.doi) {
            setStatus(browser.i18n.getMessage("fetching_csl"));
            csl = await fetchCSLByDOI(scraped.doi);
        }
        if (!csl) csl = buildCSL(scraped);

        setStatus(browser.i18n.getMessage("saving"));
        const reply = await browser.runtime.sendNativeMessage(APP_ID, { citations: [csl] });

        if (reply && reply.ok) setStatus(reply.summary || browser.i18n.getMessage("saved"), "ok");
        else setStatus((reply && reply.error) || browser.i18n.getMessage("save_failed"), "error");
    } catch (e) {
        setStatus(e && e.message ? e.message : String(e), "error");
    } finally {
        saveButton.disabled = false;
    }
});

// Crossref content negotiation returns a single CSL-JSON record for a DOI.
async function fetchCSLByDOI(doi) {
    const url = "https://api.crossref.org/works/"
        + encodeURIComponent(doi)
        + "/transform/application/vnd.citationstyles.csl+json";
    try {
        const res = await fetch(url, {
            headers: { "Accept": "application/vnd.citationstyles.csl+json" }
        });
        if (!res.ok) return null;
        return await res.json();
    } catch {
        return null;
    }
}

// Assemble CSL-JSON from scraped tags. The Swift normaliser mints the citation
// key, so we deliberately omit `id` here.
function buildCSL(m) {
    const csl = { type: m.type || "webpage" };
    if (m.title) csl.title = m.title;
    if (m.doi) csl.DOI = m.doi;
    if (m.url) csl.URL = m.url;
    if (m.containerTitle) csl["container-title"] = m.containerTitle;
    if (m.publisher) csl.publisher = m.publisher;
    if (m.volume) csl.volume = m.volume;
    if (m.issue) csl.issue = m.issue;
    if (m.page) csl.page = m.page;
    // Names go over whole; the Swift normaliser knows particles, suffixes
    // and organizations ("National Institute of Health").
    if (m.authors && m.authors.length) csl.author = m.authors.map((name) => ({ literal: String(name).trim() }));

    const parts = parseDateParts(m.date);
    if (parts) csl.issued = { "date-parts": [parts] };

    return csl;
}

function parseDateParts(s) {
    if (!s) return null;
    const m = String(s).match(/(\d{4})(?:[-/](\d{1,2}))?(?:[-/](\d{1,2}))?/);
    if (!m) return null;
    const parts = [parseInt(m[1], 10)];
    if (m[2]) parts.push(parseInt(m[2], 10));
    if (m[3]) parts.push(parseInt(m[3], 10));
    return parts;
}
