// Draws the node tree with HTML controls and patches it between frames.
import { pair, reusable } from './match.js';

const HTML = { title: 'h1', heading: 'h2' };
const COLOUR = /^#[0-9a-f]{6}$/i;
let nextId = 0;

// `fire(target, value)` sends an event to the core. It must not be called while drawing.
export function createDrawer(root, fire) {
  let top = null;

  const send = (view, field, value) => {
    const target = view.node[field];
    if (target !== undefined) fire(target, value);
  };

  const box = { make: () => ({ el: element('div') }), patch: patchBox };
  const kinds = {
    col: box, row: box, scroll: box, tab: box,
    tabs: { make: makeTabs, patch: patchTabs },
    text: { make: (node) => ({ el: element(HTML[node.size] ?? 'p') }), patch: patchText },
    button: { make: makeButton, patch: patchButton },
    input: { make: makeInput, patch: patchInput },
    toggle: { make: makeToggle, patch: patchToggle },
    slider: { make: makeSlider, patch: patchSlider },
    picker: { make: makePicker, patch: patchPicker },
    progress: { make: () => labelled('progress'), patch: patchProgress },
    image: { make: () => ({ el: element('img') }), patch: patchImage },
    spacer: { make: () => ({ el: element('div') }), patch() {} },
    divider: { make: () => ({ el: element('hr') }), patch() {} },
  };
  // An unknown type draws its kids.
  const kindOf = (node) => (Object.hasOwn(kinds, node.t) ? kinds[node.t] : box);

  function create(node) {
    const view = { node, kids: [], ...kindOf(node).make(node) };
    view.listen?.(view);
    apply(view, node);
    return view;
  }

  function apply(view, node) {
    view.node = node;
    kindOf(node).patch(view, node);
    patchFrame(view, node);
  }

  function patchBox(view, node) {
    patchKids(view, view.el, node.kids ?? []);
  }

  function patchKids(view, parent, nodes) {
    const old = view.kids;
    const from = pair(old.map((kid) => kid.node), nodes);
    const kept = new Set(from);
    old.forEach((kid, i) => {
      if (!kept.has(i)) kid.el.remove();
    });
    let cursor = parent.firstChild;
    view.kids = nodes.map((node, i) => {
      const kid = from[i] < 0 ? create(node) : old[from[i]];
      if (from[i] < 0) {
        parent.insertBefore(kid.el, cursor);
      } else {
        apply(kid, node);
        cursor = kid.el.nextSibling;
      }
      return kid;
    });
  }

  function makeButton() {
    const el = element('button');
    el.type = 'button';
    return { el, listen: (view) => el.addEventListener('click', () => send(view, 'on', '')) };
  }

  function makeInput() {
    const view = labelled('input');
    const { control } = view;
    control.autocapitalize = 'sentences';
    view.listen = (self) => {
      control.addEventListener('input', () => send(self, 'on', control.value));
      control.addEventListener('compositionstart', () => { self.composing = true; });
      control.addEventListener('compositionend', () => {
        self.composing = false;
        setValue(control, self.node.value ?? '');
      });
      control.addEventListener('keydown', (event) => {
        if (event.key !== 'Enter' || event.isComposing || self.node.submit === undefined) return;
        event.preventDefault();
        send(self, 'submit', control.value);
      });
    };
    return view;
  }

  function patchInput(view, node) {
    const { control } = view;
    set(control, 'type', node.secure ? 'password' : 'text');
    set(control, 'autocomplete', node.secure ? 'current-password' : 'on');
    set(control, 'placeholder', node.placeholder ?? '');
    set(control, 'enterKeyHint', node.submit === undefined ? '' : 'done');
    patchLabel(view, node.label, node.placeholder);
    if (!view.composing) setValue(control, node.value ?? '');
  }

  function makeToggle() {
    const el = element('label');
    const control = element('input');
    const text = element('span');
    control.type = 'checkbox';
    control.setAttribute('role', 'switch');
    el.append(control, text);
    return {
      el, control, text,
      listen: (view) => control.addEventListener('change', () => send(view, 'on', String(control.checked))),
    };
  }

  function patchToggle(view, node) {
    set(view.text, 'textContent', node.label ?? '');
    set(view.control, 'checked', node.value === true);
  }

  function makeSlider() {
    const view = labelled('input');
    view.control.type = 'range';
    view.listen = (self) => view.control.addEventListener('input', () => send(self, 'on', view.control.value));
    return view;
  }

  function patchSlider(view, node) {
    const { control } = view;
    patchLabel(view, node.label);
    set(control, 'min', String(node.min ?? 0));
    set(control, 'max', String(node.max ?? 100));
    set(control, 'step', String(node.step ?? 1));
    if (Number(control.value) !== node.value) control.value = String(node.value ?? node.min ?? 0);
  }

  function makePicker() {
    const view = labelled('select');
    view.listen = (self) => view.control.addEventListener('change', () => send(self, 'on', view.control.value));
    return view;
  }

  function patchPicker(view, node) {
    const { control } = view;
    const options = node.options ?? [];
    patchLabel(view, node.label);
    if (options.length !== control.options.length || options.some((o, i) => control.options[i].value !== o)) {
      control.replaceChildren(...options.map((option) => new Option(option, option)));
    }
    const index = options.indexOf(node.value);
    if (control.selectedIndex !== index) control.selectedIndex = index;
  }

  // Tabs follow the ARIA tabs pattern: arrow keys move, Tab leaves the list.
  function makeTabs() {
    const el = element('div');
    const list = element('div');
    list.className = 'tablist';
    list.setAttribute('role', 'tablist');
    el.append(list);
    return {
      el, list, tabs: new Map(),
      listen: (view) => list.addEventListener('keydown', (event) => {
        const buttons = [...list.children];
        const at = buttons.indexOf(document.activeElement);
        const to = {
          ArrowRight: (at + 1) % buttons.length, ArrowLeft: (at || buttons.length) - 1,
          Home: 0, End: buttons.length - 1,
        }[event.key];
        if (at < 0 || to === undefined) return;
        event.preventDefault();
        buttons[to].focus();
        send(view, 'on', buttons[to].textContent);
      }),
    };
  }

  function patchTabs(view, node) {
    const nodes = node.kids ?? [];
    const names = nodes.map((kid) => kid.label ?? '');
    for (const [name, tab] of view.tabs) {
      if (names.includes(name)) continue;
      tab.button.remove();
      tab.panel.el.remove();
      view.tabs.delete(name);
    }
    names.forEach((name, i) => {
      let tab = view.tabs.get(name);
      if (!tab) {
        const button = element('button');
        const panel = { node: {}, kids: [], el: element('div') };
        button.type = 'button';
        button.id = `bor${nextId++}`;
        button.textContent = name;
        button.setAttribute('role', 'tab');
        button.addEventListener('click', () => send(view, 'on', name));
        panel.el.id = `bor${nextId++}`;
        panel.el.setAttribute('role', 'tabpanel');
        panel.el.setAttribute('aria-labelledby', button.id);
        button.setAttribute('aria-controls', panel.el.id);
        tab = { button, panel };
        view.tabs.set(name, tab);
      }
      if (view.list.children[i] !== tab.button) view.list.insertBefore(tab.button, view.list.children[i] ?? null);
      if (!tab.panel.el.parentNode) view.el.append(tab.panel.el);
      const selected = name === node.value;
      attribute(tab.button, 'aria-selected', String(selected));
      set(tab.button, 'tabIndex', selected || (i === 0 && !names.includes(node.value)) ? 0 : -1);
      set(tab.panel.el, 'hidden', !selected);
      apply(tab.panel, nodes[i]);
    });
  }

  return (tree) => {
    const next = tree ?? { t: 'col' };
    if (top && reusable(top.node, next)) return apply(top, next);
    top = create(next);
    root.replaceChildren(top.el);
  };
}

function patchText(view, node) {
  set(view.el, 'textContent', node.s ?? '');
}

function patchButton(view, node) {
  set(view.el, 'textContent', node.label ?? '');
  set(view.el, 'disabled', node.disabled === true);
}

function patchProgress(view, node) {
  patchLabel(view, node.label);
  attribute(view.control, 'value', node.value === undefined ? null : String(node.value));
}

function patchImage({ el }, node) {
  const src = imageUrl(node.src ?? '');
  if (el.getAttribute('src') !== src) el.setAttribute('src', src);
  set(el, 'alt', node.label ?? '');
}

function imageUrl(src) {
  if (/^https?:/i.test(src)) return src;
  return new URL(`assets/${src.replace(/^\/*(assets\/)?/, '')}`, import.meta.url).href;
}

// A control with its visible label above it.
function labelled(tag) {
  const el = element('div');
  const text = element('label');
  const control = element(tag);
  control.id = `bor${nextId++}`;
  text.htmlFor = control.id;
  el.append(text, control);
  return { el, text, control };
}

function patchLabel({ text, control }, label, fallback) {
  set(text, 'textContent', label ?? '');
  set(text, 'hidden', !label);
  attribute(control, 'aria-label', label ? null : fallback || null);
}

// Writes only a changed value, and keeps the cursor when the core rewrote the text.
function setValue(control, value) {
  if (control.value === value) return;
  const { selectionStart, selectionEnd, selectionDirection } = control;
  const atEnd = selectionStart === control.value.length;
  control.value = value;
  if (document.activeElement !== control || atEnd) return;
  control.setSelectionRange(selectionStart, selectionEnd, selectionDirection);
}

function patchFrame({ el }, node) {
  const names = [`bor-${node.t}`];
  if (node.align) names.push(`align-${node.align}`);
  if (node.wrap) names.push('wrap');
  if (node.grow) names.push('grow');
  if (node.bold) names.push('bold');
  if (node.muted) names.push('muted');
  if (node.strike) names.push('strike');
  if (node.t === 'text' && node.size) names.push(`size-${node.size}`);
  if (node.role) names.push(`role-${node.role}`);
  const background = COLOUR.test(node.bg) ? node.bg : '';
  if (background) names.push('filled');
  set(el, 'className', names.join(' '));

  style(el, 'gap', px(node.gap));
  style(el, 'padding', px(node.pad));
  style(el, 'width', px(node.width));
  style(el, 'height', px(node.height));
  style(el, 'border-radius', px(node.radius));
  style(el, 'background-color', background);
  // Controls and text on a filled box follow the box, not the system theme.
  style(el, 'color-scheme', background && (isLight(background) ? 'light' : 'dark'));
  style(el, 'color', COLOUR.test(node.color) ? node.color : '');
}

function isLight(hex) {
  const [r, g, b] = [1, 3, 5].map((i) => (parseInt(hex.slice(i, i + 2), 16) / 255) ** 2.2);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b > 0.18;
}

const element = (tag) => document.createElement(tag);
const px = (length) => (typeof length === 'number' ? `${length}px` : '');

function set(target, name, value) {
  if (target[name] !== value) target[name] = value;
}

function style(el, name, value) {
  if (el.style.getPropertyValue(name) === value) return;
  if (value) el.style.setProperty(name, value);
  else el.style.removeProperty(name);
}

function attribute(el, name, value) {
  if (el.getAttribute(name) === value) return;
  if (value === null) el.removeAttribute(name);
  else el.setAttribute(name, value);
}
