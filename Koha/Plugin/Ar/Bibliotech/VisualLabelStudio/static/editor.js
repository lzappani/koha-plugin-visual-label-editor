/* Copyright (C) 2026 Leandro Zappani */
/* SPDX-License-Identifier: GPL-3.0-only */

(() => {
    "use strict";

    const bootstrapNode = document.getElementById("vle-bootstrap");
    const boot = JSON.parse(bootstrapNode?.value || "{}");
    const $ = (id) => document.getElementById(id);
    const form = $("vle-form");
    if (!boot.version || !form || form.dataset.editorVersion !== boot.version || !$("paired-mode") || !$("prop-callnumber-split") || !$("save-design")) {
        const alert = document.createElement("div");
        alert.className = "alert alert-danger";
        alert.textContent = "Koha cargó archivos de distintas versiones. Vuelva a abrir el editor o avise a TIC.";
        (form || document.body).prepend(alert);
        form?.addEventListener("submit", (event) => event.preventDefault());
        return;
    }
    const fonts = [
        ["H", "Helvetica"], ["HB", "Helvetica negrita"], ["HO", "Helvetica cursiva"], ["HBO", "Helvetica negrita cursiva"],
        ["TR", "Times Roman"], ["TB", "Times negrita"], ["TI", "Times cursiva"], ["TBI", "Times negrita cursiva"],
        ["C", "Courier"], ["CB", "Courier negrita"], ["CO", "Courier cursiva"], ["CBO", "Courier negrita cursiva"],
    ];
    const contentFieldLabels = {
        title: "Título",
        author: "Autor",
        itemcallnumber: "Signatura topográfica",
        barcode: "Inventario / código de barras",
        itemtype: "Tipo de material",
        isbn: "ISBN",
        issn: "ISSN",
        homebranch: "Biblioteca de origen",
        holdingbranch: "Biblioteca actual",
    };
    const unitToPoint = { POINT: 1, AGATE: 5.1428571, INCH: 72, MM: 2.83464567, CM: 28.3464567 };
    const fontCss = {
        H: ["Arial, Helvetica, sans-serif", "400", "normal"],
        HB: ["Arial, Helvetica, sans-serif", "700", "normal"],
        HO: ["Arial, Helvetica, sans-serif", "400", "italic"],
        HBO: ["Arial, Helvetica, sans-serif", "700", "italic"],
        TR: ["Times New Roman, serif", "400", "normal"],
        TB: ["Times New Roman, serif", "700", "normal"],
        TI: ["Times New Roman, serif", "400", "italic"],
        TBI: ["Times New Roman, serif", "700", "italic"],
        C: ["Courier New, monospace", "400", "normal"],
        CB: ["Courier New, monospace", "700", "normal"],
        CO: ["Courier New, monospace", "400", "italic"],
        CBO: ["Courier New, monospace", "700", "italic"],
    };

    const state = {
        designId: 0,
        config: defaultConfig(),
        selectedBlockId: null,
        sample: defaultSample(),
        dirty: false,
        saving: false,
        sampleRequest: 0,
        overflowing: new Set(),
        pointsPerPixel: 1,
        activeVariant: "primary",
    };

    function defaultSample() {
        return {
            title: "Título de ejemplo para comprobar el ajuste dentro de la etiqueta",
            author: "Apellido, Nombre",
            barcode: "000012345678",
            itemcallnumber: "82-3 BOR",
            callnumber_forms: { spaces: "82-3\nBOR", first: "82-3\nBOR", koha: "82-3\nBOR", rule: "ejemplo" },
            itemtype: "Libro",
            isbn: "978-950-00-0000-0",
            homebranch: "Biblioteca escolar",
            marc: { "245a": "Título de ejemplo", "100a": "Apellido, Nombre" },
        };
    }

    function defaultConfig() {
        return {
            version: 2,
            print_mode: "single",
            show_guides: false,
            blocks: [
                block("texto", "text", 5, 5, 90, 28, "{{title}}", { font: "HB", font_size: 8, min_font_size: 5, overflow: "shrink", max_lines: 2 }),
                block("autor", "text", 5, 34, 90, 17, "{{author}}", { font_size: 7, min_font_size: 5, overflow: "ellipsis", max_lines: 1 }),
                block("signatura", "text", 5, 54, 30, 35, "{{itemcallnumber}}", { font: "HB", font_size: 10, min_font_size: 6, overflow: "shrink", max_lines: 3, align: "center" }),
                block("codigo", "barcode", 40, 55, 55, 34, "{{barcode}}", { show_value: true, font_size: 6, align: "center" }),
            ],
            alternate_blocks: [],
        };
    }

    function block(id, type, x, y, width, height, source, overrides = {}) {
        return Object.assign({
            id, type, x, y, width, height, source,
            font: "H", font_size: 8, min_font_size: 5,
            align: "left", overflow: "shrink", max_lines: 0,
            show_value: false, callnumber_split: "none",
        }, overrides);
    }

    function clone(value) { return JSON.parse(JSON.stringify(value)); }
    function number(value, fallback = 0) { const n = Number(value); return Number.isFinite(n) ? n : fallback; }
    function clamp(value, min, max) { return Math.min(max, Math.max(min, number(value, min))); }
    function currentBlocks() {
        return state.activeVariant === "alternate" && state.config.print_mode === "paired"
            ? state.config.alternate_blocks
            : state.config.blocks;
    }
    function currentBlock() { return currentBlocks().find((item) => item.id === state.selectedBlockId) || null; }
    function currentTemplate() { return boot.templates.find((item) => Number(item.template_id) === Number($("template-select").value)); }
    function currentProfile() { return boot.profiles.find((item) => Number(item.profile_id) === Number($("profile-select").value)); }

    function populateSelect(select, items, valueKey, labelFn, emptyLabel) {
        select.replaceChildren();
        if (emptyLabel !== undefined) {
            const option = document.createElement("option");
            option.value = "0";
            option.textContent = emptyLabel;
            select.append(option);
        }
        items.forEach((item) => {
            const option = document.createElement("option");
            option.value = item[valueKey];
            option.textContent = labelFn(item);
            select.append(option);
        });
    }

    function populateDesigns() {
        populateSelect($("design-select"), boot.designs, "design_id", (x) => `${x.name || "Sin nombre"} (#${x.design_id})`, "Crear un diseño visual nuevo");
        for (const design of boot.designs.filter((row) => row.unreadable)) {
            const option = Array.from($("design-select").options).find((item) => item.value === String(design.design_id));
            option.disabled = true;
            option.textContent += " — No se pudo leer";
        }
    }

    function initializeSelects() {
        populateDesigns();
        populateSelect($("template-select"), boot.templates, "template_id", (x) => `${x.template_code || "Plantilla"} — ${x.template_desc || ""}`);
        populateSelect($("profile-select"), boot.profiles, "profile_id", (x) => `${x.printer_name || "Impresora"} — ${x.paper_bin || ""}`, "Sin perfil");
        populateSelect($("batch-select"), boot.batches, "batch_id", (x) => `Lote #${x.batch_id}: ${x.description || "Sin descripción"} (${x._item_count || 0})`);
        fonts.forEach(([value, label]) => {
            const option = document.createElement("option");
            option.value = value;
            option.textContent = label;
            $("prop-font").append(option);
        });
    }

    function loadDesign(designId, force = false) {
        if (!force && state.dirty && !window.confirm("Hay cambios sin guardar. ¿Desea descartarlos?")) {
            $("design-select").value = String(state.designId || 0);
            return;
        }
        const design = boot.designs.find((item) => Number(item.design_id) === Number(designId));
        if (design?.unreadable) return;
        $("design-revision").value = design?.revision || "";
        $("editor-feedback").hidden = true;
        state.designId = design ? Number(design.design_id) : 0;
        state.config = design?.config ? clone(design.config) : defaultConfig();
        state.activeVariant = "primary";
        normalizeConfig();
        state.selectedBlockId = currentBlocks()[0]?.id || null;

        $("design-select").value = String(state.designId);
        $("design-id-input").value = String(state.designId);
        $("design-name").value = design?.name || "Nuevo diseño visual";
        $("barcode-type").value = design?.barcode_type || "CODE39";
        $("show-guides").checked = Boolean(state.config.show_guides);

        if (design) {
            $("template-select").value = String(design.template_id || boot.templates[0]?.template_id || "");
            $("profile-select").value = String(design.profile_id || 0);
        } else {
            $("template-select").value = String(boot.templates[0]?.template_id || "");
            const template = currentTemplate();
            $("profile-select").value = String(template?.profile_id || 0);
        }
        if (design && (!$("template-select").value || !$("profile-select").value)) {
            feedback("Falta la plantilla o el perfil guardado. Seleccione uno disponible y vuelva a guardar.", true);
        }
        setDirty(false);
        renderAll();
    }

    function normalizeConfig() {
        state.config.version = 2;
        state.config.print_mode = state.config.print_mode === "paired" ? "paired" : "single";
        state.config.blocks = normalizeBlockList(state.config.blocks);
        state.config.alternate_blocks = normalizeBlockList(state.config.alternate_blocks);
        if (state.config.print_mode === "paired" && !state.config.alternate_blocks.length) {
            state.config.alternate_blocks = cloneBlocksForAlternate(state.config.blocks);
        }
        if (state.config.print_mode !== "paired") state.activeVariant = "primary";
    }

    function normalizeBlockList(blocks) {
        const normalized = Array.isArray(blocks) ? blocks : [];
        normalized.forEach((item, index) => {
            // Conservar una copia antes de aplicar los valores por defecto. El
            // mismo objeto no puede ser a la vez destino y última fuente de
            // Object.assign: para entonces sus posiciones ya estarían pisadas.
            const original = Object.assign({}, item);
            Object.assign(item, block(`bloque-${index + 1}`, item.type || "text", 5, 5, 90, 20, item.source || "{{title}}"), original);
            item.x = clamp(item.x, 0, 99);
            item.y = clamp(item.y, 0, 99);
            item.width = clamp(item.width, 1, 100 - item.x);
            item.height = clamp(item.height, 1, 100 - item.y);
        });
        return normalized;
    }

    function cloneBlocksForAlternate(blocks) {
        return clone(blocks).map((item, index) => {
            item.id = `${item.id || `bloque-${index + 1}`}-alterno`;
            return item;
        });
    }

    function renderAll() {
        renderStageSize();
        renderCanvas();
        renderBlockList();
        renderProperties();
        renderOutputMode();
        renderBatchSummary();
        $("block-count").textContent = currentBlocks().length;
    }

    function renderOutputMode() {
        const paired = state.config.print_mode === "paired";
        $("paired-mode").checked = paired;
        $("variant-switch").hidden = !paired;
        $("variant-primary").classList.toggle("active", state.activeVariant === "primary");
        $("variant-primary").setAttribute("aria-pressed", state.activeVariant === "primary" ? "true" : "false");
        $("variant-alternate").classList.toggle("active", state.activeVariant === "alternate");
        $("variant-alternate").setAttribute("aria-pressed", state.activeVariant === "alternate" ? "true" : "false");
    }

    function renderBatchSummary() {
        const batch = boot.batches.find((item) => Number(item.batch_id) === Number($("batch-select").value));
        const items = Number(batch?._item_count || 0);
        const labels = items * (state.config.print_mode === "paired" ? 2 : 1);
        $("batch-output-summary").textContent = items
            ? `${items} ejemplares → ${labels} etiquetas en el PDF`
            : "Seleccione un lote con ejemplares para exportar.";
    }

    function physicalTemplate() {
        const template = currentTemplate();
        if (!template) return null;
        const factor = unitToPoint[template.units] || 1;
        let width = number(template.label_width) * factor;
        let height = number(template.label_height) * factor;
        const profile = currentProfile();
        if (profile) {
            const profileFactor = unitToPoint[profile.units] || 1;
            width += number(profile.creep_horz) * profileFactor;
            height += number(profile.creep_vert) * profileFactor;
        }
        return { template, width: Math.max(width, 1), height: Math.max(height, 1) };
    }

    function renderStageSize() {
        const physical = physicalTemplate();
        if (!physical) return;
        const maxWidth = 560;
        const maxHeight = 480;
        const scale = Math.min(maxWidth / physical.width, maxHeight / physical.height);
        const canvasWidth = physical.width * scale;
        const canvasHeight = physical.height * scale;
        $("label-canvas").style.width = `${canvasWidth}px`;
        $("label-canvas").style.height = `${canvasHeight}px`;
        state.pointsPerPixel = physical.width / canvasWidth;
        $("template-name").textContent = physical.template.template_code || "Plantilla";
        const mmWidth = physical.width / unitToPoint.MM;
        const mmHeight = physical.height / unitToPoint.MM;
        $("label-size").textContent = `${mmWidth.toFixed(1)} × ${mmHeight.toFixed(1)} mm`;
        const capacity = number(physical.template.cols, 1) * number(physical.template.rows, 1);
        $("start-label").max = String(Math.max(1, capacity));
    }

    function renderCanvas() {
        const canvas = $("label-canvas");
        canvas.replaceChildren();
        state.overflowing.clear();
        currentBlocks().forEach((item) => {
            const node = document.createElement("div");
            node.className = "vle-canvas-block" + (item.id === state.selectedBlockId ? " is-selected" : "");
            node.dataset.id = item.id;
            Object.assign(node.style, {
                left: `${item.x}%`, top: `${item.y}%`, width: `${item.width}%`, height: `${item.height}%`,
            });

            const value = resolveSource(item);
            if (item.type === "barcode") {
                const barcode = document.createElement("div");
                barcode.className = "vle-canvas-barcode";
                const bars = document.createElement("div");
                bars.className = "vle-bars";
                bars.title = value;
                barcode.append(bars);
                if (item.show_value) {
                    const text = document.createElement("div");
                    text.className = "vle-barcode-value";
                    text.textContent = value;
                    applyFont(text, item, item.font_size / state.pointsPerPixel);
                    barcode.append(text);
                }
                node.append(barcode);
            } else {
                const text = document.createElement("div");
                text.className = isDivided(item) ? "vle-canvas-text split-callnumber" : `vle-canvas-text overflow-${item.overflow}`;
                text.textContent = value;
                const initialPx = Math.max(4, item.font_size / state.pointsPerPixel);
                applyFont(text, item, initialPx);
                node.append(text);
            }
            const badge = document.createElement("span");
            badge.className = "vle-overflow-badge";
            badge.textContent = "Desborde";
            node.append(badge);
            const handle = document.createElement("span");
            handle.className = "vle-resize-handle";
            handle.setAttribute("aria-label", "Redimensionar bloque");
            node.append(handle);
            node.addEventListener("pointerdown", beginPointerAction);
            node.addEventListener("click", (event) => {
                event.stopPropagation();
                selectBlock(item.id);
            });
            canvas.append(node);
        });
        canvas.onclick = (event) => { if (event.target === canvas) selectBlock(null); };
        requestAnimationFrame(measureOverflow);
    }

    function applyFont(node, item, px) {
        const style = fontCss[item.font] || fontCss.H;
        node.style.fontFamily = style[0];
        node.style.fontWeight = style[1];
        node.style.fontStyle = style[2];
        node.style.fontSize = `${px}px`;
        node.style.textAlign = item.align;
    }

    function measureOverflow() {
        document.querySelectorAll(".vle-canvas-block").forEach((node) => {
            const item = currentBlocks().find((candidate) => candidate.id === node.dataset.id);
            const content = node.querySelector(".vle-canvas-text, .vle-barcode-value");
            if (!item || !content) return;
            const initialOverflow = content.scrollWidth > content.clientWidth + 1 || content.scrollHeight > content.clientHeight + 1;
            if (item.type === "text" && (isDivided(item) || item.overflow === "shrink") && initialOverflow) {
                const minPx = Math.max(3, item.min_font_size / state.pointsPerPixel);
                let size = parseFloat(content.style.fontSize);
                while (size > minPx && (content.scrollWidth > content.clientWidth + 1 || content.scrollHeight > content.clientHeight + 1)) {
                    size = Math.max(minPx, size - 0.5);
                    content.style.fontSize = `${size}px`;
                }
            }
            if (!isDivided(item) && item.max_lines > 0 && item.type === "text") {
                content.style.display = "-webkit-box";
                content.style.webkitBoxOrient = "vertical";
                content.style.webkitLineClamp = String(item.max_lines);
            }
            if (content.scrollWidth > content.clientWidth + 1 || content.scrollHeight > content.clientHeight + 1) {
                node.classList.add("is-overflowing");
                state.overflowing.add(item.id);
            }
        });
        renderBlockList();
    }

    function renderBlockList() {
        const list = $("block-list");
        list.replaceChildren();
        currentBlocks().forEach((item) => {
            const li = document.createElement("li");
            const button = document.createElement("button");
            button.type = "button";
            button.className = (item.id === state.selectedBlockId ? "is-selected " : "") + (state.overflowing.has(item.id) ? "is-overflowing" : "");
            const icon = document.createElement("span");
            icon.className = "vle-block-icon";
            icon.textContent = item.type === "barcode" ? "|||" : "T";
            const copy = document.createElement("span");
            const title = document.createElement("span");
            title.className = "vle-block-title";
            title.textContent = readableSource(item.source);
            const type = document.createElement("span");
            type.className = "vle-block-type";
            type.textContent = item.type === "barcode" ? "Código de barras" : "Dato o texto";
            copy.append(title, type);
            button.append(icon, copy);
            button.onclick = () => selectBlock(item.id);
            li.append(button);
            list.append(li);
        });
    }

    function readableSource(source) {
        const trimmed = humanizeSource(source).trim();
        return trimmed.length > 32 ? `${trimmed.slice(0, 31)}…` : (trimmed || "Sin contenido");
    }

    function humanizeSource(source) {
        return String(source ?? "")
            .replace(/\{\{marc:(\d{3})([0-9A-Za-z])\}\}/g, (_all, tag, code) => `MARC ${tag} $${code}`)
            .replace(/\{\{([A-Za-z_][A-Za-z0-9_]*)\}\}/g, (_all, key) => contentFieldLabels[key] || "Dato de Koha");
    }

    function sourceDescriptor(source) {
        const raw = String(source ?? "");
        const matches = [...raw.matchAll(/\{\{marc:(\d{3})([0-9A-Za-z])\}\}|\{\{([A-Za-z_][A-Za-z0-9_]*)\}\}/g)];
        if (matches.length !== 1) {
            return { kind: "fixed", text: humanizeSource(raw), prefix: "", suffix: "" };
        }

        const match = matches[0];
        const kind = match[1] ? "marc" : match[3];
        if (kind !== "marc" && !contentFieldLabels[kind]) {
            return { kind: "fixed", text: humanizeSource(raw), prefix: "", suffix: "" };
        }

        return {
            kind,
            tag: match[1] || "245",
            code: match[2] || "a",
            prefix: raw.slice(0, match.index),
            suffix: raw.slice(match.index + match[0].length),
            text: "",
        };
    }

    function isDivided(item) {
        return item.type === "text" && item.callnumber_split !== "none" && item.source.includes("{{itemcallnumber}}");
    }

    function renderDivisionHint() {
        const mode = $("prop-callnumber-split").value;
        const forms = state.sample.callnumber_forms;
        const hint = $("callnumber-hint");
        if (mode === "none") {
            hint.textContent = "Conserva la signatura tal como se cargó.";
            return;
        }
        if (mode === "koha" && !forms?.rule) {
            hint.textContent = forms?.error || "No se pudo consultar la regla de Koha.";
            return;
        }
        const rule = mode === "koha" ? `Regla de la muestra (${forms.rule}). ` : "";
        hint.textContent = rule + "La letra se reduce hasta el tamaño mínimo para respetar los saltos.";
    }

    function renderProperties() {
        const item = currentBlock();
        $("empty-properties").hidden = Boolean(item);
        $("block-properties").hidden = !item;
        if (!item) return;
        const descriptor = sourceDescriptor(item.source);
        $("prop-content-field").value = descriptor.kind;
        $("callnumber-options").hidden = item.type !== "text" || descriptor.kind !== "itemcallnumber";
        $("prop-callnumber-split").value = item.callnumber_split;
        $("overflow-options").hidden = isDivided(item);
        $("line-limit-options").hidden = isDivided(item);
        renderDivisionHint();
        $("prop-marc-tag").value = descriptor.tag || "245";
        $("prop-marc-code").value = descriptor.code || "a";
        $("prop-fixed-text").value = descriptor.text || "";
        $("prop-prefix").value = descriptor.prefix || "";
        $("prop-suffix").value = descriptor.suffix || "";
        $("prop-marc-row").hidden = descriptor.kind !== "marc";
        $("prop-fixed-row").hidden = descriptor.kind !== "fixed";
        $("prop-affix-details").hidden = descriptor.kind === "fixed";
        if (descriptor.prefix || descriptor.suffix) $("prop-affix-details").open = true;
        const tenth = (value) => Math.round(value * 10) / 10;
        $("prop-x").value = tenth(item.x);
        $("prop-y").value = tenth(item.y);
        $("prop-width").value = tenth(item.width);
        $("prop-height").value = tenth(item.height);
        $("prop-font").value = item.font;
        $("prop-font-size").value = item.font_size;
        $("prop-min-font-size").value = item.min_font_size;
        $("prop-align").value = item.align;
        $("prop-overflow").value = item.overflow;
        $("prop-max-lines").value = item.max_lines;
        $("prop-show-value").checked = Boolean(item.show_value);
        $("text-properties").hidden = item.type === "barcode";
        $("show-value-row").hidden = item.type !== "barcode";
    }

    function sourceFromControls() {
        const kind = $("prop-content-field").value;
        if (kind === "fixed") return $("prop-fixed-text").value;

        let token;
        if (kind === "marc") {
            const tag = $("prop-marc-tag").value.trim().match(/^\d{3}$/)?.[0] || "245";
            const code = $("prop-marc-code").value.trim().match(/^[0-9A-Za-z]$/)?.[0] || "a";
            token = `{{marc:${tag}${code}}}`;
        } else {
            token = `{{${kind}}}`;
        }
        return `${$("prop-prefix").value}${token}${$("prop-suffix").value}`;
    }

    function updateSourceFromControls() {
        updateSelected("source", sourceFromControls());
    }

    function resolveSource(item) {
        const sample = state.sample;
        const callnumber = isDivided(item)
            ? sample.callnumber_forms?.[item.callnumber_split] ?? sample.itemcallnumber
            : sample.itemcallnumber;
        return String(item.source ?? "")
            .replace(/\{\{marc:(\d{3})([0-9A-Za-z])\}\}/g, (_all, tag, code) => state.sample.marc?.[`${tag}${code}`] ?? "")
            .replace(/\{\{([A-Za-z_][A-Za-z0-9_]*)\}\}/g, (_all, key) => (key === "itemcallnumber" ? callnumber : sample[key]) ?? "");
    }

    function selectBlock(id) {
        state.selectedBlockId = id;
        renderCanvas();
        renderProperties();
        renderBlockList();
    }

    function addBlock(type) {
        const id = uniqueId(type === "barcode" ? "codigo" : "texto");
        const item = type === "barcode"
            ? block(id, "barcode", 10, 60, 80, 30, "{{barcode}}", { show_value: true, align: "center", font_size: 6 })
            : block(id, "text", 10, 10, 80, 20, "{{title}}", {});
        currentBlocks().push(item);
        state.selectedBlockId = id;
        setDirty(true);
        renderAll();
    }

    function uniqueId(prefix) {
        let counter = 1;
        let id = prefix;
        const ids = new Set(currentBlocks().map((item) => item.id));
        while (ids.has(id)) id = `${prefix}-${++counter}`;
        return id;
    }

    function duplicateBlock() {
        const item = currentBlock();
        if (!item) return;
        const copy = clone(item);
        copy.id = uniqueId(`${item.id}-copia`);
        copy.x = clamp(item.x + 3, 0, 100 - item.width);
        copy.y = clamp(item.y + 3, 0, 100 - item.height);
        currentBlocks().push(copy);
        state.selectedBlockId = copy.id;
        setDirty(true);
        renderAll();
    }

    function deleteBlock() {
        if (!state.selectedBlockId) return;
        const blocks = currentBlocks();
        const index = blocks.findIndex((item) => item.id === state.selectedBlockId);
        if (index < 0) return;
        blocks.splice(index, 1);
        state.selectedBlockId = blocks[Math.max(0, index - 1)]?.id || null;
        setDirty(true);
        renderAll();
    }

    function updateSelected(property, value) {
        const item = currentBlock();
        if (!item) return;
        item[property] = value;
        item.x = clamp(item.x, 0, 99);
        item.y = clamp(item.y, 0, 99);
        item.width = clamp(item.width, 1, 100 - item.x);
        item.height = clamp(item.height, 1, 100 - item.y);
        setDirty(true);
        renderCanvas();
        renderBlockList();
    }

    function beginPointerAction(event) {
        const node = event.currentTarget;
        const item = currentBlocks().find((candidate) => candidate.id === node.dataset.id);
        if (!item) return;
        event.preventDefault();
        event.stopPropagation();
        if (state.saving || !event.isPrimary || event.button !== 0) return;
        // La captura exige que el nodo siga conectado durante todo el gesto.
        state.selectedBlockId = item.id;
        for (const child of $("label-canvas").children) child.classList.toggle("is-selected", child === node);
        renderProperties();
        renderBlockList();
        const resizing = event.target.classList.contains("vle-resize-handle");
        const canvasRect = $("label-canvas").getBoundingClientRect();
        const start = { x: event.clientX, y: event.clientY, bx: item.x, by: item.y, bw: item.width, bh: item.height };
        node.setPointerCapture(event.pointerId);
        const move = (moveEvent) => {
            if (moveEvent.pointerId !== event.pointerId) return;
            const dx = (moveEvent.clientX - start.x) / canvasRect.width * 100;
            const dy = (moveEvent.clientY - start.y) / canvasRect.height * 100;
            if (resizing) {
                item.width = clamp(start.bw + dx, 1, 100 - item.x);
                item.height = clamp(start.bh + dy, 1, 100 - item.y);
            } else {
                item.x = clamp(start.bx + dx, 0, 100 - item.width);
                item.y = clamp(start.by + dy, 0, 100 - item.height);
            }
            for (const key of ["x", "y", "width", "height"]) item[key] = Math.round(item[key] * 10) / 10;
            Object.assign(node.style, { left: `${item.x}%`, top: `${item.y}%`, width: `${item.width}%`, height: `${item.height}%` });
            setDirty(true);
            renderProperties();
        };
        const end = (finish) => {
            if (finish.pointerId !== event.pointerId) return;
            node.removeEventListener("lostpointercapture", end);
            node.removeEventListener("pointermove", move);
            node.removeEventListener("pointerup", end);
            node.removeEventListener("pointercancel", end);
            renderCanvas();
        };
        node.addEventListener("pointermove", move);
        node.addEventListener("pointerup", end);
        node.addEventListener("pointercancel", end);
        node.addEventListener("lostpointercapture", end);
    }

    async function loadSample() {
        const request = ++state.sampleRequest;
        const batchId = $("batch-select").value;
        if (!batchId) {
            state.sample = defaultSample();
            renderDivisionHint();
            renderCanvas();
            return;
        }
        const params = new URLSearchParams({ class: boot.plugin_class, method: "tool", action: "sample", batch_id: batchId });
        try {
            const response = await fetch(`${boot.run_url}?${params}`, { credentials: "same-origin", headers: { Accept: "application/json" } });
            const contentType = response.headers.get("content-type") || "";
            if (response.status === 404) throw new Error("El lote ya no está disponible en esta biblioteca");
            if (!contentType.includes("application/json")) {
                throw new Error("La sesión de Koha venció o la respuesta del servidor no es válida");
            }
            const payload = await response.json();
            if (!response.ok || payload.error) throw new Error(payload.error || "No se pudo cargar la muestra");
            if (request !== state.sampleRequest) return;
            state.sample = payload;
        } catch (error) {
            if (request !== state.sampleRequest) return;
            state.sample = defaultSample();
            window.alert(`${error.message}. Se usará información de ejemplo.`);
        }
        renderDivisionHint();
        renderCanvas();
    }

    function setDirty(value) {
        state.dirty = value;
        $("save-state").textContent = value ? "Cambios sin guardar" : (state.designId ? "Guardado" : "Diseño nuevo");
        $("save-state").classList.toggle("is-dirty", value);
    }

    function bindProperty(id, property, parser = (value) => value) {
        $(id).addEventListener("input", (event) => updateSelected(property, parser(event.target.value)));
    }

    function bindEvents() {
        $("design-select").addEventListener("change", (event) => loadDesign(Number(event.target.value)));
        $("template-select").addEventListener("change", () => { setDirty(true); renderAll(); });
        $("profile-select").addEventListener("change", () => { setDirty(true); renderAll(); });
        $("barcode-type").addEventListener("change", () => setDirty(true));
        $("design-name").addEventListener("input", () => setDirty(true));
        $("batch-select").addEventListener("change", () => { renderBatchSummary(); loadSample(); });
        $("show-guides").addEventListener("change", (event) => { state.config.show_guides = event.target.checked; setDirty(true); });
        $("paired-mode").addEventListener("change", (event) => {
            state.config.print_mode = event.target.checked ? "paired" : "single";
            if (state.config.print_mode === "paired" && !state.config.alternate_blocks.length) {
                state.config.alternate_blocks = cloneBlocksForAlternate(state.config.blocks);
            }
            if (state.config.print_mode === "single") state.activeVariant = "primary";
            state.selectedBlockId = currentBlocks()[0]?.id || null;
            setDirty(true);
            renderAll();
        });
        $("variant-primary").onclick = () => switchVariant("primary");
        $("variant-alternate").onclick = () => switchVariant("alternate");
        $("new-design").onclick = () => loadDesign(0);
        $("add-text").onclick = () => addBlock("text");
        $("add-barcode").onclick = () => addBlock("barcode");
        $("duplicate-block").onclick = duplicateBlock;
        $("delete-block").onclick = deleteBlock;
        $("prop-callnumber-split").addEventListener("change", (event) => {
            updateSelected("callnumber_split", event.target.value);
            renderProperties();
        });
        $("prop-content-field").addEventListener("change", (event) => {
            if (currentBlock() && event.target.value !== "itemcallnumber") currentBlock().callnumber_split = "none";
            if (event.target.value === "marc") {
                $("prop-marc-tag").value = "245";
                $("prop-marc-code").value = "a";
            }
            if (event.target.value === "fixed" && !$("prop-fixed-text").value) {
                $("prop-fixed-text").value = "Texto";
            }
            updateSourceFromControls();
            renderProperties();
        });
        ["prop-marc-tag", "prop-marc-code", "prop-fixed-text", "prop-prefix", "prop-suffix"].forEach((id) => {
            $(id).addEventListener("input", updateSourceFromControls);
        });
        bindProperty("prop-x", "x", Number);
        bindProperty("prop-y", "y", Number);
        bindProperty("prop-width", "width", Number);
        bindProperty("prop-height", "height", Number);
        bindProperty("prop-font", "font");
        bindProperty("prop-font-size", "font_size", Number);
        bindProperty("prop-min-font-size", "min_font_size", Number);
        bindProperty("prop-align", "align");
        bindProperty("prop-overflow", "overflow");
        bindProperty("prop-max-lines", "max_lines", Number);
        $("prop-show-value").addEventListener("change", (event) => updateSelected("show_value", event.target.checked));

        form.addEventListener("submit", saveDesign);
        $("download-pdf").onclick = () => {
            if (!state.designId || !boot.designs.some((item) => Number(item.design_id) === state.designId)) {
                window.alert("Guarde primero el diseño visual para exportar el lote completo.");
                return;
            }
            if (state.dirty) {
                window.alert("Guarde los cambios del diseño antes de exportar el lote completo.");
                return;
            }
            const batchId = $("batch-select").value;
            if (!$("start-label").reportValidity()) return;
            if (!batchId) { window.alert("Seleccione un lote con ejemplares."); return; }
            const params = new URLSearchParams({
                class: boot.plugin_class,
                method: "tool",
                action: "pdf",
                design_id: String(state.designId),
                batch_id: batchId,
                revision: $("design-revision").value,
                start_label: $("start-label").value || "1",
            });
            window.open(`${boot.run_url}?${params}`, "_blank", "noopener");
        };
        document.addEventListener("keydown", (event) => {
            if (state.saving) return;
            if (["INPUT", "TEXTAREA", "SELECT"].includes(document.activeElement?.tagName)) return;
            if ((event.key === "Delete" || event.key === "Backspace") && currentBlock()) {
                event.preventDefault();
                deleteBlock();
            }
            const item = currentBlock();
            if (!item || !["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown"].includes(event.key)) return;
            event.preventDefault();
            const step = event.shiftKey ? 1 : 0.2;
            if (event.key === "ArrowLeft") item.x = clamp(item.x - step, 0, 100 - item.width);
            if (event.key === "ArrowRight") item.x = clamp(item.x + step, 0, 100 - item.width);
            if (event.key === "ArrowUp") item.y = clamp(item.y - step, 0, 100 - item.height);
            if (event.key === "ArrowDown") item.y = clamp(item.y + step, 0, 100 - item.height);
            item.x = Math.round(item.x * 10) / 10;
            item.y = Math.round(item.y * 10) / 10;
            setDirty(true);
            renderAll();
        });
        window.addEventListener("beforeunload", (event) => {
            if (!state.dirty) return;
            event.preventDefault();
            event.returnValue = "";
        });
    }

    function feedback(message, failed = false) {
        const box = $("editor-feedback");
        box.textContent = message;
        box.className = failed ? "alert alert-warning" : "alert alert-success";
        box.hidden = false;
    }

    // Mantener el documento abierto preserva el lote, la posición y el
    // borrador. Recargar la página no vuelve a enviar el POST.
    async function saveDesign(event) {
        event.preventDefault();
        if (state.saving) return;
        if (!state.config.blocks.length || (state.config.print_mode === "paired" && !state.config.alternate_blocks.length)) {
            feedback("Cada etiqueta debe tener al menos un elemento.", true);
            return;
        }
        const data = new FormData(form);
        data.set("config_json", JSON.stringify(state.config));
        state.saving = true;
        form.inert = true;
        $("save-state").textContent = "Guardando…";
        try {
            // El control oculto name="action" oculta la propiedad form.action.
            const response = await fetch(form.getAttribute("action"), {
                method: "POST", body: new URLSearchParams(data), credentials: "same-origin",
                headers: { Accept: "application/json" },
            });
            if (response.status === 403) throw new Error("Revise sus permisos o vuelva a iniciar sesión antes de guardar.");
            if (!response.headers.get("content-type")?.includes("application/json")) {
                throw new Error("No se confirmó el guardado. Revise la sesión de Koha en otra pestaña.");
            }
            const result = await response.json();
            if (!response.ok || !result.design?.revision) throw new Error(result.error || "No se confirmó el guardado.");
            const saved = result.design;
            boot.designs = boot.designs.filter((row) => Number(row.design_id) !== Number(saved.design_id));
            boot.designs.push(saved);
            populateDesigns();
            const variant = state.activeVariant;
            loadDesign(saved.design_id, true);
            switchVariant(variant);
            feedback("Diseño guardado.");
        } catch (error) {
            setDirty(true);
            feedback(error.message, true);
        } finally {
            form.inert = false;
            state.saving = false;
        }
    }

    function switchVariant(variant) {
        if (variant === "alternate" && state.config.print_mode !== "paired") return;
        state.activeVariant = variant;
        state.selectedBlockId = currentBlocks()[0]?.id || null;
        renderAll();
    }

    initializeSelects();
    bindEvents();
    const initial = Number(boot.designs.find((item) => !item.unreadable)?.design_id || 0);
    loadDesign(initial, true);
    $("save-design").disabled = false;
    if (boot.designs.some((item) => item.unreadable)) {
        feedback("Hay diseños que no se pudieron leer. Se bloquearon para evitar sobrescribirlos.", true);
    }
    if (boot.batches.length) {
        $("batch-select").value = String(boot.batches[0].batch_id);
        loadSample();
    }
})();
