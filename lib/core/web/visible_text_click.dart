/// Builds a bounded page expression that clicks one uniquely named visible
/// link, button, menu item, tab or native disclosure without exposing attributes.
library;

import 'dart:convert';

import 'cdp_visible_documents.dart';

/// With [pointerSelector], only locate the target. Additional controls require
/// a hit-tested pointer position. Standard controls can use the normal click.
String visibleTextClickScript(String label, {String? pointerSelector}) =>
    '''(() => {
  $cdpVisibleTextJs
  const pointerSelector = ${jsonEncode(pointerSelector ?? '')};
  const expected = normalized(${jsonEncode(label)});
  const selectors = ['a,button,[role="button"],[role="link"],[role="menuitem"]', tabSelector, detailsSummarySelector];
  if (pointerSelector) selectors.push(pointerSelector);
  const candidates = document.querySelectorAll(selectors.join(','));
  const matches = [];
  let inspected = 0;
  for (const element of candidates) {
    if (++inspected > 2000) return {ok:false,error:'scan_limit'};
    if (!visible(element)) continue;
    // A read probe can truncate its output; an action must match the full label.
    const text = visibleLabel(element, Infinity);
    if (text === expected) matches.push(element);
    if (matches.length > 1) break;
  }
  if (matches.length === 0) return {ok:false,error:'not_found'};
  if (matches.length > 1) return {ok:false,error:'ambiguous'};
  const target = matches[0];
  if (declaredDisabled(target)) return {ok:false,error:'not_found'};
  if (pointerSelector) {
    if (!target.matches(pointerSelector)) return {ok:true};
    const rect = target.getBoundingClientRect();
    const left = Math.max(0, rect.left), right = Math.min(innerWidth, rect.right);
    const top = Math.max(0, rect.top), bottom = Math.min(innerHeight, rect.bottom);
    if (left >= right || top >= bottom) return {ok:false,error:'not_clickable'};
    const x = (left + right) / 2, y = (top + bottom) / 2;
    if (!target.contains(document.elementFromPoint(x, y))) return {ok:false,error:'not_clickable'};
    return {ok:true,point:[x,y]};
  }
  matches[0].click();
  return {ok:true};
})()''';

/// Builds a bounded expression that fills one uniquely labelled visible text
/// or temporal field. It never reads or returns the target field's value.
String visibleTextFillScript(String label, String value) =>
    ('''(() => {
  $cdpVisibleTextJs
''' r'''
  const expected = @@LABEL@@.replace(/\s+/g, ' ').trim();
  const nextValue = @@VALUE@@;
  if (nextValue.length > 10000) return {ok:false,error:'value_too_long'};
  const temporalTypes = ['date','datetime-local','month','week','time'];
  const inputTypes = ['text','search','email','url','tel','number', ...temporalTypes];
  const fields = document.querySelectorAll('input,textarea');
  const matches = [];
  let inspected = 0;
  for (const element of fields) {
    if (++inspected > 2000) return {ok:false,error:'scan_limit'};
    if (!visible(element) || declaredDisabled(element) || element.readOnly) continue;
    if (element.tagName === 'INPUT' && !inputTypes.includes(element.type)) continue;
    if (fieldLabels(element, Infinity).includes(expected) ||
        normalized(element.getAttribute('placeholder')) === expected) matches.push(element);
    if (matches.length > 1) break;
  }
  if (matches.length === 0) return {ok:false,error:'not_found'};
  if (matches.length > 1) return {ok:false,error:'ambiguous'};
  const field = matches[0];
  const prototype = field.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
  const valueProperty = Object.getOwnPropertyDescriptor(prototype, 'value');
  if (nextValue !== '' && field.tagName === 'INPUT' && temporalTypes.includes(field.type)) {
    // Let the browser validate the syntax without touching the actual field.
    const probe = document.createElement('input');
    probe.type = field.type;
    valueProperty.set.call(probe, nextValue);
    if (valueProperty.get.call(probe) === '') return {ok:false,error:'invalid_value'};
  }
  valueProperty.set.call(field, nextValue);
  field.dispatchEvent(new Event('input', {bubbles:true}));
  field.dispatchEvent(new Event('change', {bubbles:true}));
  return {ok:true};
})()''')
        .replaceAllMapped(RegExp(r'@@(?:LABEL|VALUE)@@'), (token) {
          return jsonEncode(token[0] == '@@LABEL@@' ? label : value);
        });

const _selectStart = '''(() => {
  $cdpVisibleTextJs
  $cdpSelectJs
  const expected = normalized(@@LABEL@@);
  const controls = document.querySelectorAll(@@SELECTOR@@);
  const matches = [];
  let inspected = 0;
  for (const element of controls) {
    if (++inspected > 2000) return {ok:false,error:'scan_limit'};
    if (!visible(element) || declaredDisabled(element) || element.multiple !== @@MULTIPLE@@) continue;
    if (fieldLabels(element, Infinity).includes(expected)) matches.push(element);
    if (matches.length > 1) break;
  }
  if (matches.length === 0) return {ok:false,error:'not_found'};
  if (matches.length > 1) return {ok:false,error:'ambiguous'};
  const control = matches[0];
  if (control.options.length > 2000) return {ok:false,error:'scan_limit'};
  const options = Array.from(control.options);
  const available = options.filter(option => listedOption(option) && !declaredDisabled(option));
''';

/// Select the actual matched node: distinct labels can share a submission value.
String visibleTextSelectOptionScript(String label, String optionLabel) =>
    (_selectStart + r'''
  const wanted = normalized(@@OPTION@@);
  const found = available.filter(option => optionLabel(option) === wanted);
  if (found.length === 0) return {ok:false,error:'option_not_found'};
  if (found.length > 1) return {ok:false,error:'option_ambiguous'};
  control.selectedIndex = found[0].index;
  control.dispatchEvent(new Event('input', {bubbles:true}));
  control.dispatchEvent(new Event('change', {bubbles:true}));
  return {ok:true};
})()''')
        .replaceFirst('@@SELECTOR@@', "'select'")
        .replaceFirst('@@MULTIPLE@@', 'false')
        .replaceAllMapped(RegExp(r'@@(?:LABEL|OPTION)@@'), (token) =>
            jsonEncode(token[0] == '@@LABEL@@' ? label : optionLabel));

/// Builds a bounded expression that replaces the selection of one uniquely
/// labelled visible native multi-select without exposing option values.
String visibleTextSelectOptionsScript(String label, List<String> optionLabels) =>
    (_selectStart + r'''
  const wanted = @@OPTIONS@@.map(normalized);
  if (wanted.length > 200 || new Set(wanted).size !== wanted.length) return {ok:false,error:'invalid_options'};
  const selected = [];
  for (const label of wanted) {
    const found = available.filter(option => optionLabel(option) === label);
    if (found.length === 0) return {ok:false,error:'option_not_found'};
    if (found.length > 1) return {ok:false,error:'option_ambiguous'};
    selected.push(found[0]);
  }
  if (selected.length === 0 && control.required) return {ok:false,error:'selection_required'};
  const selectedSet = new Set(selected);
  let changed = false;
  for (const option of available) {
    const next = selectedSet.has(option);
    if (option.selected !== next) { option.selected = next; changed = true; }
  }
  if (changed) {
    control.dispatchEvent(new Event('input', {bubbles:true}));
    control.dispatchEvent(new Event('change', {bubbles:true}));
  }
  return {ok:true};
})()''')
        .replaceFirst('@@SELECTOR@@', "'select[multiple]'")
        .replaceFirst('@@MULTIPLE@@', 'true')
        .replaceAllMapped(RegExp(r'@@(?:LABEL|OPTIONS)@@'), (token) =>
            jsonEncode(token[0] == '@@LABEL@@' ? label : optionLabels));

const _checkableStart = '''(() => {
  $cdpVisibleTextJs
  const expected = normalized(@@LABEL@@);
  const controls = document.querySelectorAll('input[type="@@TYPE@@"]');
  const matches = [];
  let inspected = 0;
  for (const element of controls) {
    if (++inspected > 2000) return {ok:false,error:'scan_limit'};
    if (!visible(element) || declaredDisabled(element)) continue;
    if (fieldLabels(element, Infinity).includes(expected)) matches.push(element);
    if (matches.length > 1) break;
  }
  if (matches.length === 0) return {ok:false,error:'not_found'};
  if (matches.length > 1) return {ok:false,error:'ambiguous'};
''';

/// Set one uniquely labelled visible native checkbox without echoing its state.
String visibleTextSetCheckboxScript(String label, bool checked) =>
    (_checkableStart + r'''
  const wanted = @@CHECKED@@;
  const checkbox = matches[0];
  if (checkbox.checked !== wanted) {
    checkbox.checked = wanted;
    checkbox.dispatchEvent(new Event('input', {bubbles:true}));
    checkbox.dispatchEvent(new Event('change', {bubbles:true}));
  }
  return {ok:true};
})()''')
        .replaceFirst('@@TYPE@@', 'checkbox')
        .replaceFirst('@@CHECKED@@', jsonEncode(checked))
        .replaceFirst('@@LABEL@@', jsonEncode(label));

/// Builds a bounded expression that selects one uniquely labelled visible
/// native radio button without returning its current or new state.
String visibleTextSelectRadioScript(String label) =>
    (_checkableStart + r'''
  const radio = matches[0];
  if (!radio.checked) {
    radio.click();
  }
  return {ok:true};
})()''')
        .replaceFirst('@@TYPE@@', 'radio')
        .replaceFirst('@@LABEL@@', jsonEncode(label));
