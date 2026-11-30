// Exercise the popup against each shipped locale without contacting Safari or Crossref.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const resources = path.join(__dirname, '../WriterTexCiteTex/Resources');
const script = fs.readFileSync(path.join(resources, 'popup.js'), 'utf8');

(async () => {
    for (const locale of ['en', 'de', 'fr']) {
        const messages = JSON.parse(fs.readFileSync(path.join(resources, '_locales', locale, 'messages.json')));
        for (const scenario of ['saved', 'save_failed', 'no_metadata', 'inaccessible_tab', 'unreadable_page']) {
            let click;
            const button = { addEventListener: (_, callback) => { click = callback; } };
            const status = {};
            const document = { documentElement: {}, getElementById: id => id === 'save' ? button : status };
            const browser = {
                i18n: {
                    getUILanguage: () => locale,
                    getMessage: key => {
                        assert.ok(messages[key]?.message, `${locale}: missing ${key}`);
                        return messages[key].message;
                    },
                },
                tabs: {
                    query: async () => scenario === 'inaccessible_tab' ? [] : [{ id: 1 }],
                    sendMessage: async () => {
                        if (scenario === 'unreadable_page') throw new Error('unavailable');
                        return scenario === 'no_metadata' ? {} : { title: 'Article' };
                    },
                },
                runtime: { sendNativeMessage: async () => ({ ok: scenario === 'saved' }) },
            };
            vm.runInNewContext(script, { document, browser });
            assert.equal(button.textContent, messages.capture_button.message);
            assert.equal(document.documentElement.lang, locale);
            await click();
            assert.equal(status.textContent, messages[scenario].message);
            assert.equal(button.disabled, false);
        }
    }
    console.log('Popup localization: 15 scenarios passed across en/de/fr.');
})().catch(error => { console.error(error); process.exitCode = 1; });
