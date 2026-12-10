// Copyright (C) 2026 Leandro Zappani
// SPDX-License-Identifier: GPL-3.0-only

// Ejercitar el script que recibe el navegador, sin dependencias de npm.
// El DOM mínimo verifica eventos y estado, no dimensiones de fuentes ni CSS.
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const dir = "Koha/Plugin/Ar/Bibliotech/VisualLabelStudio";
const source = fs.readFileSync(dir + "/static/editor.js", "utf8");
const version = fs.readFileSync(dir + ".pm", "utf8").match(/our \$VERSION = '([^']+)'/)[1];
const template = fs.readFileSync(dir + "/templates/editor-" + version.replaceAll(".", "-") + ".tt", "utf8");

class Element {
    constructor() {
        this.children = [];
        this.dataset = {};
        this.style = {};
        this.events = {};
        this.classList = { toggle() {}, contains: (name) => this.className === name };
    }
    get options() { return this.children; }
    set value(value) { this.content = String(value); }
    get value() { return this.content || ""; }
    replaceChildren() { this.children = []; }
    append(...children) { this.children.push(...children); }
    prepend(child) { this.children.unshift(child); }
    setAttribute(key, value) { this[key] = value; }
    addEventListener(name, fn) { this.events[name] = fn; }
    removeEventListener(name) { delete this.events[name]; }
    fire(name, extra = {}) {
        return this.events[name]({ target: this, currentTarget: this, preventDefault() {}, stopPropagation() {}, ...extra });
    }
    reportValidity() { return true; }
    getBoundingClientRect() { return { width: 500, height: 250 }; }
}

function editor(mixed = false) {
    const nodes = new Map([...template.matchAll(/\bid="([\w-]+)"/g)].map(([, id]) => [id, new Element()]));
    const get = (id) => nodes.get(id);
    const form = get("vle-form");
    form.action = new Element(); // El input name="action" tiene prioridad en HTMLFormElement.
    form.getAttribute = (key) => key === "action" ? "/run.pl" : null;
    form.dataset.editorVersion = mixed ? "old" : version;
    get("vle-bootstrap").value = JSON.stringify({
        version, designs: [], profiles: [], templates: [{ template_id: 1, cols: 10, rows: 3, label_width: 150, label_height: 60 }],
        batches: [{ batch_id: 1, _item_count: 1 }, { batch_id: 2, _item_count: 13 }],
        plugin_class: "test", run_url: "/run.pl",
    });
    const requests = [], opened = [], alerts = [];
    vm.runInNewContext(source, {
        document: { getElementById: get, createElement: () => new Element(), addEventListener() {} },
        window: { addEventListener() {}, open: (url) => opened.push(url), alert: (msg) => alerts.push(msg) },
        URLSearchParams, FormData: class extends URLSearchParams { constructor() { super(); } },
        requestAnimationFrame() {},
        fetch: (url, options) => new Promise(resolve => requests.push({
            url, options, reply: (data, status = 200) => resolve({
                ok: status === 200, status, headers: { get: () => "application/json" }, json: async () => data,
            }),
        })),
    });
    return { get, form, requests, opened, alerts };
}

async function test() {
    assert.match(editor(true).form.children[0].textContent, /distintas versiones/);
    const { get, form, requests, opened, alerts } = editor();
    const canvas = get("label-canvas");
    get("batch-select").value = 2;
    get("batch-select").fire("change");
    get("start-label").value = 7;
    requests[1].reply({
        title: "Última muestra", itemcallnumber: "821.1 ÑAN v.1",
        callnumber_forms: { spaces: "821.1\nÑAN\nv.1", first: "821.1\nÑAN v.1", koha: "821.1 ÑAN\nv.1", rule: "udc / prueba" },
    });
    await new Promise(setImmediate);
    requests[0].reply({ title: "Muestra vieja" });
    await new Promise(setImmediate);
    assert.equal(canvas.children[0].children[0].textContent, "Última muestra");
    const chooseDivision = (value) => {
        get("prop-callnumber-split").value = value;
        get("prop-callnumber-split").fire("change");
    };
    const signature = () => canvas.children[2].children[0].textContent;
    assert.equal(get("callnumber-options").hidden, true);
    get("block-list").children[2].children[0].onclick();
    assert.equal(get("callnumber-options").hidden, false);
    assert.equal(signature(), "821.1 ÑAN v.1");
    chooseDivision("spaces");
    assert.equal(signature(), "821.1\nÑAN\nv.1");
    assert.equal(get("line-limit-options").hidden, true);
    chooseDivision("none");
    assert.equal(get("line-limit-options").hidden, false);
    chooseDivision("koha");
    assert.equal(signature(), "821.1 ÑAN\nv.1");
    assert.match(get("callnumber-hint").textContent, /udc \/ prueba/);
    get("paired-mode").checked = true;
    get("paired-mode").fire("change");
    assert.match(get("batch-output-summary").textContent, /26 etiquetas/);
    get("variant-alternate").onclick();
    get("block-list").children[2].children[0].onclick();
    chooseDivision("first");
    assert.equal(signature(), "821.1\nÑAN v.1");
    get("prop-prefix").value = "Ref. ";
    get("prop-prefix").fire("input");
    assert.equal(signature(), "Ref. 821.1\nÑAN v.1");
    const node = canvas.children[0];
    node.setPointerCapture = () => assert.ok(canvas.children.includes(node));
    const pointer = { isPrimary: true, button: 0, pointerId: 4, clientX: 10, clientY: 10 };
    node.fire("pointerdown", pointer);
    node.fire("pointermove", { ...pointer, clientX: 20, clientY: 16 });
    node.fire("pointerup", pointer);
    assert.equal(get("prop-x").value, "7");
    assert.equal(get("prop-y").value, "7.4");
    get("download-pdf").onclick();
    assert.equal(opened.length, 0);
    assert.match(alerts.pop(), /Guarde/);
    const saving = form.fire("submit");
    await form.fire("submit");
    assert.equal(requests.length, 3, "un solo POST para dos envíos simultáneos");
    assert.equal(requests[2].url, "/run.pl");
    const config = JSON.parse(requests[2].options.body.get("config_json"));
    assert.equal(config.blocks[2].callnumber_split, "koha");
    assert.equal(config.alternate_blocks[2].callnumber_split, "first");
    assert.equal(config.blocks[0].x, 5);
    assert.equal(config.alternate_blocks[0].x, 7);
    requests[2].reply({ design: { config, design_id: 8, template_id: 1, revision: "rev1", name: "Diseño" } });
    await saving;
    assert.equal(form.inert, false);
    assert.equal(signature(), "Ref. 821.1\nÑAN v.1");
    get("block-list").children[2].children[0].onclick();
    assert.equal(get("prop-callnumber-split").value, "first");
    assert.equal(get("variant-alternate")["aria-pressed"], "true");
    get("download-pdf").onclick();
    const query = new URL(opened.pop(), "http://localhost").searchParams;
    assert.deepEqual(["design_id", "batch_id", "start_label", "revision"].map(key => query.get(key)), ["8", "2", "7", "rev1"]);
    get("design-name").value = "Último borrador";
    get("design-name").fire("input");
    const conflict = form.fire("submit");
    requests[3].reply({ error: "Otra sesión cambió el diseño" }, 409);
    await conflict;
    assert.equal(get("design-name").value, "Último borrador");
    assert.match(get("editor-feedback").textContent, /Otra sesión/);
    get("download-pdf").onclick();
    assert.equal(opened.length, 0);
    get("prop-content-field").value = "title";
    get("prop-content-field").fire("change");
    assert.equal(get("callnumber-options").hidden, true);
    assert.equal(get("prop-callnumber-split").value, "none");
    console.log("Editor: división de signaturas, interacción, muestras, dos variantes, guardado, conflictos y exportación correctos.");
}

test().catch(error => { console.error(error); process.exitCode = 1; });
